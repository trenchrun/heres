import Foundation
import GitCore
import os
import ProcessLookup

/// A server Heres started: the end of its output, and why it failed, nil while it runs.
struct ServerRun: Sendable, Equatable {
    let id: UUID, output: String, reason: String?
}

/// Why a server wasn't started.
enum ServerRunError: Error, Equatable {
    case portTaken(Int), programMissing(String), startFailed(String)

    /// The bridge's failure code.
    var code: String {
        switch self {
        case .portTaken: "portTaken"
        case .programMissing: "programMissing"
        case .startFailed: "startFailed"
        }
    }

    var message: String {
        switch self {
        case .portTaken(let port): "Port \(port) is taken, and .claude/launch.json gives this server no other."
        case .programMissing(let program) where program.contains("/"): "Heres found no program at \(program)."
        case .programMissing(let program): "Heres didn't find \(program) in the folders your terminal looks for programs in."
        case .startFailed(let reason): reason
        }
    }
}

/// The site servers Heres started, by worktree: starts, watches and stops them.
@MainActor
final class ServerRuns {
    @MainActor private final class Run {
        let id: UUID, server: LaunchServer, worktree: RepoKey, port: Int, group: ProcessGroup, process: Process, output: OutputTail
        // how its first process ended
        var end: String?
        var reason: String?
        var stop: Task<Void, Never>?

        init(id: UUID, server: LaunchServer, worktree: RepoKey, port: Int, process: Process, output: OutputTail) {
            self.id = id
            self.server = server
            self.worktree = worktree
            self.port = port
            self.process = process
            self.output = output
            group = ProcessGroup(of: process)
        }
    }

    private struct Start {
        let id: UUID, server: LaunchServer, worktree: RepoKey, task: Task<Result<UUID, ServerRunError>, Never>
    }

    private struct Record: Codable, Equatable {
        let pid: Int32, started: Int64, owner: SessionProcess
    }

    // how long a server's last output is waited for once its first process ended
    private static let outputWait: Duration = .milliseconds(500)

    private let records: URL
    private let shell: ShellEnvironment
    private let grace: Duration
    private let quitGrace: Duration
    private let owner = ProcessLookup.process(getpid()) ?? SessionProcess(pid: getpid(), started: 0)
    private var runs: [Run] = []
    private var starts: [Start] = []
    /// Runs with the worktree of each server that failed.
    var onEnd: (@MainActor (RepoKey) -> Void)?

    /// `grace` and `quitGrace` are how long a stopped server has to end by itself, from Stop and when Heres quits.
    init(records: URL, shell: ShellEnvironment, grace: Duration = .seconds(3), quitGrace: Duration = .seconds(2)) {
        self.records = records
        self.shell = shell
        self.grace = grace
        self.quitGrace = quitGrace
    }

    /// `started-servers.json` beside the state file.
    static func recordsURL(besides stateFile: URL) -> URL {
        stateFile.deletingLastPathComponent().appendingPathComponent("started-servers.json", isDirectory: false)
    }

    /// Starts an entry's server in a worktree and returns its id, or the id of the one that already starts or runs.
    func start(_ server: LaunchServer, in worktree: RepoKey) async throws(ServerRunError) -> UUID {
        if let start = starts.first(where: { $0.worktree == worktree && Self.isSameEntry($0.server, server) }) { return try await start.task.value.get() }
        let earlier = runs.first { $0.worktree == worktree && Self.isSameEntry($0.server, server) }
        if let earlier, earlier.stop == nil, !hasFailed(earlier) { return earlier.id }
        let id = UUID()
        let task = Task { () async -> Result<UUID, ServerRunError> in
            await earlier?.stop?.value
            do throws(ServerRunError) {
                try await launch(server, as: id, in: worktree)
                return .success(id)
            } catch {
                return .failure(error)
            }
        }
        starts.append(Start(id: id, server: server, worktree: worktree, task: task))
        defer { starts.removeAll { $0.id == id } }
        return try await task.value.get()
    }

