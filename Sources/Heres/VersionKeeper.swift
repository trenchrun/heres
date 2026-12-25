import Foundation
import GitCore

/// Watches a worktree's files and git dirs for the keeper.
@MainActor
protocol FolderWatching: AnyObject {
    /// The other worktrees' top levels, whose changes inside this worktree don't count as its own.
    var otherWorktrees: [String] { get set }
    /// Starts watching; false when watching failed.
    func start() -> Bool
    func stop()
}

extension RepoWatcher: FolderWatching {}

/// Records versions of the kept folders' worktrees when their files settle, when a Claude Code turn ends and at launch, then applies retention.
@MainActor
final class VersionKeeper {
    /// Makes a watcher of a worktree's top level and git dirs that calls back on refs changes, then on working-tree changes.
    typealias MakeWatcher = @MainActor (
        _ root: String, _ gitDirs: [String], _ onRefsChange: @escaping @MainActor () -> Void, _ onWorkingTreeChange: @escaping @MainActor () -> Void
    ) -> any FolderWatching

    static let settleDelay = Duration.seconds(60)
    static let continuingInterval = Duration.seconds(600)

    /// Called with the repository keys whose versions or failures changed, or that were turned on or off.
    var onChange: (@MainActor (Set<RepoKey>) -> Void)?

    private enum TimerKind { case settle, continuing }

    // a timer's deadline, as time elapsed on the clock since the keeper was made
    private struct Countdown {
        let deadline: Duration
        let task: Task<Void, Never>
    }

    private struct Queued {
        var trigger: VersionTrigger
        var claude: Bool
    }

    private final class KeptWorktree {
        let client: GitClient
        let watcher: any FolderWatching
        var settle: Countdown?
        var continuing: Countdown?
        // a session worked in the worktree at a trigger check since its previous recording
        var claude = false
        var queued: Queued?

        init(client: GitClient, watcher: any FolderWatching) {
            self.client = client
            self.watcher = watcher
        }

        func isDue(at elapsed: Duration) -> Bool {
            [settle, continuing].contains { $0.map { $0.deadline <= elapsed } ?? false }
        }

        func cancelTimers() {
            for timer in [settle, continuing] { timer?.task.cancel() }
            settle = nil
            continuing = nil
        }
    }

    private final class Repository {
        let key: RepoKey
        let isHistory: Bool
        var worktrees: [RepoKey: KeptWorktree] = [:]
        // the last recording queued; each waits for the one before it
        var last: Task<Void, Never>?
        var stopping = false

        init(key: RepoKey, isHistory: Bool) {
            self.key = key
            self.isHistory = isHistory
        }
    }

    private let keptFile: URL
    private let histories: URL
    private let pictures: URL
    private let makeRunner: () throws(GitError) -> GitRunner
    private let isWorking: @MainActor (String) -> Bool
    private let elapsed: @Sendable () -> Duration
    private let sleep: @Sendable (Duration) async throws -> Void
    private let now: () -> Date
    private let calendar: Calendar
    private let makeWatcher: MakeWatcher
    private var runner: GitRunner?
    // nil while `versions.json` can't be read
    private lazy var kept: KeptFolders? = readKept()
    private var repositories: [RepoKey: Repository] = [:]
    private var actions: [RepoKey: Int] = [:]
    // the trigger that came while an action ran in a worktree
    private var held: [RepoKey: Queued] = [:]
    private var failures: [RepoKey: String] = [:]
    private var tasks: [UUID: Task<Void, Never>] = [:]

    /// Builds a keeper of the repositories in `keptFile` and the histories in `histories`, timed by `clock`; nothing runs before `start()`.
    init(
        keptFile: URL, histories: URL, pictures: URL, runner: @escaping () throws(GitError) -> GitRunner, isWorking: @escaping @MainActor (String) -> Bool,
        clock: any Clock<Duration>, now: @escaping () -> Date, calendar: Calendar, makeWatcher: @escaping MakeWatcher = VersionKeeper.watchFiles
    ) {
        self.keptFile = keptFile
        self.histories = histories
        self.pictures = pictures
        makeRunner = runner
        self.isWorking = isWorking
        let timeline = Self.timeline(clock)
        elapsed = timeline.elapsed
        sleep = timeline.sleep
        self.now = now
        self.calendar = calendar
        self.makeWatcher = makeWatcher
    }

