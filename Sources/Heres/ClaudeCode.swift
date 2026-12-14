import Foundation
import GitCore

/// Finds the user's Claude Code and connects Heres' plugin through its `claude plugin` commands.
struct ClaudeCode: Sendable {
    /// The marketplace entry's command, which Connect accepts and no other.
    static let marketplaceCommand = #"PATH="$PATH:/Applications/Heres.app/Contents/Helpers:$HOME/Applications/Heres.app/Contents/Helpers" heres plugin path"#
    static let marketplaceSource = "trenchrun/heres"
    static let pluginID = "heres@heres"
    /// The install command a user runs in a terminal.
    static let terminalCommand = "claude plugin install heres --marketplace \(marketplaceSource)"

    private static let listTimeout: Duration = .seconds(30)
    private static let installTimeout: Duration = .seconds(180)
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

    /// The message for a Claude Code session to install the plugin itself, with `helpers` first on PATH.
    static func pasteMessage(helpers: URL) -> String {
        let quoted = "'" + helpers.path.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
        return """
            Please connect Claude Code to Heres, the Git client on this Mac, by installing its plugin. Run this command with your Bash tool:

            PATH=\(quoted):"$PATH" claude plugin install heres --marketplace \(marketplaceSource) --scope user --yes

            It adds the heres marketplace from GitHub and installs the plugin for all projects. Then tell me whether it worked, \
            and that new Claude Code sessions get Heres' skill, commands, hooks and tools.
            """
    }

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
}

/// Runs `claude` with arguments and returns its exit status and output.
protocol ClaudeRunner: Sendable {
    func run(_ arguments: [String], timeout: Duration) async throws(SetupError) -> ClaudeRun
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

    init(executable: URL, helpers: URL, home: URL, environment: [String: String]) {
        self.executable = executable
        self.home = home
        let path = environment["PATH"].map { "\(helpers.path):\($0)" } ?? "\(helpers.path):/usr/bin:/bin:/usr/sbin:/sbin"
        self.environment = environment.merging(["PATH": path]) { $1 }
    }

    func run(_ arguments: [String], timeout: Duration) async throws(SetupError) -> ClaudeRun {
        do throws(ProgramError) {
            return try await Program.run(executable, arguments, in: home, environment: environment, timeout: timeout)
        } catch {
            switch error {
            case .launch(let reason): throw SetupError(message: "Heres couldn't run Claude Code at \(executable.path): \(reason)")
            case .timeout: throw SetupError(message: "Claude Code took too long and was stopped.")
            }
        }
    }
}

/// Why `Program.run` gave no run.
enum ProgramError: Error {
    case launch(String), timeout
}

/// Runs a program with `Process`, never through a shell, with stdin empty.
enum Program {
    /// Runs it to its exit and returns its status and output as UTF-8; stops it past `timeout`.
    static func run(
        _ executable: URL, _ arguments: [String], in directory: URL?, environment: [String: String]?, timeout: Duration
    ) async throws(ProgramError) -> ClaudeRun {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let directory { process.currentDirectoryURL = directory }
        if let environment { process.environment = environment }
        process.standardInput = FileHandle.nullDevice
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
