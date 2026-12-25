import Foundation
import GitCore
import os
import RepoBuilder
import Testing
@testable import Heres

// 2027-01-15 08:00:00 UTC, the manual clock's zero
private let start = Date(timeIntervalSince1970: 1_800_000_000)
private let day: TimeInterval = 86_400

/// A clock that moves only when a test advances it.
private final class ManualClock: Clock, Sendable {
    struct Instant: InstantProtocol {
        var offset: Duration

        func advanced(by duration: Duration) -> Instant { Instant(offset: offset + duration) }
        func duration(to other: Instant) -> Duration { other.offset - offset }
        static func < (lhs: Instant, rhs: Instant) -> Bool { lhs.offset < rhs.offset }
    }

    private struct Sleeper: Sendable {
        let id: UUID
        let deadline: Instant
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State: Sendable {
        var now = Instant(offset: .zero)
        var sleepers: [Sleeper] = []
        var cancelled: Set<UUID> = []
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    var now: Instant { state.withLock { $0.now } }
    var minimumResolution: Duration { .zero }
    var date: Date { start + Double(now.offset.components.seconds) }

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let due = state.withLock { state in
                    guard !state.cancelled.contains(id), deadline > state.now else { return true }
                    state.sleepers.append(Sleeper(id: id, deadline: deadline, continuation: continuation))
                    return false
                }
                if due { continuation.resume() }
            }
        } onCancel: {
            let sleeper = state.withLock { state -> Sleeper? in
                state.cancelled.insert(id)
                guard let index = state.sleepers.firstIndex(where: { $0.id == id }) else { return nil }
                return state.sleepers.remove(at: index)
            }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
        try Task.checkCancellation()
    }

    func advance(seconds: Int) {
        let due = state.withLock { state in
            state.now = state.now.advanced(by: .seconds(seconds))
            let now = state.now
            let due = state.sleepers.filter { $0.deadline <= now }
            state.sleepers.removeAll { $0.deadline <= now }
            return due
        }
        for sleeper in due { sleeper.continuation.resume() }
    }
}

@MainActor
private final class FakeWatcher: FolderWatching {
    let root: RepoKey
    let onRefsChange: @MainActor () -> Void
    let onWorkingTreeChange: @MainActor () -> Void
    var otherWorktrees: [String] = []
    var isWatching = false

    init(root: String, onRefsChange: @escaping @MainActor () -> Void, onWorkingTreeChange: @escaping @MainActor () -> Void) {
        self.root = RepoKey(root: root)
        self.onRefsChange = onRefsChange
        self.onWorkingTreeChange = onWorkingTreeChange
    }

    func start() -> Bool {
        isWatching = true
        return true
    }

    func stop() {
        isWatching = false
    }
}

private struct Recorded: Equatable {
    let ref: String
    let trigger: String
    let agent: String?
}

@MainActor
private final class Keeping {
    let folder: URL
    let clock = ManualClock()
    var watchers: [FakeWatcher] = []
    var working: Set<RepoKey> = []
    private var keeperIfMade: VersionKeeper?

    var keptFile: URL { folder.appendingPathComponent("versions.json") }
    var histories: URL { folder.appendingPathComponent("Versions", isDirectory: true) }
    var pictures: URL { folder.appendingPathComponent("site-pictures", isDirectory: true) }

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("heres-keeper-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    var keeper: VersionKeeper {
        if let keeperIfMade { return keeperIfMade }
        let home = folder, clock = clock
        let keeper = VersionKeeper(
            keptFile: keptFile, histories: histories, pictures: pictures, runner: { () throws(GitError) -> GitRunner in try runner(home: home) },
            isWorking: { [unowned self] in working.contains(RepoKey(root: $0)) }, clock: clock, now: { clock.date }, calendar: utc(),
            makeWatcher: { [unowned self] root, _, onRefsChange, onWorkingTreeChange in
                let watcher = FakeWatcher(root: root, onRefsChange: onRefsChange, onWorkingTreeChange: onWorkingTreeChange)
                watchers.append(watcher)
                return watcher
            })
        keeperIfMade = keeper
        return keeper
    }

    func keep(_ repos: RepoBuilder...) throws {
        for repo in repos { try KeptFolders.set(true, commonDir: repo.root.appendingPathComponent(".git").path, in: keptFile) }
    }

    func started() async -> VersionKeeper {
        keeper.start()
        await keeper.idle()
        return keeper
    }