    /// Watches every kept folder's worktrees and records those whose files differ from their newest version; retried by a later call while git is missing.
    func start() {
        guard runner == nil else { return }
        do {
            runner = try makeRunner()
        } catch {
            log("Heres can't keep versions yet", error)
            return
        }
        track { [weak self] in await self?.load() }
    }

    /// Whether the repository with this common dir key keeps versions: a repository in `versions.json`, or a folder's history.
    func keeps(repository: RepoKey) -> Bool {
        repositories[repository]?.isHistory == true || kept?.keepsVersions(commonDir: repository.path) == true
    }

    /// Turns keeping versions of the client's repository on, recording its changed worktrees, or off, deleting its versions; refuses a folder's history.
    func setKeeps(_ keeps: Bool, client: GitClient) async throws(GitError) {
        guard client.repo.history == "git" else {
            throw .failed(exitCode: -1, stderr: "Heres keeps versions of \(client.repo.root) for as long as it keeps the folder's history.")
        }
        let key = RepoKey(root: client.repo.commonDir)
        if keeps {
            kept = try KeptFolders.set(true, commonDir: key.path, in: keptFile)
            if runner != nil { await addRepository(key, reportingFailure: true) }
        } else {
            try await retire(key) { () async throws(GitError) in
                try await client.deleteVersions()
                kept = try KeptFolders.set(false, commonDir: key.path, in: keptFile)
            }
        }
        onChange?([key])
    }

    /// Creates the folder's history, recording its first version, and watches it; throws `folderTooBig` when the folder exceeds a limit.
    func keepHistory(of folder: URL) async throws(GitError) -> GitClient {
        start()
        guard let runner else { throw .failed(exitCode: -1, stderr: "Heres can't keep versions of \(folder.path): it can't run git.") }
        try createHistories()
        let client = try await FolderHistory.create(for: folder, in: histories, runner: runner, at: now())
        addHistory(client, opening: false)
        onChange?([RepoKey(root: client.repo.commonDir)])
        return client
    }

    /// Turns the client's folder history into a Git repository that keeps versions, and stops watching the history; returns the repository.
    func startTracking(_ client: GitClient) async throws(GitError) -> GitClient {
        let key = RepoKey(root: client.repo.commonDir)
        let tracked = try await retire(key) { () async throws(GitError) in try await client.startTracking() }
        let trackedKey = RepoKey(root: tracked.repo.commonDir)
        // the key's path was resolved while the history existed; resolving the deleted one's could give another
        do throws(GitError) {
            try SitePictures.move(from: key.path, to: trackedKey.path, in: pictures)
        } catch {
            log("Heres can't move the pictures of \(tracked.repo.root)", error)
        }
        onChange?([key])
        // the history is gone either way, so a failure to keep the repository's versions shows in its window
        do throws(GitError) {
            try await setKeeps(true, client: tracked)
        } catch {
            log("Heres can't keep versions of \(tracked.repo.root)", error)
            fail(trackedKey, error)
        }
        return tracked
    }

    /// Deletes the client's folder history and stops watching it; refuses a repository.
    func deleteHistory(_ client: GitClient) async throws(GitError) {
        let key = RepoKey(root: client.repo.commonDir)
        try await retire(key) { () throws(GitError) in try client.deleteHistory() }
        do throws(GitError) {
            try SitePictures.delete(commonDir: key.path, in: pictures)
        } catch {
            log("Heres can't delete the pictures of \(client.repo.root)", error)
        }
        onChange?([key])
    }

    /// Records the worktrees at once, credited to Claude, where kept.
    func turnEnded(worktrees: Set<String>) {
        for path in worktrees {
            let key = RepoKey(root: path)
            if let repository = repository(holding: key) { enqueue(.turn, worktree: key, in: repository) }
        }
    }

    /// Holds recording in the worktree until the action ends.
    func actionStarted(worktree: String) {
        actions[RepoKey(root: worktree), default: 0] += 1
    }

    /// Ends an action in the worktree, recording it when a change or a turn came during the action.
    func actionEnded(worktree: String) {
        let key = RepoKey(root: worktree), count = actions[key, default: 0] - 1
        actions[key] = count > 0 ? count : nil
        guard count <= 0, let waiting = held.removeValue(forKey: key), let repository = repository(holding: key) else { return }
        if waiting.claude { repository.worktrees[key]?.claude = true }
        enqueue(waiting.trigger, worktree: key, in: repository)
    }