    /// Stops a server that starts or runs, with every process of its group, and returns once they are gone.
    func stop(_ id: UUID) async {
        guard let run = run(id: id), !hasFailed(run) else { return }
        if run.stop == nil {
            run.stop = Task {
                await run.group.end(grace: grace)
                runs.removeAll { $0.id == id }
                writeRecords()
            }
        }
        await run.stop?.value
    }

    /// Stops a worktree's servers, those still being started included, and forgets its failed ones.
    func stopAll(in worktree: RepoKey) async {
        for start in starts where start.worktree == worktree { start.task.cancel() }
        starts.removeAll { $0.worktree == worktree }
        let stops = runs.filter { $0.worktree == worktree }.map { run in Task { await stop(run.id) } }
        for stop in stops { await stop.value }
        runs.removeAll { $0.worktree == worktree && $0.reason != nil }
    }

    /// The worktree's servers, the failed ones included.
    func started(in worktree: RepoKey) -> [StartedServer] {
        runs.filter { $0.worktree == worktree }.map { run in
            failIfEnded(run)
            return StartedServer(id: run.id, server: run.server, group: run.group.id, port: run.port)
        }
    }

    func run(_ id: UUID) -> ServerRun? {
        run(id: id).map { ServerRun(id: id, output: $0.output.text, reason: $0.reason) }
    }

    /// Ends what a Heres that no longer runs left running, and keeps the records of the ones that do.
    func stopLeftOver() async {
        let leftOver = readRecords().filter { !ProcessLookup.isRunning($0.owner) }, grace = grace
        guard !leftOver.isEmpty else { return }
        await withTaskGroup(of: Void.self) { group in
            for record in leftOver {
                guard let server = ProcessGroup(ledBy: SessionProcess(pid: record.pid, started: record.started)) else { continue }
                group.addTask { await server.end(grace: grace) }
            }
        }
        write(readRecords().filter { !leftOver.contains($0) })
    }

    /// Stops every server before it returns, for quitting.
    func stopAllNow() {
        for start in starts { start.task.cancel() }
        starts = []
        let groups = runs.filter { $0.reason == nil }.map(\.group)
        for group in groups { group.signal(SIGTERM) }
        let deadline = ContinuousClock.now + quitGrace
        while ContinuousClock.now < deadline, groups.contains(where: \.isAlive) { usleep(20_000) }
        for group in groups { group.signal(SIGKILL) }
        runs = []
        if !groups.isEmpty { writeRecords() }
    }

    // the last wait is the shell's, so a start cancelled by then starts nothing
    private func launch(_ server: LaunchServer, as id: UUID, in worktree: RepoKey) async throws(ServerRunError) {
        guard let command = server.command else { throw .startFailed(".claude/launch.json gives this server no command Heres can use.") }
        var environment = await shell.read().merging(command.environment) { $1 }
        guard !Task.isCancelled else { throw .startFailed("Heres stopped this server before it started.") }
        let folder = try Self.folder(command.folder, in: worktree)
        guard let program = ShellEnvironment.find(command.program, folder: folder, path: environment["PATH"] ?? "") else {
            throw .programMissing(command.program)
        }
        let port = try port(for: server.origin.port, fixed: command.fixedPort)
        environment["PORT"] = "\(port)"

        let process = Process(), pipe = Pipe(), output = OutputTail()
        process.executableURL = program
        process.arguments = command.moved(from: server.origin.port, to: port).arguments
        process.currentDirectoryURL = folder
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe
        process.terminationHandler = { [weak self] process in
            let status = process.terminationStatus
            let end = process.terminationReason == .exit ? "It ended with exit code \(status)" : "It was ended by signal \(status)"
            Task { await self?.firstProcessEnded(of: id, end) }
        }
        do {
            try process.run()
        } catch {
            throw .startFailed("Heres couldn't run \(program.path): \(error.localizedDescription)")
        }
        output.read(pipe.fileHandleForReading)
        // the entry's failure, wherever launch.json had it then
        let alike = runs.filter { $0.worktree == worktree && $0.reason != nil && Self.isSameCommand($0.server, server) }
        let replaced = alike.first { $0.server.entry == server.entry } ?? alike.first
        runs.removeAll { $0.id == replaced?.id }
        runs.append(Run(id: id, server: server, worktree: worktree, port: port, process: process, output: output))
        writeRecords()
    }

