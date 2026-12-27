import Foundation
import GitCore
import ProcessLookup
import Testing
@testable import Heres

private let listens = #"exec /usr/bin/nc -lk 127.0.0.1 "$PORT""#

/// A scratch worktree with scripts as servers, whose shell gives the environment it inherits.
@MainActor private final class Site {
    let root: URL
    let runs: ServerRuns
    var worktree: RepoKey { RepoKey(root: root.appendingPathComponent("site").path) }
    var records: URL { root.appendingPathComponent("state/started-servers.json") }

    init(shell: String = #"eval "$4""#, grace: Duration = .seconds(5)) throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("heres-runs-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("site"), withIntermediateDirectories: true)
        let file = root.appendingPathComponent("shell")
        try Data("#!/bin/sh\n\(shell)\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        let environment = ShellEnvironment(
            shell: file, home: root, inherited: ["PATH": "/usr/bin:/bin", "FROM_SHELL": "shell", "BOTH": "shell", "PORT": "1"], timeout: .seconds(10),
            temporaryFolder: root
        )
        runs = ServerRuns(records: root.appendingPathComponent("state/started-servers.json"), shell: environment, grace: grace, quitGrace: grace)
    }

    func close() {
        runs.stopAllNow()
        try? FileManager.default.removeItem(at: root)
    }

    /// Another Heres on the same records.
    func another() -> ServerRuns {
        ServerRuns(records: records, shell: ShellEnvironment(shell: root, home: root, inherited: [:], timeout: .seconds(1)), grace: .seconds(5))
    }

    func resolved(_ named: [LaunchServer]) -> [SiteServer] {
        SiteServers.resolve(named: named, started: runs.started(in: worktree), listeners: ProcessLookup.listeners(), worktree: worktree, others: [])
    }

    func phase(_ server: LaunchServer) -> SiteServerRun.Phase? {
        resolved([server]).first.flatMap(runs.siteRun)?.phase
    }

    /// Whether the worktree's only server failed, without a lookup of the listening processes.
    func hasFailed() -> Bool {
        runs.started(in: worktree).first.flatMap { runs.run($0.id) }?.reason != nil
    }

    func text(_ file: String) -> String? {
        try? String(contentsOf: root.appendingPathComponent("site/\(file)"), encoding: .utf8).trimmingCharacters(in: .newlines)
    }

    func pid(_ file: String) async -> Int32? {
        _ = await eventually { text(file).flatMap(Int32.init) != nil }
        return text(file).flatMap(Int32.init)
    }

    func recorded() throws -> [[String: JSONValue]] {
        try JSONDecoder().decode([[String: JSONValue]].self, from: Data(contentsOf: records))
    }

    func failure(_ server: LaunchServer) async -> ServerRunError? {
        do throws(ServerRunError) {
            _ = try await runs.start(server, in: worktree)
            return nil
        } catch {
            return error
        }
    }
}

private func freePort() throws -> Int {
    try #require(ProcessLookup.freePort())
}

private func server(
    _ script: String, port: Int, name: String = "web", entry: Int = 0, folder: String = "", environment: [String: String] = [:], fixedPort: Bool = false,
    arguments: [String] = []
) -> LaunchServer {
    let command = LaunchCommand(program: "sh", arguments: ["-c", script, "sh"] + arguments, folder: folder, environment: environment, fixedPort: fixedPort)
    return LaunchServer(name: name, origin: ServerOrigin(localPort: port), attaches: false, entry: entry, command: command)
}

private func isRunning(_ pid: Int32) -> Bool {
    kill(pid, 0) == 0
}

@Suite @MainActor struct ServerRunsTests {
    @Test func aScriptThatListensGoesFromStartingToRunningOnItsPort() async throws {
        let site = try Site(), port = try freePort(), web = server("while [ ! -f go ]; do sleep 0.02; done; \(listens)", port: port)
        defer { site.close() }

        let id = try await site.runs.start(web, in: site.worktree)
        let waiting = site.phase(web)
        try Data().write(to: site.root.appendingPathComponent("site/go"))

        #expect(waiting == .starting)
        #expect(await eventually { site.phase(web) == .running })
        #expect(site.resolved([web]).map(\.origin.port) == [port])
        #expect(site.runs.run(id) == ServerRun(id: id, output: "", reason: nil))
    }

