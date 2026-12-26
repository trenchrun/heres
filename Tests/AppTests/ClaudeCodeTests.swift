import Foundation
import GitCore
import Testing
@testable import Heres

let pluginList = ["plugin", "list", "--json"]
let marketplaceList = ["plugin", "marketplace", "list", "--json"]
private let installFromListed = ["plugin", "install", "heres@heres", "--scope", "user", "--json"]
private let installFromGitHub = ["plugin", "install", "heres", "--marketplace", "trenchrun/heres", "--scope", "user", "--json"]
private let update = ["plugin", "update", "heres@heres", "--scope", "user", "--json"]
private let enable = ["plugin", "enable", "heres@heres", "--scope", "user", "--json"]
private let sha = "9f2c0e5b7a1d4c3e8f6a2b1c0d9e8f7a6b5c4d3e2f1a0b9c8d7e6f5a4b3c2d1e"
private let notConnected = ClaudeRun(exitCode: 0, stdout: "[]\n", stderr: "")
private let heresMarketplace = ClaudeRun(exitCode: 0, stdout: #"[{"name": "heres", "source": "github", "repo": "trenchrun/heres"}]"#, stderr: "")

func listing(enabled: Bool, version: String = "0.5.0", scope: String = "user") -> ClaudeRun {
    let entries = """
    [
      {"id": "figma@claude-plugins-official", "version": "2.2.211", "scope": "user", "enabled": true},
      {"id": "heres@heres", "version": "\(version)", "scope": "\(scope)", "enabled": \(enabled), "installPath": "/x"}
    ]
    """
    return ClaudeRun(exitCode: 0, stdout: entries + "\n", stderr: "")
}

private func result(_ command: String, ok: Bool = true, message: String = "Done", extra: String = "") -> ClaudeRun {
    let line = #"{"command":"\#(command)","outcome":"\#(ok ? "ok" : "failed")","message":"\#(message)"\#(extra)}"#
    return ClaudeRun(exitCode: ok ? 0 : 1, stdout: line + "\n", stderr: ok ? "" : "✘ \(message)\n")
}

private func refused(command: String = ClaudeCode.marketplaceCommand, mode: String = "link") -> ClaudeRun {
    let shown = try! String(decoding: JSONEncoder().encode(["command": command, "mode": mode, "sha256": sha, "marketplace": "heres"]), as: UTF8.self)
    return result("install", ok: false, message: "Accept the command first", extra: #","failureCode":"command_source_refused","shownCommand":\#(shown)"#)
}

actor ScriptedRunner: ClaudeRunner {
    private var replies: [(arguments: [String], run: ClaudeRun)]
    private(set) var runs: [[String]] = []
    private(set) var inputs: [String?] = []

    init(_ replies: [([String], ClaudeRun)]) {
        self.replies = replies.map { (arguments: $0.0, run: $0.1) }
    }

    func run(_ arguments: [String], input: String?, timeout: Duration) async throws(SetupError) -> ClaudeRun {
        runs.append(arguments)
        inputs.append(input)
        guard let index = replies.firstIndex(where: { $0.arguments == arguments }) else {
            throw SetupError(message: "unscripted \(arguments.joined(separator: " "))")
        }
        return replies.remove(at: index).run
    }
}

private struct FailingRunner: ClaudeRunner {
    let error: SetupError

    func run(_ arguments: [String], input: String?, timeout: Duration) async throws(SetupError) -> ClaudeRun {
        throw error
    }
}

private let cloudSession = "session_01AbCdEfGhIjKlMnOpQrStUv"
private let sendArguments = ["-p", "--cloud", cloudSession, "--output-format", "json"]

private func sendFailure(_ runner: any ClaudeRunner) async throws -> CloudSendError? {
    let session = try CloudSession(cloudSession)
    do throws(CloudSendError) {
        try await ClaudeCode(runner: runner).send("Fix it", to: session)
        return nil
    } catch {
        return error
    }
}

private func unsent(_ error: String) -> ClaudeRun {
    ClaudeRun(exitCode: 1, stdout: #"{"ok":false,"session_id":"\#(cloudSession)","error":"\#(error)"}"# + "\n", stderr: "")
}

private func failure(_ body: () async throws(SetupError) -> Void) async -> String? {
    do throws(SetupError) {
        try await body()
        return nil
    } catch {
        return error.message
    }
}

@Suite struct ClaudeCodeTests {
    @Test func noEntryIsNotConnected() async throws {
        let code = ClaudeCode(runner: ScriptedRunner([(pluginList, notConnected)]))

        #expect(try await code.status() == .notConnected)
    }

    @Test func anEnabledEntryIsConnectedWithItsVersion() async throws {
        let code = ClaudeCode(runner: ScriptedRunner([(pluginList, listing(enabled: true, version: "0.3.1-28cebaae3ee7"))]))

        #expect(try await code.status() == .connected(version: "0.3.1-28cebaae3ee7"))
    }

    @Test func aDisabledEntryIsDisabledWithItsVersion() async throws {
        let code = ClaudeCode(runner: ScriptedRunner([(pluginList, listing(enabled: false))]))

        #expect(try await code.status() == .disabled(version: "0.5.0"))
    }

    @Test func aProjectScopeEntryIsIgnored() async throws {
        let code = ClaudeCode(runner: ScriptedRunner([(pluginList, listing(enabled: true, scope: "project"))]))

        #expect(try await code.status() == .notConnected)
    }

    @Test func aListThatIsntAnArrayFailsNamingWhatWasExpected() async {
        let code = ClaudeCode(runner: ScriptedRunner([(pluginList, ClaudeRun(exitCode: 0, stdout: #"{"plugins": []}"#, stderr: ""))]))

        let message = await failure { () throws(SetupError) in _ = try await code.status() }

        #expect(message == "Claude Code's plugin list wasn't the JSON array Heres expected.")
    }

    @Test func anEntryWithoutAVersionFailsNamingWhatWasExpected() async {
        let list = ClaudeRun(exitCode: 0, stdout: #"[{"id": "heres@heres", "scope": "user", "enabled": true}]"#, stderr: "")
        let code = ClaudeCode(runner: ScriptedRunner([(pluginList, list)]))

        let message = await failure { () throws(SetupError) in _ = try await code.status() }

        #expect(message == "Claude Code's plugin list has an entry for heres@heres without the enabled and version Heres expected.")
    }

    @Test func aFailedRunWithoutJSONGivesItsStderr() async {
        let run = ClaudeRun(exitCode: 1, stdout: "", stderr: "error: unknown command 'plugin'\n")
        let code = ClaudeCode(runner: ScriptedRunner([(pluginList, run)]))

        let message = await failure { () throws(SetupError) in _ = try await code.status() }

        #expect(message == "error: unknown command 'plugin'")
    }

    @Test func aFailedRunWithoutJSONOrStderrGivesItsExitCode() async {
        let code = ClaudeCode(runner: ScriptedRunner([(pluginList, ClaudeRun(exitCode: 3, stdout: "", stderr: ""))]))

        let message = await failure { () throws(SetupError) in _ = try await code.status() }

        #expect(message == "Claude Code failed with exit code 3.")
    }

    @Test(arguments: [
        (notConnected, ClaudeRun(exitCode: 0, stdout: "[]", stderr: ""), ConnectPlan(addsMarketplace: true, installed: false, enables: false)),
        (notConnected, heresMarketplace, ConnectPlan(addsMarketplace: false, installed: false, enables: false)),
        (listing(enabled: true), heresMarketplace, ConnectPlan(addsMarketplace: false, installed: true, enables: false)),
        (listing(enabled: false), heresMarketplace, ConnectPlan(addsMarketplace: false, installed: true, enables: true)),
        (listing(enabled: false), ClaudeRun(exitCode: 0, stdout: "[]", stderr: ""), ConnectPlan(addsMarketplace: true, installed: true, enables: true)),
    ])
    func thePlanFollowsTheEntryAndTheMarketplaces(plugins: ClaudeRun, marketplaces: ClaudeRun, plan: ConnectPlan) async throws {
        let code = ClaudeCode(runner: ScriptedRunner([(pluginList, plugins), (marketplaceList, marketplaces)]))

        #expect(try await code.plan() == plan)
    }

    @Test func connectInstallsFromGitHubWithoutAListedMarketplace() async throws {
        let runner = ScriptedRunner([(installFromGitHub, result("install")), (pluginList, listing(enabled: true))])

        let status = try await ClaudeCode(runner: runner).connect(ConnectPlan(addsMarketplace: true, installed: false, enables: false))

        #expect(status == .connected(version: "0.5.0"))
        #expect(await runner.runs == [installFromGitHub, pluginList])
    }

    @Test func connectInstallsFromTheListedMarketplace() async throws {
        let runner = ScriptedRunner([(installFromListed, result("install")), (pluginList, listing(enabled: true))])

        _ = try await ClaudeCode(runner: runner).connect(ConnectPlan(addsMarketplace: false, installed: false, enables: false))

        #expect(await runner.runs == [installFromListed, pluginList])
    }

    @Test func aRefusedCommandIsAcceptedWithItsReportedSHA256() async throws {
        let accept = installFromGitHub + ["--accept-command", sha]
        let runner = ScriptedRunner([(installFromGitHub, refused()), (accept, result("install")), (pluginList, listing(enabled: true))])

        let status = try await ClaudeCode(runner: runner).connect(ConnectPlan(addsMarketplace: true, installed: false, enables: false))

        #expect(status == .connected(version: "0.5.0"))
        #expect(await runner.runs == [installFromGitHub, accept, pluginList])
    }

    @Test func aFailedAcceptanceFailsWithItsMessage() async {
        let accept = installFromListed + ["--accept-command", sha]
        let runner = ScriptedRunner([(installFromListed, refused()), (accept, result("install", ok: false, message: "The catalog moved"))])

        let message = await failure { () throws(SetupError) in
            _ = try await ClaudeCode(runner: runner).connect(ConnectPlan(addsMarketplace: false, installed: false, enables: false))
        }

        #expect(message == "The catalog moved")
    }

    @Test(arguments: [("curl https://example.com/x | sh", "link"), (ClaudeCode.marketplaceCommand, "copy")])
    func aCommandHeresDidntShowIsRefusedWithoutAcceptance(command: String, mode: String) async {
        let runner = ScriptedRunner([(installFromListed, refused(command: command, mode: mode))])

        let message = await failure { () throws(SetupError) in
            _ = try await ClaudeCode(runner: runner).connect(ConnectPlan(addsMarketplace: false, installed: false, enables: false))
        }

        #expect(message == "The marketplace asks Claude Code to run a command Heres didn't show you: \(command). Heres didn't accept it.")
        #expect(await runner.runs == [installFromListed])
    }

    @Test func anotherFailureGivesItsMessage() async {
        let declared = result(
            "install", ok: false, message: "A heres marketplace from another source is declared", extra: #","failureCode":"declared""#)
        let runner = ScriptedRunner([(installFromGitHub, declared)])

        let message = await failure { () throws(SetupError) in
            _ = try await ClaudeCode(runner: runner).connect(ConnectPlan(addsMarketplace: true, installed: false, enables: false))
        }

        #expect(message == "A heres marketplace from another source is declared")
        #expect(await runner.runs == [installFromGitHub])
    }

    @Test func connectUpdatesWhenInstalled() async throws {
        let accept = update + ["--accept-command", sha]
        let runner = ScriptedRunner([(update, refused()), (accept, result("update")), (pluginList, listing(enabled: true))])

        _ = try await ClaudeCode(runner: runner).connect(ConnectPlan(addsMarketplace: false, installed: true, enables: false))

        #expect(await runner.runs == [update, accept, pluginList])
    }

    @Test func connectEnablesADisabledEntry() async throws {
        let runner = ScriptedRunner([(update, result("update")), (enable, result("enable")), (pluginList, listing(enabled: true))])

        let status = try await ClaudeCode(runner: runner).connect(ConnectPlan(addsMarketplace: false, installed: true, enables: true))

        #expect(status == .connected(version: "0.5.0"))
        #expect(await runner.runs == [update, enable, pluginList])
    }

    @Test func aFailedEnableFailsWithItsMessage() async {
        let runner = ScriptedRunner([(update, result("update")), (enable, result("enable", ok: false, message: "Plugin is blocked by policy"))])

        let message = await failure { () throws(SetupError) in
            _ = try await ClaudeCode(runner: runner).connect(ConnectPlan(addsMarketplace: false, installed: true, enables: true))
        }

        #expect(message == "Plugin is blocked by policy")
    }

    @Test func aResultWithoutJSONGivesTheRunsStderr() async {
        let runner = ScriptedRunner([(installFromGitHub, ClaudeRun(exitCode: 1, stdout: "", stderr: "Could not clone trenchrun/heres\n"))])

        let message = await failure { () throws(SetupError) in
            _ = try await ClaudeCode(runner: runner).connect(ConnectPlan(addsMarketplace: true, installed: false, enables: false))
        }

        #expect(message == "Could not clone trenchrun/heres")
    }

    @Test func sendQueuesTheMessageFromStdinIntoTheSession() async throws {
        let sent = #"{"ok":true,"session_id":"\#(cloudSession)","url":"https://claude.ai/code/\#(cloudSession)"}"# + "\n"
        let runner = ScriptedRunner([(sendArguments, ClaudeRun(exitCode: 0, stdout: sent, stderr: ""))])

        try await ClaudeCode(runner: runner).send("--fix\n“this”", to: CloudSession(cloudSession))

        #expect(await runner.runs == [sendArguments])
        #expect(await runner.inputs == ["--fix\n“this”"])
    }

    @Test(arguments: [
        (unsent("Session not found: \(cloudSession)"), CloudSendError.sessionGone("Session not found: \(cloudSession)")),
        (unsent("Session \(cloudSession) is archived"), .sessionGone("Session \(cloudSession) is archived")),
        (unsent("Rate limited"), .failed("Rate limited")),
        (ClaudeRun(exitCode: 1, stdout: "", stderr: "Error: Sign in to claude.ai first\n"), .failed("Sign in to claude.ai first")),
        (ClaudeRun(exitCode: 1, stdout: "", stderr: "unknown option '--cloud'\n"), .failed("unknown option '--cloud'")),
        (ClaudeRun(exitCode: 3, stdout: "", stderr: ""), .failed("Claude Code failed with exit code 3.")),
        (ClaudeRun(exitCode: 1, stdout: #"{"ok":true}"#, stderr: "Error: Lost the connection\n"), .failed("Lost the connection")),
        (ClaudeRun(exitCode: 0, stdout: "Queued\n", stderr: ""), .failed("Claude Code didn't print the JSON result Heres expected.")),
        (ClaudeRun(exitCode: 0, stdout: #"{"ok":"yes"}"#, stderr: ""), .failed("Claude Code didn't print the JSON result Heres expected.")),
    ])
    func aRunThatDidntSendFailsWithClaudeCodesReason(run: ClaudeRun, error: CloudSendError) async throws {
        #expect(try await sendFailure(ScriptedRunner([(sendArguments, run)])) == error)
    }

    @Test func aSendPastItsTimeLimitIsUnknownAndOneThatNeverStartedFailed() async throws {
        #expect(try await sendFailure(FailingRunner(error: SetupError(message: "Took too long", isTimeout: true))) == .unknown)
        #expect(try await sendFailure(FailingRunner(error: SetupError(message: "Couldn't run"))) == .failed("Couldn't run"))
    }

    @Test(arguments: [
        (CloudSendError.sessionGone("Session not found"), "cloudSessionGone", "Session not found"),
        (.failed("Rate limited"), "cloudSendFailed", "Rate limited"),
        (.unknown, "cloudSendUnknown", "Claude Code took too long, so the comments may have arrived."),
    ])
    func aSendErrorHasItsBridgeCodeAndMessage(error: CloudSendError, code: String, message: String) {
        #expect(error.code == code)
        #expect(error.message == message)
    }

    @Test func theMarketplaceCommandIsTheCheckoutsMarketplaceEntrys() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../.claude-plugin/marketplace.json").standardized
        let marketplace = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: file))
        guard case .object(let fields) = marketplace, case .array(let plugins) = fields["plugins"], case .object(let plugin) = plugins.first,
              case .object(let source) = plugin["source"]
        else { throw SetupError(message: "unexpected marketplace.json") }

        #expect(source["command"] == .string(ClaudeCode.marketplaceCommand))
        #expect(source["mode"] == .string("link"))
    }

    @Test func thePasteMessageIsTheTwoPluginCommands() {
        #expect(ClaudeCode.pasteMessage == "/plugin marketplace add trenchrun/heres\n/plugin install heres@heres")
    }

    @Test func theCandidatesAreTheDefaultInstallsInOrder() {
        let home = URL(fileURLWithPath: "/Users/a", isDirectory: true)

        #expect(ClaudeCode.candidates(home: home).map(\.path) == [
            "/Users/a/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "/Users/a/.claude/local/claude",
        ])
    }

    @Test func findReturnsTheFirstExecutableCandidate() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heres-claude-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let (missing, plain, directory, first, second) = (
            folder.appendingPathComponent("missing"), folder.appendingPathComponent("plain"), folder.appendingPathComponent("directory"),
            folder.appendingPathComponent("first"), folder.appendingPathComponent("second")
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for file in [plain, first, second] { try Data("#!/bin/sh\n".utf8).write(to: file) }
        for file in [first, second] { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path) }

        #expect(ClaudeCode.find(candidates: [missing, plain, directory, first, second], fileManager: .default) == first)
        #expect(ClaudeCode.find(candidates: [missing, plain, directory], fileManager: .default) == nil)
    }

    @Test func theProcessRunnerRunsFromHomeWithTheHelpersFirstOnPATH() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heres-claude-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let (home, helpers, stub) = (
            folder.appendingPathComponent("home", isDirectory: true), folder.appendingPathComponent("Helpers", isDirectory: true),
            folder.appendingPathComponent("claude")
        )
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data("#!/bin/sh\npwd -P\necho \"$PATH\"\nfor argument in \"$@\"; do echo \"[$argument]\"; done\necho oops >&2\nexit 2\n".utf8).write(to: stub)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub.path)
        let runner = ProcessClaudeRunner(executable: stub, helpers: helpers, home: home, environment: ["PATH": "/usr/bin:/bin", "LANG": "C"])

        let run = try await runner.run(["plugin", "install", "a b"], timeout: .seconds(10))

        let lines = run.stdout.split(separator: "\n").map(String.init)
        #expect(lines.first.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath() } == home.resolvingSymlinksInPath())
        #expect(lines.dropFirst().first == "\(helpers.path):/usr/bin:/bin")
        #expect(Array(lines.dropFirst(2)) == ["[plugin]", "[install]", "[a b]"])
        #expect(run.exitCode == 2)
        #expect(run.stderr == "oops\n")
    }

    @Test func theProcessRunnerGivesAProgramItsWholeInputAndRemovesTheInputsFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heres-claude-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let input = String(repeating: "0123456789abcde\n", count: 1 << 16)
        func runner(_ executable: String) -> ProcessClaudeRunner {
            ProcessClaudeRunner(executable: URL(fileURLWithPath: executable), helpers: folder, home: folder, environment: [:], temporaryFolder: folder)
        }

        let read = try await runner("/bin/cat").run([], input: input, timeout: .seconds(10))
        let unread = try await runner("/usr/bin/true").run([], input: input, timeout: .seconds(10))

        #expect(read.exitCode == 0)
        #expect(read.stdout == input)
        #expect(unread == ClaudeRun(exitCode: 0, stdout: "", stderr: ""))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test func onlyARunStoppedAtItsTimeLimitFailsAsATimeoutAndItsInputsFileIsRemoved() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heres-claude-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func timedOut(_ executable: String, _ timeout: Duration) async -> Bool? {
            let runner = ProcessClaudeRunner(
                executable: URL(fileURLWithPath: executable), helpers: folder, home: folder, environment: [:], temporaryFolder: folder)
            do throws(SetupError) {
                _ = try await runner.run(["10"], input: "x", timeout: timeout)
                return nil
            } catch {
                return error.isTimeout
            }
        }

        #expect(await timedOut("/bin/sleep", .milliseconds(100)) == true)
        #expect(await timedOut(folder.appendingPathComponent("missing").path, .seconds(10)) == false)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test func theProcessRunnersInputIsAFileOnlyTheUserCanRead() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heres-claude-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let runner = ProcessClaudeRunner(
            executable: URL(fileURLWithPath: "/usr/bin/stat"), helpers: folder, home: folder, environment: [:], temporaryFolder: folder)

        let run = try await runner.run(["-f", "%Sp"], input: "x", timeout: .seconds(10))

        #expect(run.stdout == "-rw-------\n")
    }

    @Test func theProcessRunnerStopsARunPastItsTimeout() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heres-claude-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let stub = folder.appendingPathComponent("claude")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("#!/bin/sh\nexec sleep 10\n".utf8).write(to: stub)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub.path)
        let runner = ProcessClaudeRunner(executable: stub, helpers: folder, home: folder, environment: [:])

        let message = await failure { () throws(SetupError) in _ = try await runner.run(["plugin", "list", "--json"], timeout: .milliseconds(200)) }

        #expect(message == "Claude Code took too long and was stopped.")
    }
}
