import Foundation
import GitCore

/// Finds the user's Claude Code, connects Heres' plugin through its `claude plugin` commands, and sends messages to its cloud sessions.
struct ClaudeCode: Sendable {
    /// The marketplace entry's command, which Connect accepts and no other.
    static let marketplaceCommand = #"PATH="$PATH:/Applications/Heres.app/Contents/Helpers:$HOME/Applications/Heres.app/Contents/Helpers" heres plugin path"#
    static let marketplaceSource = "trenchrun/heres"
    static let pluginID = "heres@heres"
    /// The install command a user runs in a terminal.
    static let terminalCommand = "claude plugin install heres --marketplace \(marketplaceSource)"

    private static let listTimeout: Duration = .seconds(30)
    private static let installTimeout: Duration = .seconds(180)
    private static let sendTimeout: Duration = .seconds(60)
    private static let scope = ["--scope", "user", "--json"]

    private let runner: any ClaudeRunner

    init(runner: any ClaudeRunner) {
        self.runner = runner
    }

    /// `~/.local/bin/claude`, `/opt/homebrew/bin/claude`, `/usr/local/bin/claude`, `~/.claude/local/claude`, under `home`.
    static func candidates(home: URL) -> [URL] {
        [
            home.appendingPathComponent(".local/bin/claude"), URL(fileURLWithPath: "/opt/homebrew/bin/claude"), URL(fileURLWithPath: "/usr/local/bin/claude"),
            home.appendingPathComponent(".claude/local/claude"),
        ]
    }

    /// The first candidate that is an executable file, following symlinks.
    static func find(candidates: [URL], fileManager: FileManager) -> URL? {
        candidates.first { candidate in
            var isDirectory: ObjCBool = false
            return fileManager.fileExists(atPath: candidate.path, isDirectory: &isDirectory) && !isDirectory.boolValue
                && fileManager.isExecutableFile(atPath: candidate.path)
        }
    }

    /// Says that none of the candidates is there.
    static func notFoundMessage(candidates: [URL]) -> String {
        "Claude Code wasn't found at \(candidates.map(\.path).joined(separator: ", "))."
    }

    /// The commands a user enters in a Claude Code session, one at a time, to add the marketplace and install the plugin.
    static let pasteMessage = "/plugin marketplace add \(marketplaceSource)\n/plugin install \(pluginID)"

    func status() async throws(SetupError) -> ClaudeStatus {
        guard let entry = try await entry() else { return .notConnected }
        return entry.enabled ? .connected(version: entry.version) : .disabled(version: entry.version)
    }

    func plan() async throws(SetupError) -> ConnectPlan {
        let entry = try await entry()
        let marketplaces = try await list(["plugin", "marketplace", "list", "--json"], what: "marketplace list")
        let listed = marketplaces.contains { marketplace in
            guard case .object(let fields) = marketplace else { return false }
            return fields["name"] == .string("heres")
        }
        return ConnectPlan(addsMarketplace: !listed, installed: entry != nil, enables: entry?.enabled == false)
    }

    /// Installs or updates the plugin, accepting the marketplace's command only when it is `marketplaceCommand` in link mode, then enables it.
    func connect(_ plan: ConnectPlan) async throws(SetupError) -> ClaudeStatus {
        let arguments = if plan.installed {
            ["plugin", "update", Self.pluginID] + Self.scope
        } else if plan.addsMarketplace {
            ["plugin", "install", "heres", "--marketplace", Self.marketplaceSource] + Self.scope
        } else {
            ["plugin", "install", Self.pluginID] + Self.scope
        }
        let outcome = try await result(arguments, timeout: Self.installTimeout)
        if !outcome.ok {
            guard outcome.failureCode == "command_source_refused", let shown = outcome.shownCommand else { throw SetupError(message: outcome.message) }
            guard shown.command == Self.marketplaceCommand, shown.mode == "link" else {
                throw SetupError(message: "The marketplace asks Claude Code to run a command Heres didn't show you: \(shown.command). Heres didn't accept it.")
            }
            try await succeed(arguments + ["--accept-command", shown.sha256], timeout: Self.installTimeout)
        }
        if plan.enables { try await succeed(["plugin", "enable", Self.pluginID] + Self.scope, timeout: Self.listTimeout) }
        return try await status()
    }

    /// Queues a message into a cloud session with the user's account, without waiting for Claude's answer.
    func send(_ message: String, to session: CloudSession) async throws(CloudSendError) {
        let run: ClaudeRun
        do throws(SetupError) {
            run = try await runner.run(["-p", "--cloud", session.value, "--output-format", "json"], input: message, timeout: Self.sendTimeout)
        } catch {
            throw error.isTimeout ? .unknown : .failed(error.message)
        }
        if case .object(let fields) = Self.json(run.stdout) {
            if fields["ok"] == .bool(true), run.exitCode == 0 { return }
            if fields["ok"] == .bool(false), case .string(let reason) = fields["error"], !reason.allSatisfy(\.isWhitespace) {
                throw reason.hasPrefix("Session not found") || reason.contains("is archived") ? .sessionGone(reason) : .failed(reason)
            }
        }
        guard run.exitCode != 0 else { throw .failed("Claude Code didn't print the JSON result Heres expected.") }
        let message = Self.failure(run).message, prefix = "Error: "
        throw .failed(message.hasPrefix(prefix) ? String(message.dropFirst(prefix.count)) : message)
    }