    /// The latest failure of a repository's recording or retention, nil after a success.
    func failure(of repository: RepoKey) -> String? {
        failures[repository]
    }

    /// Returns once no recording or listing runs and no timer is due.
    func idle() async {
        while true {
            if let task = tasks.values.first {
                await task.value
                continue
            }
            let elapsed = elapsed()
            guard repositories.values.contains(where: { $0.worktrees.values.contains { $0.isDue(at: elapsed) } }) else { return }
            await Task.yield()
        }
    }

    /// A `RepoWatcher` on the worktree.
    static func watchFiles(
        root: String, gitDirs: [String], onRefsChange: @escaping @MainActor () -> Void, onWorkingTreeChange: @escaping @MainActor () -> Void
    ) -> any FolderWatching {
        RepoWatcher(root: root, gitDirs: gitDirs, onRefsChange: onRefsChange, onWorkingTreeChange: onWorkingTreeChange)
    }

    private static func timeline<C: Clock<Duration>>(
        _ clock: C
    ) -> (elapsed: @Sendable () -> Duration, sleep: @Sendable (Duration) async throws -> Void) {
        let start = clock.now
        return ({ start.duration(to: clock.now) }, { try await clock.sleep(until: start.advanced(by: $0), tolerance: nil) })
    }

    private func readKept() -> KeptFolders? {
        do throws(GitError) {
            return try KeptFolders.read(from: keptFile)
        } catch {
            log("Heres can't read which folders it keeps versions of", error)
            return nil
        }
    }

    private func load() async {
        for path in kept?.repositories ?? [] { await addRepository(RepoKey(root: path), reportingFailure: false) }
        let found: [(history: URL, folder: URL)]
        do throws(GitError) {
            found = try FolderHistory.all(in: histories)
        } catch {
            log("Heres can't list its folders' histories", error)
            return
        }
        for (history, folder) in found { await addHistory(history, folder: folder) }
    }

    // a missing repository is skipped until the next launch; a failure to list it is reported when it was just turned on
    private func addRepository(_ key: RepoKey, reportingFailure: Bool) async {
        guard let runner, repositories[key] == nil else { return }
        guard FileManager.default.fileExists(atPath: key.path) else {
            NSLog("Heres skips keeping versions of %@: the folder is missing.", key.path)
            return
        }
        let listed: [Worktree]
        do throws(GitError) {
            listed = try Worktree.list(parsing: try await runner.run(.worktrees, in: URL(fileURLWithPath: key.path, isDirectory: true)))
        } catch {
            log("Heres can't list the worktrees of \(key.path)", error)
            if reportingFailure { fail(key, error) }
            return
        }
        guard repositories[key] == nil else { return }
        let repository = Repository(key: key, isHistory: false)
        repositories[key] = repository
        await update(repository, listed: listed, opening: true)
    }

    private func addHistory(_ history: URL, folder: URL) async {
        guard let runner else { return }
        let client: GitClient
        do throws(GitError) {
            client = try await GitClient.open(folder, runner: runner, histories: histories)
        } catch {
            log("Heres skips keeping versions of \(folder.path)", error)
            return
        }
        // a folder now inside a repository opens that repository, which only its own switch keeps
        guard client.repo.history == "heres", RepoKey(root: client.repo.commonDir) == RepoKey(root: history.path) else { return }
        addHistory(client, opening: true)
    }

    private func addHistory(_ client: GitClient, opening: Bool) {
        let key = RepoKey(root: client.repo.commonDir)
        guard repositories[key] == nil else { return }
        let repository = Repository(key: key, isHistory: true)
        repositories[key] = repository
        watch(client, in: repository)
        if opening { enqueue(.opened, worktree: RepoKey(root: client.repo.root), in: repository) }
    }