    @Test func aServerGetsTheShellsVariablesThenItsOwnThenThePortInItsFolder() async throws {
        let site = try Site(), port = try freePort()
        defer { site.close() }
        try FileManager.default.createDirectory(at: site.root.appendingPathComponent("site/apps/web"), withIntermediateDirectories: true)
        let script = #"echo "$FROM_SHELL $BOTH $OWN $PORT $1 $(cat)" > out; pwd -P >> out; sleep 30"#
        let web = server(script, port: port, folder: "apps/web", environment: ["BOTH": "entry", "OWN": "entry", "PORT": "2"], arguments: ["--port=\(port)"])

        _ = try await site.runs.start(web, in: site.worktree)

        #expect(await eventually { site.text("apps/web/out")?.contains("\n") == true })
        let lines = site.text("apps/web/out")?.split(separator: "\n") ?? []
        #expect(lines.first == "shell entry entry \(port) --port=\(port) ")
        #expect(lines.last.map { RepoKey(root: String($0)).path } == "\(site.worktree.path)/apps/web")
    }

    @Test func aTakenPortIsMovedUnlessOnlyItWillDo() async throws {
        let site = try Site(), other = try Site(), port = try freePort()
        defer {
            site.close()
            other.close()
        }
        let taken = server(listens, port: port), moved = server(#"echo "$PORT $1" > out; \#(listens)"#, port: port, arguments: ["--port=\(port)"])
        _ = try await other.runs.start(taken, in: other.worktree)
        try #require(await eventually { other.phase(taken) == .running })

        #expect(await site.failure(server(listens, port: port, fixedPort: true)) == .portTaken(port))
        _ = try await site.runs.start(moved, in: site.worktree)

        #expect(await eventually { site.phase(moved) == .running })
        let used = try #require(site.resolved([moved]).first?.origin.port)
        #expect(used != port)
        #expect(site.text("out") == "\(used) --port=\(used)")
    }

    @Test func aPortGivenToAServerThatDoesntListenYetIsTaken() async throws {
        let site = try Site(), port = try freePort(), web = server("sleep 30", port: port)
        defer { site.close() }
        _ = try await site.runs.start(web, in: site.worktree)

        #expect(await site.failure(server("sleep 30", port: port, name: "api", entry: 1, fixedPort: true)) == .portTaken(port))
    }

    @Test(arguments: [("echo out; echo err >&2; exit 127", "out\nerr\n", "It ended with exit code 127"), ("kill -9 $$", "", "It was ended by signal 9")])
    func aScriptThatEndsHasFailedWithItsOutputAndReason(script: String, output: String, reason: String) async throws {
        let site = try Site(), web = server(script, port: try freePort())
        defer { site.close() }
        var ended: [RepoKey] = []
        site.runs.onEnd = { ended.append($0) }

        let id = try await site.runs.start(web, in: site.worktree)

        #expect(await eventually { !ended.isEmpty })
        #expect(site.runs.run(id) == ServerRun(id: id, output: output, reason: reason))
        #expect(site.phase(web) == .failed)
        #expect(ended == [site.worktree])
        #expect(try site.recorded().isEmpty)
    }

    @Test func onlyTheLast16KBOfALongOutputAreKept() async throws {
        let site = try Site()
        defer { site.close() }
        // é is 2 bytes, and the last newline makes the cut fall inside one
        let web = server(#"/usr/bin/perl -e 'print "start"; print "\xC3\xA9" x 20000; print "\n"'"#, port: try freePort())

        let id = try await site.runs.start(web, in: site.worktree)

        #expect(await eventually { site.runs.run(id)?.reason != nil })
        #expect(site.runs.run(id)?.output == String(repeating: "é", count: 8_191) + "\n")
    }

    @Test func aServerWhoseFirstProcessEndedStillRunsWhileItsChildListens() async throws {
        let site = try Site(), web = server("(\(listens)) & echo $! > child", port: try freePort())
        defer { site.close() }

        let id = try await site.runs.start(web, in: site.worktree)
        let child = try #require(await site.pid("child"))

        #expect(await eventually { site.phase(web) == .running })
        try await Task.sleep(for: .milliseconds(700))
        #expect(site.phase(web) == .running)
        kill(child, SIGTERM)
        #expect(await eventually { site.hasFailed() })
        #expect(site.runs.run(id)?.reason == "It ended with exit code 0")
    }

    @Test(arguments: [("", Duration.seconds(5)), ("trap '' TERM;", .milliseconds(200))])
    func stoppingEndsEveryProcessOfTheGroup(trap: String, grace: Duration) async throws {
        let site = try Site(grace: grace), web = server("\(trap) echo $$ > first; sleep 30 & echo $! > child; wait; sleep 30", port: try freePort())
        defer { site.close() }
        var ended = false
        site.runs.onEnd = { _ in ended = true }
        let id = try await site.runs.start(web, in: site.worktree)
        let first = try #require(await site.pid("first")), child = try #require(await site.pid("child"))
        let recorded = try site.recorded().map { $0["pid"] }

        await site.runs.stop(id)

        #expect(!isRunning(first) && !isRunning(child))
        #expect(site.runs.run(id) == nil)
        #expect(site.runs.started(in: site.worktree).isEmpty)
        #expect(!ended)
        #expect(recorded == [.number(Double(first))])
        #expect(try site.recorded().isEmpty)
    }

    @Test func quittingEndsEveryServerBeforeItGoesOn() async throws {
        let site = try Site(grace: .milliseconds(200)), web = server("trap '' TERM; echo $$ > first; sleep 30", port: try freePort())
        defer { site.close() }
        _ = try await site.runs.start(web, in: site.worktree)
        let first = try #require(await site.pid("first"))

        site.runs.stopAllNow()

        #expect(await eventually { !isRunning(first) })
        #expect(try site.recorded().isEmpty)
    }

    @Test func aServerThatEndsAsHeresQuitsIsntReportedAsFailed() async throws {
        let site = try Site(), web = server("echo $$ > first; sleep 30 &", port: try freePort())
        defer { site.close() }
        var ended = false
        site.runs.onEnd = { _ in ended = true }
        _ = try await site.runs.start(web, in: site.worktree)
        let first = try #require(await site.pid("first"))
        try #require(await eventually { !isRunning(first) })

        site.runs.stopAllNow()
        try await Task.sleep(for: .milliseconds(700))

        #expect(!ended)
    }

    @Test func stoppingAWorktreesServersDuringAStartLeavesNothingRunning() async throws {
        let site = try Site(shell: #"touch site/reading; while [ ! -f go ]; do sleep 0.02; done; eval "$4""#)
        defer { site.close() }
        let web = server("touch started; sleep 30", port: try freePort())
        let start = Task { await site.failure(web) }
        try #require(await eventually { site.text("reading") != nil })

        await site.runs.stopAll(in: site.worktree)
        try Data().write(to: site.root.appendingPathComponent("go"))

        #expect(await start.value == .startFailed("Heres stopped this server before it started."))
        #expect(site.runs.started(in: site.worktree).isEmpty)
        #expect(site.text("started") == nil)
    }

    @Test func stoppingAWorktreeForgetsItsFailuresAndKeepsAnothersServers() async throws {
        let site = try Site(), other = RepoKey(root: site.root.path)
        let web = server("sleep 30", port: try freePort()), fails = server("exit 1", port: try freePort(), entry: 1)
        defer { site.close() }
        let kept = try await site.runs.start(web, in: other)
        _ = try await site.runs.start(web, in: site.worktree)
        let failed = try await site.runs.start(fails, in: site.worktree)
        try #require(await eventually { site.runs.run(failed)?.reason != nil })

        await site.runs.stopAll(in: site.worktree)

        #expect(site.runs.started(in: site.worktree).isEmpty)
        #expect(site.runs.started(in: other).map(\.id) == [kept])
    }

    @Test func anEntryHasOneServerInAWorktreeAndAFailedOneIsReplaced() async throws {
        let site = try Site(), port = try freePort(), web = server("[ -f go ] || exit 1; sleep 30", port: port)
        defer { site.close() }
        async let one = site.runs.start(web, in: site.worktree)
        async let two = site.runs.start(web, in: site.worktree)
        let (first, second) = try await (one, two)
        try #require(await eventually { site.hasFailed() })
        try Data().write(to: site.root.appendingPathComponent("site/go"))

        let again = try await site.runs.start(web, in: site.worktree)
        let running = try await site.runs.start(web, in: site.worktree)

        #expect(first == second)
        #expect(again != first && running == again)
        #expect(site.runs.started(in: site.worktree).map(\.id) == [again])
    }

    @Test func aFailureIsForgottenOnceItsEntryChangesOrRunsByOtherMeans() async throws {
        let site = try Site(), other = try Site(), port = try freePort(), web = server("exit 1", port: port), changed = server("exit 2", port: port)
        defer {
            site.close()
            other.close()
        }
        func lookup(_ named: [LaunchServer], listeners: [Listener] = []) -> [SiteServer] {
            let started = site.runs.started(in: site.worktree)
            let servers = SiteServers.resolve(named: named, started: started, listeners: listeners, worktree: site.worktree, others: [])
            return site.runs.settled(servers, of: started)
        }
        let first = try await site.runs.start(web, in: site.worktree)
        try #require(await eventually { site.hasFailed() })

        #expect(lookup([web]).map(\.run) == [first])
        #expect(lookup([changed]).map(\.run) == [nil])
        #expect(site.runs.run(first) == nil)

        let second = try await site.runs.start(web, in: site.worktree)
        try #require(await eventually { site.hasFailed() })
        let byHand = Listener(pid: 5, started: 50, group: 5, folder: site.worktree.path, port: port)

        #expect(lookup([web], listeners: [byHand]).map(\.state) == [.running])
        #expect(site.runs.run(second) == nil)
    }

    @Test func aServerWhoseEntryIsGoneStaysWhileItRuns() async throws {
        let site = try Site(), web = server("sleep 30", port: try freePort())
        defer { site.close() }
        let id = try await site.runs.start(web, in: site.worktree), started = site.runs.started(in: site.worktree)

        let servers = site.runs.settled(site.resolved([]), of: started)

        #expect(servers.map(\.run) == [id])
        #expect(servers.first.flatMap(site.runs.siteRun)?.phase == .starting)
    }

    @Test func aProgramOrFolderThatIsntThereIsRefused() async throws {
        let site = try Site(), port = try freePort()
        defer { site.close() }
        let command = LaunchCommand(program: "heres-no-such-program", arguments: [], folder: "", environment: [:], fixedPort: false)
        let missing = LaunchServer(name: "web", origin: ServerOrigin(localPort: port), attaches: false, command: command)

        #expect(await site.failure(missing) == .programMissing("heres-no-such-program"))
        #expect(await site.failure(server(listens, port: port, folder: "apps")) == .startFailed("There is no folder apps."))
    }

    @Test func aFolderBehindASymlinkOutOfTheWorktreeIsRefused() async throws {
        let site = try Site(), port = try freePort()
        defer { site.close() }
        // site-2 also begins with the worktree's path
        try FileManager.default.createDirectory(at: site.root.appendingPathComponent("site-2/web"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: site.root.appendingPathComponent("site/out"), withDestinationURL: site.root.appendingPathComponent("site-2")
        )

        #expect(await site.failure(server(listens, port: port, folder: "out/web")) == .startFailed("The folder out/web is outside this project's folder."))
    }

    @Test(arguments: [(ownerRuns: false, sameStart: true, stopped: true), (true, true, false), (false, false, false)])
    func aLeftOverServerIsStoppedOnlyWhenItsHeresIsGoneAndItIsTheRecordedOne(ownerRuns: Bool, sameStart: Bool, stopped: Bool) async throws {
        let site = try Site(), web = server("echo $$ > first; sleep 30", port: try freePort())
        defer { site.close() }
        _ = try await site.runs.start(web, in: site.worktree)
        let first = try #require(await site.pid("first")), server = try #require(ProcessLookup.process(first))
        let owner = try #require(ProcessLookup.process(getpid()))
        let started = server.started + (sameStart ? 0 : 1), ownerStarted = owner.started + (ownerRuns ? 0 : 1)
        let record = #"[{"pid": \#(first), "started": \#(started), "owner": {"pid": \#(owner.pid), "started": \#(ownerStarted)}}]"#
        try Data(record.utf8).write(to: site.records)

        await site.another().stopLeftOver()

        #expect(isRunning(first) == !stopped)
        #expect(try site.recorded().count == (ownerRuns ? 1 : 0))
    }

    @Test func aMalformedRecordsFileIsReplaced() async throws {
        let site = try Site()
        defer { site.close() }
        try FileManager.default.createDirectory(at: site.records.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{".utf8).write(to: site.records)

        _ = try await site.runs.start(server("sleep 30", port: try freePort()), in: site.worktree)

        #expect(try site.recorded().count == 1)
    }
}

@Suite struct ServerApprovalsTests {
    private static let command = LaunchCommand(program: "npm", arguments: ["run", "dev"], folder: "", environment: ["DEBUG": "1"], fixedPort: false)

    private func withDefaults(_ test: (UserDefaults) -> Void) {
        let suite = "heres-approvals-\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        test(defaults)
    }

    @Test func aCommandIsApprovedOnceInItsRepository() {
        withDefaults { defaults in
            let approvals = ServerApprovals(defaults: defaults, commonDir: "/tmp/heres-tests/one/.git")
            let before = approvals.contains(Self.command)

            approvals.add(Self.command)

            #expect(!before)
            #expect(ServerApprovals(defaults: defaults, commonDir: "/tmp/heres-tests/one/.git/").contains(Self.command))
            #expect(!ServerApprovals(defaults: defaults, commonDir: "/tmp/heres-tests/two/.git").contains(Self.command))
        }
    }

    @Test(arguments: [
        LaunchCommand(program: "npm", arguments: ["run", "build"], folder: "", environment: ["DEBUG": "1"], fixedPort: false),
        LaunchCommand(program: "npm", arguments: ["run", "dev"], folder: "", environment: ["DEBUG": "2"], fixedPort: false),
        LaunchCommand(program: "npm", arguments: ["run", "dev"], folder: "apps", environment: ["DEBUG": "1"], fixedPort: false),
    ])
    func anotherCommandVariableOrFolderIsntApproved(changed: LaunchCommand) {
        withDefaults { defaults in
            let approvals = ServerApprovals(defaults: defaults, commonDir: "/tmp/heres-tests/one/.git")

            approvals.add(Self.command)

            #expect(!approvals.contains(changed))
        }
    }

    @Test func theLast50ApprovalsAreKept() {
        withDefaults { defaults in
            let approvals = ServerApprovals(defaults: defaults, commonDir: "/tmp/heres-tests/one/.git")
            let commands = (0...50).map { LaunchCommand(program: "npm", arguments: ["run", "\($0)"], folder: "", environment: [:], fixedPort: false) }

            for command in commands { approvals.add(command) }

            #expect(commands.map(approvals.contains) == [false] + Array(repeating: true, count: 50))
        }
    }

    @Test func aMalformedValueCountsAsNone() {
        withDefaults { defaults in
            let commonDir = "/tmp/heres-tests/one/.git", approvals = ServerApprovals(defaults: defaults, commonDir: commonDir)
            defaults.set(["entry": 1], forKey: "approvedServers.\(RepoKey(root: commonDir).path)")
            let malformed = approvals.contains(Self.command)

            approvals.add(Self.command)

            #expect(!malformed)
            #expect(approvals.contains(Self.command))
        }
    }
}