    func book() throws -> URL {
        let book = folder.appendingPathComponent("book", isDirectory: true)
        try FileManager.default.createDirectory(at: book, withIntermediateDirectories: true)
        try Data("one\n".utf8).write(to: book.appendingPathComponent("chapter.txt"))
        return book
    }

    func keepPicture(of client: GitClient) async throws -> (tree: CommitHash, picture: SitePicture) {
        let version = try #require(try await client.resolveCommit(Revision("HEAD"))), tree = try await client.tree(of: version)
        let picture = SitePicture(version: version, address: "/", takenAt: start, cut: [])
        try SitePictures.keep(picture, images: [1280: Data([1]), 390: Data([2])], tree: tree, commonDir: client.repo.commonDir, in: pictures)
        return (tree, picture)
    }

    func changed(_ root: URL) {
        watcher(root)?.onWorkingTreeChange()
    }

    func refsChanged(_ root: URL) {
        watcher(root)?.onRefsChange()
    }

    private func watcher(_ root: URL) -> FakeWatcher? {
        let key = RepoKey(root: root.path)
        return watchers.last(where: { $0.root == key && $0.isWatching })
    }

    func advance(seconds: Int) async {
        clock.advance(seconds: seconds)
        await keeper.idle()
    }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
    }
}

@Suite @MainActor struct VersionKeeperTests {
    @Test func anEditRecordsAMinuteAfterItAndNotBefore() async throws {
        let (repo, keeping) = try keptRepo()
        defer { clean(repo, keeping) }
        _ = await keeping.started()
        try repo.write("a.txt", "a2\n")
        keeping.changed(repo.root)

        await keeping.advance(seconds: 59)
        let before = try await versions(repo)
        await keeping.advance(seconds: 1)

        #expect(before == [])
        #expect(try await versions(repo).map(\.trigger) == ["settled"])
    }

    @Test func editsEveryThirtySecondsRecordAtTenMinutes() async throws {
        let (repo, keeping) = try keptRepo()
        defer { clean(repo, keeping) }
        _ = await keeping.started()

        for edit in 0..<19 {
            try repo.write("a.txt", "a\(edit)\n")
            keeping.changed(repo.root)
            await keeping.advance(seconds: 30)
        }
        try repo.write("a.txt", "a19\n")
        keeping.changed(repo.root)
        let before = try await versions(repo)
        await keeping.advance(seconds: 30)

        #expect(before == [])
        #expect(try await versions(repo).map(\.trigger) == ["continuing"])
    }

    @Test func aTurnRecordsAtOnceCreditedToClaude() async throws {
        let (repo, keeping) = try keptRepo()
        defer { clean(repo, keeping) }
        let keeper = await keeping.started()
        try repo.write("a.txt", "a2\n")

        keeper.turnEnded(worktrees: [repo.root.path])
        await keeper.idle()

        let recorded = try await versions(repo)
        #expect(recorded.map(\.trigger) == ["turn"])
        #expect(recorded.map(\.agent) == ["Claude"])
    }

    @Test func whileASessionWorksSettledWaitsAndTheVersionIsCreditedToClaude() async throws {
        let (repo, keeping) = try keptRepo()
        defer { clean(repo, keeping) }
        _ = await keeping.started()
        keeping.working = [RepoKey(root: repo.root.path)]
        try repo.write("a.txt", "a2\n")
        keeping.changed(repo.root)

        await keeping.advance(seconds: 60)
        let whileWorking = try await versions(repo)
        keeping.working = []
        await keeping.advance(seconds: 60)

        #expect(whileWorking == [])
        let recorded = try await versions(repo)
        #expect(recorded.map(\.trigger) == ["settled"])
        #expect(recorded.map(\.agent) == ["Claude"])
    }

    @Test func aVersionWithoutASessionIsHeres() async throws {
        let (repo, keeping) = try keptRepo()
        defer { clean(repo, keeping) }
        _ = await keeping.started()
        try repo.write("a.txt", "a2\n")
        keeping.changed(repo.root)

        await keeping.advance(seconds: 60)

        #expect(try await versions(repo).map(\.agent) == [nil])
    }

    @Test func anActionHoldsRecordingUntilItEnds() async throws {
        let (repo, keeping) = try keptRepo()
        defer { clean(repo, keeping) }
        let keeper = await keeping.started()
        keeper.actionStarted(worktree: repo.root.path)
        try repo.write("a.txt", "a2\n")
        keeping.changed(repo.root)

        await keeping.advance(seconds: 600)
        let during = try await versions(repo)
        keeper.actionEnded(worktree: repo.root.path)
        await keeper.idle()

        #expect(during == [])
        #expect(try await versions(repo).count == 1)
    }