    private func firstProcessEnded(of id: UUID, _ end: String) async {
        guard let run = run(id: id) else { return }
        // the output ends with the last process that holds it, so the rest of the group has this long to end too
        await run.output.finished(within: Self.outputWait)
        guard runs.contains(where: { $0 === run }) else { return }
        run.end = end
        failIfEnded(run)
    }

    private func failIfEnded(_ run: Run) {
        guard let end = run.end, run.reason == nil, run.stop == nil, !run.group.isAlive else { return }
        run.reason = end
        writeRecords()
        onEnd?(run.worktree)
    }

    private func hasFailed(_ run: Run) -> Bool {
        failIfEnded(run)
        return run.reason != nil
    }

    private func run(id: UUID) -> Run? {
        runs.first { $0.id == id }
    }

    private static func isSameEntry(_ one: LaunchServer, _ other: LaunchServer) -> Bool {
        one.entry == other.entry && isSameCommand(one, other)
    }

    private static func isSameCommand(_ one: LaunchServer, _ other: LaunchServer) -> Bool {
        one.name == other.name && one.command == other.command
    }

    // the entry's folder with symlinks resolved, which must be in the worktree
    private static func folder(_ folder: String, in worktree: RepoKey) throws(ServerRunError) -> URL {
        let path = folder.isEmpty ? worktree.path : RepoKey(root: "\(worktree.path)/\(folder)").path, name = folder.isEmpty ? worktree.path : folder
        guard path == worktree.path || path.hasPrefix("\(worktree.path)/") else { throw .startFailed("The folder \(name) is outside this project's folder.") }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw .startFailed("There is no folder \(name).")
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private func port(for wanted: Int, fixed: Bool) throws(ServerRunError) -> Int {
        if ProcessLookup.isFree(port: wanted), !isPromised(wanted) { return wanted }
        if fixed { throw .portTaken(wanted) }
        guard let port = ProcessLookup.freePort() else { throw .startFailed("Port \(wanted) is taken, and Heres found no free one.") }
        return port
    }

    // whether a server Heres started was given the port and doesn't listen anywhere yet
    private func isPromised(_ port: Int) -> Bool {
        let given = runs.filter { $0.port == port && $0.group.isAlive }.map(\.group.id)
        return !given.isEmpty && !Set(ProcessLookup.listeners().map(\.group)).isSuperset(of: given)
    }

    private func writeRecords() {
        let own = runs.filter { $0.reason == nil }.compactMap { run in
            run.group.leader.map { Record(pid: $0.pid, started: $0.started, owner: owner) }
        }
        write(readRecords().filter { $0.owner != owner } + own)
    }

    private func readRecords() -> [Record] {
        do {
            return try JSONDecoder().decode([Record].self, from: Data(contentsOf: records))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        } catch {
            NSLog("Heres couldn't read the servers it started in %@ and replaces the file: %@", records.path, "\(error)")
            return []
        }
    }

    private func write(_ list: [Record]) {
        do {
            try FileManager.default.createDirectory(at: records.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(list).write(to: records, options: .atomic)
        } catch {
            NSLog("Heres couldn't write the servers it started to %@: %@", records.path, error.localizedDescription)
        }
    }
}

extension ServerRuns {
    /// A lookup's servers without the runs that are gone, forgetting the failed ones of `started` whose entry changed or runs by other means.
    func settled(_ servers: [SiteServer], of started: [StartedServer]) -> [SiteServer] {
        let shown = Set(servers.filter { $0.launch != nil }.compactMap(\.run)), looked = Set(started.map(\.id))
        runs.removeAll { $0.reason != nil && looked.contains($0.id) && !shown.contains($0.id) }
        return servers.filter { server in server.launch != nil || server.run.map { run(id: $0) != nil } ?? true }
    }

    /// How a lookup's server is doing, nil for one Heres didn't start.
    func siteRun(of server: SiteServer) -> SiteServerRun? {
        server.run.flatMap(run).map { run in
            let phase: SiteServerRun.Phase = run.reason != nil ? .failed : server.state == .running ? .running : .starting
            return SiteServerRun(id: run.id, phase: phase, output: run.output, reason: run.reason)
        }
    }
}

/// A program and the processes it started: the group it leads, or the program alone when it leads none.
struct ProcessGroup: Sendable {
    private static let killWait: Duration = .seconds(2)

    let id: Int32
    /// The program, nil when it ended before it could be read.
    let leader: SessionProcess?
    private let leads: Bool

    /// The group of a program that was just started.
    init(of process: Process) {
        let pid = process.processIdentifier, group = getpgid(pid)
        leader = ProcessLookup.process(pid)
        // a program that already ended has no group to read
        leads = group == pid || group < 0
        id = leads ? pid : group
    }

    /// The group of a recorded program; nil unless it still runs and leads one.
    init?(ledBy leader: SessionProcess) {
        guard leader.pid > 1, ProcessLookup.isRunning(leader), getpgid(leader.pid) == leader.pid else { return nil }
        (id, self.leader, leads) = (leader.pid, leader, true)
    }

    var isAlive: Bool {
        guard leads else { return leader.map(ProcessLookup.isRunning) ?? false }
        // once the group is gone, another process can have its number
        if let current = ProcessLookup.process(id), current != leader { return false }
        return kill(-id, 0) == 0
    }

    func signal(_ signal: Int32) {
        if isAlive { kill(leads ? -id : leader?.pid ?? id, signal) }
    }

    /// Sends SIGTERM, then SIGKILL to what is left after `grace`, and returns once none is.
    func end(grace: Duration) async {
        let start = ContinuousClock.now
        signal(SIGTERM)
        while isAlive {
            let elapsed = ContinuousClock.now - start
            if elapsed > grace { signal(SIGKILL) }
            if elapsed > grace + Self.killWait {
                NSLog("Heres couldn't end the process group %d.", id)
                return
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }
}

/// The last 16 KB of a program's output, read as it comes.
final class OutputTail: Sendable {
    private static let limit = 16 << 10

    private struct State {
        var bytes = Data(), isCut = false, isFinished = false
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    /// The output as UTF-8, with invalid bytes replaced.
    var text: String {
        let (bytes, isCut) = state.withLock { ($0.bytes, $0.isCut) }
        // a cut can leave the end of a character first
        let partial = isCut ? bytes.prefix(3).prefix { $0 & 0xC0 == 0x80 }.count : 0
        return String(decoding: bytes.dropFirst(partial), as: UTF8.self)
    }

    /// Reads a pipe until its writers close it.
    func read(_ handle: FileHandle) {
        handle.readabilityHandler = { [state] handle in
            let chunk = handle.availableData
            if chunk.isEmpty { handle.readabilityHandler = nil }
            state.withLock { state in
                state.isFinished = chunk.isEmpty
                state.bytes.append(chunk)
                guard state.bytes.count > Self.limit else { return }
                state.bytes = Data(state.bytes.suffix(Self.limit))
                state.isCut = true
            }
        }
    }

    /// Waits for the output's end, at most for `limit`.
    func finished(within limit: Duration) async {
        let deadline = ContinuousClock.now + limit
        while ContinuousClock.now < deadline, !state.withLock({ $0.isFinished }) { try? await Task.sleep(for: .milliseconds(10)) }
    }
}