    private func entry() async throws(SetupError) -> (enabled: Bool, version: String)? {
        for case .object(let fields) in try await list(["plugin", "list", "--json"], what: "plugin list")
        where fields["id"] == .string(Self.pluginID) && fields["scope"] == .string("user") {
            guard case .bool(let enabled) = fields["enabled"], case .string(let version) = fields["version"] else {
                throw SetupError(message: "Claude Code's plugin list has an entry for \(Self.pluginID) without the enabled and version Heres expected.")
            }
            return (enabled, version)
        }
        return nil
    }

    private func list(_ arguments: [String], what: String) async throws(SetupError) -> [JSONValue] {
        let run = try await runner.run(arguments, timeout: Self.listTimeout)
        switch Self.json(run.stdout) {
        case .array(let items) where run.exitCode == 0: return items
        case .object(let fields): if case .string(let message) = fields["message"] { throw SetupError(message: message) }
        case nil: if run.exitCode != 0 { throw Self.failure(run) }
        default: break
        }
        throw SetupError(message: "Claude Code's \(what) wasn't the JSON array Heres expected.")
    }

    private func result(_ arguments: [String], timeout: Duration) async throws(SetupError) -> Outcome {
        let run = try await runner.run(arguments, timeout: timeout), name = arguments.dropFirst().first ?? ""
        guard case .object(let fields) = Self.json(run.stdout), case .string(let outcome) = fields["outcome"] else {
            if run.exitCode != 0 { throw Self.failure(run) }
            throw SetupError(message: "Claude Code's plugin \(name) didn't print the JSON result Heres expected.")
        }
        let message: String = if case .string(let text) = fields["message"] { text } else { "Claude Code's plugin \(name) failed." }
        var shown: ShownCommand?
        if case .object(let command) = fields["shownCommand"], case .string(let text) = command["command"], case .string(let mode) = command["mode"],
           case .string(let sha256) = command["sha256"] {
            shown = ShownCommand(command: text, mode: mode, sha256: sha256)
        }
        let failureCode: String? = if case .string(let code) = fields["failureCode"] { code } else { nil }
        return Outcome(ok: outcome == "ok", message: message, failureCode: failureCode, shownCommand: shown)
    }

    private func succeed(_ arguments: [String], timeout: Duration) async throws(SetupError) {
        let outcome = try await result(arguments, timeout: timeout)
        guard outcome.ok else { throw SetupError(message: outcome.message) }
    }

    // the lists print an indented array; the other runs print one result line after any progress lines
    private static func json(_ stdout: String) -> JSONValue? {
        func decode(_ text: some StringProtocol) -> JSONValue? { try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)) }
        if let whole = decode(stdout) { return whole }
        return stdout.split(whereSeparator: \.isNewline).last { !$0.allSatisfy(\.isWhitespace) }.flatMap(decode)
    }

    private static func failure(_ run: ClaudeRun) -> SetupError {
        let stderr = run.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        return SetupError(message: stderr.isEmpty ? "Claude Code failed with exit code \(run.exitCode)." : stderr)
    }

    private struct Outcome {
        let ok: Bool
        let message: String
        let failureCode: String?
        let shownCommand: ShownCommand?
    }

    private struct ShownCommand {
        let command: String
        let mode: String
        let sha256: String
    }
}

/// Whether Heres' plugin is installed for all projects, and enabled.
enum ClaudeStatus: Sendable, Equatable {
    case notConnected, disabled(version: String), connected(version: String)
}

/// What Connect will change: shown in its sheet, then run.
struct ConnectPlan: Sendable, Equatable {
    var addsMarketplace: Bool
    var installed: Bool
    var enables: Bool
}

/// A setup action's failure, with the message to show.
struct SetupError: Error, Sendable, Equatable {
    let message: String
    /// Whether the program was stopped at its time limit, so what it did is unknown.
    var isTimeout = false
}

/// Why a message wasn't sent to a cloud session, or may not have been, with Claude Code's reason.
enum CloudSendError: Error, Equatable {
    case sessionGone(String), unknown, failed(String)

    /// The bridge's failure code.
    var code: String {
        switch self {
        case .sessionGone: "cloudSessionGone"
        case .unknown: "cloudSendUnknown"
        case .failed: "cloudSendFailed"
        }
    }

    var message: String {
        switch self {
        case .sessionGone(let reason), .failed(let reason): reason
        case .unknown: "Claude Code took too long, so the comments may have arrived."
        }
    }
}

/// Where Heres looks for the user's `claude`, and what runs the one it finds.
struct ClaudeCommand {
    let candidates: [URL]
    let runner: (URL) -> any ClaudeRunner

    /// Claude Code at the first candidate that is an executable file, without running it.
    func find() -> ClaudeCode? {
        ClaudeCode.find(candidates: candidates, fileManager: .default).map { ClaudeCode(runner: runner($0)) }
    }
}