    // watches the listed worktrees not yet watched, recording them when `opening`, and stops watching those no longer listed
    private func update(_ repository: Repository, listed: [Worktree], opening: Bool) async {
        let live = listed.filter { !$0.isBare && !$0.isPrunable && FileManager.default.fileExists(atPath: $0.root) }
        let keys = Set(live.map { RepoKey(root: $0.root) })
        for (key, worktree) in repository.worktrees where !keys.contains(key) {
            stop(worktree)
            repository.worktrees[key] = nil
        }
        for worktree in live where repository.worktrees[RepoKey(root: worktree.root)] == nil {
            guard let runner else { return }
            let client: GitClient
            do throws(GitError) {
                client = try await GitClient.open(URL(fileURLWithPath: worktree.root, isDirectory: true), runner: runner)
            } catch {
                log("Heres skips keeping versions of \(worktree.root)", error)
                continue
            }
            let key = RepoKey(root: client.repo.root)
            guard repositories[repository.key] === repository, !repository.stopping, repository.worktrees[key] == nil,
                RepoKey(root: client.repo.commonDir) == repository.key
            else { continue }
            watch(client, in: repository)
            if opening { enqueue(.opened, worktree: key, in: repository) }
        }
        let roots = repository.worktrees.values.map(\.client.repo.root)
        for worktree in repository.worktrees.values {
            let own = RepoKey(root: worktree.client.repo.root)
            worktree.watcher.otherWorktrees = roots.filter { RepoKey(root: $0) != own }
        }
    }

    private func watch(_ client: GitClient, in repository: Repository) {
        let repo = client.repo, key = RepoKey(root: repo.root), repositoryKey = repository.key
        let watcher = makeWatcher(
            repo.root, repo.gitDir == repo.commonDir ? [repo.gitDir] : [repo.gitDir, repo.commonDir],
            { [weak self] in self?.refsChanged(repositoryKey) }, { [weak self] in self?.filesChanged(key, in: repositoryKey) }
        )
        repository.worktrees[key] = KeptWorktree(client: client, watcher: watcher)
        if !watcher.start() {
            let message = "FSEvents couldn't watch \(repo.root)."
            NSLog("Heres can't keep versions: %@", message)
            fail(repositoryKey, message: message)
        }
    }

    private func stop(_ worktree: KeptWorktree) {
        worktree.watcher.stop()
        worktree.cancelTimers()
    }

    // stops recording the repository while `work` runs, and for good once it succeeds
    private func retire<T: Sendable>(_ key: RepoKey, _ work: () async throws(GitError) -> T) async throws(GitError) -> T {
        let repository = repositories[key]
        repository?.stopping = true
        await repository?.last?.value
        let result: T
        do throws(GitError) {
            result = try await work()
        } catch {
            repository?.stopping = false
            throw error
        }
        if let repository { remove(repository) }
        failures[key] = nil
        return result
    }

    private func remove(_ repository: Repository) {
        for worktree in repository.worktrees.values { stop(worktree) }
        repository.worktrees = [:]
        repositories[repository.key] = nil
    }

    // lists a repository's worktrees again, as one may have been added or removed
    private func refsChanged(_ key: RepoKey) {
        guard let repository = repositories[key], !repository.isHistory, let runner else { return }
        track { [weak self] in
            do throws(GitError) {
                let listed = try Worktree.list(parsing: try await runner.run(.worktrees, in: URL(fileURLWithPath: key.path, isDirectory: true)))
                guard let self, self.repositories[key] === repository else { return }
                await self.update(repository, listed: listed, opening: false)
            } catch {
                self?.log("Heres can't list the worktrees of \(key.path)", error)
            }
        }
    }

    private func filesChanged(_ key: RepoKey, in repositoryKey: RepoKey) {
        guard let repository = repositories[repositoryKey], let worktree = repository.worktrees[key] else { return }
        if isWorking(worktree.client.repo.root) { worktree.claude = true }
        guard actions[key] == nil else {
            hold(.settled, claude: false, worktree: key)
            return
        }
        arm(.settle, after: Self.settleDelay, worktree: key, in: repositoryKey)
        if worktree.continuing == nil { arm(.continuing, after: Self.continuingInterval, worktree: key, in: repositoryKey) }
    }