    @Test func anActionWithoutAChangeRecordsNothingWhenItEnds() async throws {
        let (repo, keeping) = try keptRepo()
        defer { clean(repo, keeping) }
        let keeper = await keeping.started()
        try repo.write("a.txt", "a2\n")
        keeper.actionStarted(worktree: repo.root.path)

        keeper.actionEnded(worktree: repo.root.path)
        await keeper.idle()

        #expect(try await versions(repo) == [])
    }

    @Test func launchRecordsChangedFoldersAndSkipsUnchangedOnes() async throws {
        let (changed, keeping) = try keptRepo()
        let unchanged = try makeRepo()
        defer {
            clean(changed, keeping)
            try? unchanged.remove()
        }
        try keeping.keep(unchanged)
        try changed.write("new.txt", "new\n")

        _ = await keeping.started()

        #expect(try await versions(changed).map(\.trigger) == ["opened"])
        #expect(try await versions(unchanged) == [])
    }

    @Test func launchRecordsAChangedFolderInItsHistory() async throws {
        let keeping = try Keeping()
        defer { keeping.remove() }
        let folder = keeping.folder.appendingPathComponent("book", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("one\n".utf8).write(to: folder.appendingPathComponent("chapter.txt"))
        let history = try await FolderHistory.create(for: folder, in: keeping.histories, runner: try runner(home: keeping.folder), at: start - day)
        try Data("two\n".utf8).write(to: folder.appendingPathComponent("chapter.txt"))

        let keeper = await keeping.started()

        #expect(try await history.versionCount() == 2)
        #expect(keeper.keeps(repository: RepoKey(root: history.repo.commonDir)))
    }

    @Test func aLinkedWorktreeRecordsInItsOwnFolderID() async throws {
        let (repo, keeping) = try keptRepo()
        defer { clean(repo, keeping) }
        let worktree = repo.builder(forWorktree: try repo.addWorktree(branch: "feature"))
        _ = await keeping.started()
        try worktree.write("a.txt", "feature\n")
        keeping.changed(worktree.root)

        await keeping.advance(seconds: 60)

        let folderID = KeptVersions.folderID(RepoKey(root: worktree.root.path))
        #expect(try await versions(repo).map { $0.ref.hasPrefix(KeptVersions.refPrefix + folderID + "/") } == [true])
    }

    @Test func aWorktreeAddedLaterIsWatchedAfterARefsChange() async throws {
        let (repo, keeping) = try keptRepo()
        defer { clean(repo, keeping) }
        let keeper = await keeping.started()
        let worktree = repo.builder(forWorktree: try repo.addWorktree(branch: "feature"))

        keeping.refsChanged(repo.root)
        await keeper.idle()
        try worktree.write("a.txt", "feature\n")
        keeping.changed(worktree.root)
        await keeping.advance(seconds: 60)

        #expect(try await versions(repo).count == 1)
    }

    @Test func aMissingFolderIsSkipped() async throws {
        let (repo, keeping) = try keptRepo()
        defer { clean(repo, keeping) }
        let missing = keeping.folder.appendingPathComponent("gone/.git").path
        try KeptFolders.set(true, commonDir: missing, in: keeping.keptFile)
        try repo.write("new.txt", "new\n")

        let keeper = await keeping.started()

        #expect(try await versions(repo).count == 1)
        #expect(keeper.failure(of: RepoKey(root: missing)) == nil)
    }

    @Test func aFailingRecordingReportsAFailureThatTheNextSuccessClears() async throws {
        let (repo, keeping) = try keptRepo()
        defer { clean(repo, keeping) }
        let keeper = await keeping.started()
        let key = RepoKey(root: repo.root.appendingPathComponent(".git").path)
        var reported: [Set<RepoKey>] = []
        keeper.onChange = { reported.append($0) }
        // a file where the versions' refs folder goes fails update-ref
        try repo.write(".git/refs/heres", "not a folder\n")
        try repo.write("a.txt", "a2\n")
        keeping.changed(repo.root)

        await keeping.advance(seconds: 60)
        let failure = keeper.failure(of: key)
        try FileManager.default.removeItem(at: repo.root.appendingPathComponent(".git/refs/heres"))
        try repo.write("a.txt", "a3\n")
        keeping.changed(repo.root)
        await keeping.advance(seconds: 60)

        #expect(failure != nil)
        #expect(keeper.failure(of: key) == nil)
        #expect(reported == [[key], [key]])
        #expect(try await versions(repo).count == 1)
    }

    @Test func retentionRunsAfterRecording() async throws {
        let (repo, keeping) = try keptRepo()
        defer { clean(repo, keeping) }
        let client = try await open(repo, keeping)
        try repo.write("new.txt", "new\n")
        let old = try #require(try await client.recordVersion(VersionRequest(
            trigger: .settled, agent: nil, at: start - 100 * day, temporaryFolder: keeping.folder
        )))
        _ = await keeping.started()
        try repo.write("a.txt", "a2\n")
        keeping.changed(repo.root)

        await keeping.advance(seconds: 60)

        let recorded = try await versions(repo)
        #expect(recorded.count == 1)
        #expect(recorded.first?.ref != old.ref.value)
    }

    @Test func twoTriggersAtOnceRecordOneVersion() async throws {
        let (repo, keeping) = try keptRepo()
        defer { clean(repo, keeping) }
        let keeper = await keeping.started()
        try repo.write("a.txt", "a2\n")
        keeping.changed(repo.root)

        keeping.clock.advance(seconds: 60)
        keeper.turnEnded(worktrees: [repo.root.path])
        keeper.turnEnded(worktrees: [repo.root.path])
        await keeper.idle()

        #expect(try await versions(repo).count == 1)
    }

    @Test func turningOnRecordsTheChangedFilesAndKeepsTheRepository() async throws {
        let keeping = try Keeping()
        let repo = try makeRepo()
        defer { clean(repo, keeping) }
        let keeper = await keeping.started()
        try repo.write("new.txt", "new\n")
        let client = try await open(repo, keeping)

        try await keeper.setKeeps(true, client: client)
        await keeper.idle()

        #expect(try await versions(repo).map(\.trigger) == ["opened"])
        #expect(try KeptFolders.read(from: keeping.keptFile).keepsVersions(commonDir: client.repo.commonDir))
        #expect(keeper.keeps(repository: RepoKey(root: client.repo.commonDir)))
    }

    @Test func turningOffDeletesTheVersionsAndTheEntryAndStopsWatching() async throws {
        let (repo, keeping) = try keptRepo()
        defer { clean(repo, keeping) }
        try repo.write("new.txt", "new\n")
        let keeper = await keeping.started()
        let client = try await open(repo, keeping)
        let before = try await versions(repo).count

        try await keeper.setKeeps(false, client: client)

        #expect(before == 1)
        #expect(try await versions(repo) == [])
        #expect(try KeptFolders.read(from: keeping.keptFile).repositories == [])
        #expect(!keeper.keeps(repository: RepoKey(root: client.repo.commonDir)))
        #expect(!keeping.watchers.contains { $0.isWatching })
    }

    @Test func aNewHistoryIsWatchedAndRecordsAfterAnEdit() async throws {
        let keeping = try Keeping()
        defer { keeping.remove() }
        let folder = try keeping.book()
        let keeper = await keeping.started()

        let history = try await keeper.keepHistory(of: folder)
        let first = try await history.versionCount()
        try Data("two\n".utf8).write(to: folder.appendingPathComponent("chapter.txt"))
        keeping.changed(folder)
        await keeping.advance(seconds: 60)

        #expect(first == 1)
        #expect(try await history.versionCount() == 2)
        #expect(keeper.keeps(repository: RepoKey(root: history.repo.commonDir)))
    }

    @Test func startTrackingKeepsTheNewRepositoryAndDeletesTheHistory() async throws {
        let keeping = try Keeping()
        defer { keeping.remove() }
        let folder = try keeping.book()
        let keeper = await keeping.started()
        let history = try await keeper.keepHistory(of: folder)

        let repository = try await keeper.startTracking(history)
        await keeper.idle()
        try Data("two\n".utf8).write(to: folder.appendingPathComponent("chapter.txt"))
        keeping.changed(folder)
        await keeping.advance(seconds: 60)

        let key = RepoKey(root: repository.repo.commonDir)
        #expect(try KeptFolders.read(from: keeping.keptFile).keepsVersions(commonDir: repository.repo.commonDir))
        #expect(keeper.keeps(repository: key))
        #expect(!keeper.keeps(repository: RepoKey(root: history.repo.commonDir)))
        #expect(FolderHistory.find(for: folder, in: keeping.histories) == nil)
        #expect(try await repository.versionCount() == 2)
        #expect(keeping.watchers.filter(\.isWatching).count == 1)
    }

    @Test func afterStoppingAHistoryNothingIsWatched() async throws {
        let keeping = try Keeping()
        defer { keeping.remove() }
        let folder = try keeping.book()
        let keeper = await keeping.started()
        let history = try await keeper.keepHistory(of: folder)

        try await keeper.deleteHistory(history)
        try Data("two\n".utf8).write(to: folder.appendingPathComponent("chapter.txt"))
        keeping.changed(folder)
        await keeping.advance(seconds: 60)

        #expect(FolderHistory.find(for: folder, in: keeping.histories) == nil)
        #expect(!keeper.keeps(repository: RepoKey(root: history.repo.commonDir)))
        #expect(!keeping.watchers.contains { $0.isWatching })
        #expect(keeper.failure(of: RepoKey(root: history.repo.commonDir)) == nil)
    }

    @Test func aTrackedHistorysPicturesAreFoundThroughTheNewRepository() async throws {
        let keeping = try Keeping()
        defer { keeping.remove() }
        let folder = try keeping.book()
        let keeper = await keeping.started()
        let history = try await keeper.keepHistory(of: folder)
        let kept = try await keeping.keepPicture(of: history)

        let repository = try await keeper.startTracking(history)

        #expect(try SitePictures.pictures(tree: kept.tree, commonDir: repository.repo.commonDir, in: keeping.pictures) == [kept.picture])
        #expect(try FileManager.default.contentsOfDirectory(atPath: keeping.pictures.path).count == 1)
    }

    @Test func aDeletedHistoryLosesItsPictures() async throws {
        let keeping = try Keeping()
        defer { keeping.remove() }
        let folder = try keeping.book()
        let keeper = await keeping.started()
        let history = try await keeper.keepHistory(of: folder)
        _ = try await keeping.keepPicture(of: history)

        try await keeper.deleteHistory(history)

        #expect(try FileManager.default.contentsOfDirectory(atPath: keeping.pictures.path) == [])
    }

    @Test func aRepositorysClientCantStopAHistory() async throws {
        let (repo, keeping) = try keptRepo()
        defer { clean(repo, keeping) }
        let keeper = await keeping.started()
        let client = try await open(repo, keeping)

        await #expect(throws: GitError.self) { try await keeper.deleteHistory(client) }
        #expect(FileManager.default.fileExists(atPath: client.repo.gitDir))
        #expect(keeper.keeps(repository: RepoKey(root: client.repo.commonDir)))
    }
}