/// Runs `claude` with arguments, and with `input` on its stdin, and returns its exit status and output.
protocol ClaudeRunner: Sendable {
    func run(_ arguments: [String], input: String?, timeout: Duration) async throws(SetupError) -> ClaudeRun
}

extension ClaudeRunner {
    /// Runs it with stdin empty.
    func run(_ arguments: [String], timeout: Duration) async throws(SetupError) -> ClaudeRun {
        try await run(arguments, input: nil, timeout: timeout)
    }
}

/// One finished run of a program.
struct ClaudeRun: Sendable, Equatable {
    let exitCode: Int32
    let stdout: String
    let stderr: String
}

/// Runs `claude` with `Process`, no shell, from `home`, with `helpers` first on the environment's PATH.
struct ProcessClaudeRunner: ClaudeRunner {
    private let executable: URL
    private let home: URL
    private let environment: [String: String]
    private let temporaryFolder: URL

    /// `temporaryFolder` holds a run's input while it runs.
    init(executable: URL, helpers: URL, home: URL, environment: [String: String], temporaryFolder: URL = FileManager.default.temporaryDirectory) {
        self.executable = executable
        self.home = home
        self.temporaryFolder = temporaryFolder
        let path = environment["PATH"].map { "\(helpers.path):\($0)" } ?? "\(helpers.path):/usr/bin:/bin:/usr/sbin:/sbin"
        self.environment = environment.merging(["PATH": path]) { $1 }
    }

    func run(_ arguments: [String], input: String?, timeout: Duration) async throws(SetupError) -> ClaudeRun {
        do throws(ProgramError) {
            return try await Program.run(
                executable, arguments, in: home, environment: environment, input: input, temporaryFolder: temporaryFolder, timeout: timeout
            )
        } catch {
            switch error {
            case .launch(let reason): throw SetupError(message: "Heres couldn't run Claude Code at \(executable.path): \(reason)")
            case .timeout: throw SetupError(message: "Claude Code took too long and was stopped.", isTimeout: true)
            }
        }
    }
}

/// Why `Program.run` gave no run.
enum ProgramError: Error {
    case launch(String), timeout
}

/// Runs a program with `Process`, never through a shell.
enum Program {
    /// Runs it to its exit with `input`, or nothing, on stdin, and returns its status and output as UTF-8; stops it past `timeout`.
    static func run(
        _ executable: URL, _ arguments: [String], in directory: URL?, environment: [String: String]?, input: String? = nil,
        temporaryFolder: URL = FileManager.default.temporaryDirectory, timeout: Duration
    ) async throws(ProgramError) -> ClaudeRun {
        guard let input else {
            return try await run(executable, arguments, in: directory, environment: environment, stdin: .nullDevice, timeout: timeout)
        }
        // a file, not a pipe: a long input can't block on it, and a program that exits without reading raises no SIGPIPE
        let file = temporaryFolder.appendingPathComponent("heres-input-\(UUID().uuidString)", isDirectory: false)
        defer { unlink(file.path) }
        let stdin: FileHandle
        do {
            stdin = try writing(input, to: file)
        } catch {
            throw .launch(error.localizedDescription)
        }
        return try await run(executable, arguments, in: directory, environment: environment, stdin: stdin, timeout: timeout)
    }

    // a new file only the user can read, open at its start
    private static func writing(_ input: String, to file: URL) throws -> FileHandle {
        let descriptor = open(file.path, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try handle.write(contentsOf: Data(input.utf8))
        try handle.seek(toOffset: 0)
        return handle
    }

    private static func run(
        _ executable: URL, _ arguments: [String], in directory: URL?, environment: [String: String]?, stdin: FileHandle, timeout: Duration
    ) async throws(ProgramError) -> ClaudeRun {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let directory { process.currentDirectoryURL = directory }
        if let environment { process.environment = environment }
        process.standardInput = stdin
        let outputPipe = Pipe(), errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        let (exits, exited) = AsyncStream.makeStream(of: Int32.self)
        process.terminationHandler = { exited.yield($0.terminationStatus); exited.finish() }
        do {
            try process.run()
        } catch {
            throw .launch(error.localizedDescription)
        }
        // read while the program runs, so that it never blocks on a full pipe
        let output = reading(outputPipe.fileHandleForReading), errors = reading(errorPipe.fileHandleForReading)
        let status = await withTaskGroup(of: Int32?.self) { group in
            group.addTask {
                for await status in exits { return status }
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard let status else {
            if process.isRunning { process.terminate() }
            throw .timeout
        }
        let stdout = String(decoding: await output.value, as: UTF8.self), stderr = String(decoding: await errors.value, as: UTF8.self)
        return ClaudeRun(exitCode: status, stdout: stdout, stderr: stderr)
    }

    private static func reading(_ handle: FileHandle) -> Task<Data, Never> {
        Task {
            await withCheckedContinuation { continuation in
                DispatchQueue.global().async { continuation.resume(returning: (try? handle.readToEnd()) ?? Data()) }
            }
        }
    }
}