    private func arm(_ kind: TimerKind, after delay: Duration, worktree key: RepoKey, in repositoryKey: RepoKey) {
        guard let worktree = repositories[repositoryKey]?.worktrees[key] else { return }
        let deadline = elapsed() + delay, sleep = sleep
        let task = Task { [weak self] in
            do {
                try await sleep(deadline)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.fire(kind, worktree: key, in: repositoryKey)
        }
        switch kind {
        case .settle:
            worktree.settle?.task.cancel()
            worktree.settle = Countdown(deadline: deadline, task: task)
        case .continuing:
            worktree.continuing?.task.cancel()
            worktree.continuing = Countdown(deadline: deadline, task: task)
        }
    }

    // while a session works, both wait: the turn's end records, and a settle timer checks again meanwhile
    private func fire(_ kind: TimerKind, worktree key: RepoKey, in repositoryKey: RepoKey) {
        guard let repository = repositories[repositoryKey], let worktree = repository.worktrees[key] else { return }
        switch kind {
        case .settle: worktree.settle = nil
        case .continuing: worktree.continuing = nil
        }
        if isWorking(worktree.client.repo.root) {
            worktree.claude = true
            if worktree.settle == nil { arm(.settle, after: Self.settleDelay, worktree: key, in: repositoryKey) }
            return
        }
        enqueue(kind == .settle ? .settled : .continuing, worktree: key, in: repository)
    }

    private func hold(_ trigger: VersionTrigger, claude: Bool, worktree key: RepoKey) {
        let previous = held[key]
        held[key] = Queued(trigger: previous?.trigger == .turn ? .turn : trigger, claude: claude || previous?.claude == true)
    }

    // a recording already queued for the worktree takes the trigger in, so triggers at once record one version
    private func enqueue(_ trigger: VersionTrigger, worktree key: RepoKey, in repository: Repository) {
        guard !repository.stopping, let worktree = repository.worktrees[key] else { return }
        if isWorking(worktree.client.repo.root) { worktree.claude = true }
        let claude = trigger == .turn || worktree.claude
        guard actions[key] == nil else {
            hold(trigger, claude: claude, worktree: key)
            return
        }
        worktree.cancelTimers()
        worktree.claude = false
        if let queued = worktree.queued {
            worktree.queued = Queued(trigger: trigger == .turn ? .turn : queued.trigger, claude: queued.claude || claude)
            return
        }
        worktree.queued = Queued(trigger: trigger, claude: claude)
        let previous = repository.last, repositoryKey = repository.key
        repository.last = track { [weak self] in
            await previous?.value
            await self?.record(key, in: repositoryKey)
        }
    }

    private func record(_ key: RepoKey, in repositoryKey: RepoKey) async {
        guard let repository = repositories[repositoryKey], !repository.stopping, let worktree = repository.worktrees[key],
            let queued = worktree.queued
        else { return }
        worktree.queued = nil
        guard actions[key] == nil else {
            hold(queued.trigger, claude: queued.claude, worktree: key)
            return
        }
        let request = VersionRequest(trigger: queued.trigger, agent: queued.claude ? "Claude" : nil, at: now(), temporaryFolder: histories)
        do throws(GitError) {
            try createHistories()
            let version = try await worktree.client.recordVersion(request)
            if version != nil { _ = try await worktree.client.pruneVersions(now: now(), calendar: calendar) }
            let cleared = failures.removeValue(forKey: repositoryKey) != nil
            if version != nil || cleared { onChange?([repositoryKey]) }
        } catch {
            if queued.claude { worktree.claude = true }
            log("Heres couldn't keep a version of \(worktree.client.repo.root)", error)
            fail(repositoryKey, error)
        }
    }

    private func createHistories() throws(GitError) {
        do {
            try FileManager.default.createDirectory(at: histories, withIntermediateDirectories: true)
        } catch {
            throw .failed(exitCode: -1, stderr: "Could not create \(histories.path): \(error.localizedDescription)")
        }
    }

    private func repository(holding worktree: RepoKey) -> Repository? {
        repositories.values.first { $0.worktrees[worktree] != nil }
    }

    private func fail(_ key: RepoKey, _ error: GitError) {
        fail(key, message: Self.message(error))
    }

    private func fail(_ key: RepoKey, message: String) {
        guard failures[key] != message else { return }
        failures[key] = message
        onChange?([key])
    }

    @discardableResult
    private func track(_ work: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let id = UUID()
        // the task runs on the main actor, so it is stored before it can finish
        let task = Task { [weak self] in
            await work()
            self?.tasks[id] = nil
        }
        tasks[id] = task
        return task
    }

    private func log(_ context: String, _ error: GitError) {
        NSLog("%@: %@", context, Self.message(error))
    }

    private static func message(_ error: GitError) -> String {
        guard case .failure(_, let message) = BridgeReply(error) else { return "\(error)" }
        return message
    }
}