private func utc() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

private func runner(home: URL) throws(GitError) -> GitRunner {
    let environment = ProcessInfo.processInfo.environment.merging(["HOME": home.path, "XDG_CONFIG_HOME": home.path]) { $1 }
    return GitRunner(git: try GitLocator.find(), environment: environment)
}

private func makeRepo() throws -> RepoBuilder {
    let repo = try RepoBuilder()
    do {
        try repo.write("a.txt", "a\n")
        try repo.commit("One")
        return repo
    } catch {
        try? repo.remove()
        throw error
    }
}

@MainActor
private func keptRepo() throws -> (RepoBuilder, Keeping) {
    let repo = try makeRepo()
    do {
        let keeping = try Keeping()
        try keeping.keep(repo)
        return (repo, keeping)
    } catch {
        try? repo.remove()
        throw error
    }
}

@MainActor
private func clean(_ repo: RepoBuilder, _ keeping: Keeping) {
    try? repo.remove()
    keeping.remove()
}

@MainActor
private func open(_ repo: RepoBuilder, _ keeping: Keeping) async throws -> GitClient {
    try await GitClient.open(repo.root, runner: runner(home: keeping.folder))
}

// every folder's versions in the repository, newest first
@MainActor
private func versions(_ repo: RepoBuilder) async throws -> [Recorded] {
    let client = try await GitClient.open(repo.root, runner: runner(home: repo.directory))
    let output = try #require(try await client.run(.versions).outputs["versions"])
    return try output.split(separator: "\u{0}\n").map { record in
        let fields = record.split(separator: "\u{0}", omittingEmptySubsequences: false)
        let body = try #require(fields.last?.split(separator: "\n").last)
        let json = try #require(try JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
        return Recorded(ref: String(fields[0]), trigger: try #require(json["trigger"] as? String), agent: json["agent"] as? String)
    }
}
