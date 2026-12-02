import AppKit
import GitCore

/// What the command line asks for.
enum CLICommand: Equatable {
    case open(OpenArguments, background: Bool)
    case link(OpenArguments)
    case diff(DiffArguments, background: Bool)
    case selection
    case waitForSend(timeout: Int)
    case hook
    case help
}

/// The target arguments `heres` and `heres link` share, as typed.
struct OpenArguments: Equatable {
    let path: String
    let commit: String?
    let file: String?
    let lines: LineRange?
}

/// The arguments of `heres diff`, as typed.
struct DiffArguments: Equatable {
    let file: String?
    let lines: LineRange?
}

/// A mistake in the arguments, reported with the usage and exit code 2.
struct UsageError: Error, Equatable {
    let message: String
}

/// A failure running a command, reported on stderr with exit code 1.
struct CLIError: Error, Equatable {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    /// The message the app shows for a GitCore error.
    init(_ error: GitError) {
        guard case .failure(_, let message) = BridgeReply(error) else { preconditionFailure("BridgeReply(GitError) is always a failure") }
        self.message = message
    }
}

/// The `heres` command: opens a target in the app or prints its link, or prints the app's selection.
enum CLI {
    /// The most UTF-16 code units the selection JSON takes, under Claude Code's default Bash output limit of 30,000.
    static let outputLimit = 25_000

    static let usage = """
        Usage: heres [--commit <rev>] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background] [path]
               heres diff [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background]
               heres link [--commit <rev>] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [path]
               heres selection [--wait [--timeout <seconds>]]
               heres hook
        """
    static let help = """
        \(usage)

        Opens the Git repository containing path, the current folder by default, in Heres.

          --commit <rev>      Selects a commit: any revision git accepts, such as HEAD~2, a tag or a short hash.
          --file <path>       Selects a file the commit changes, relative to the current folder. Requires --commit.
          --lines <n>[-<m>]   Selects one line or a range of lines in the file's diff. Requires --file.
          --side old|new      Numbers the lines in the commit (new, the default) or in its first parent (old). Requires --lines.
          --background        Updates Heres without bringing it to the front.
          -h, --help          Shows this help.

        heres diff opens the current folder's repository on its uncommitted changes, compared with HEAD.
        --file, --lines and --background work as above, without --commit. The lines are numbered in the working tree,
        or with --side old in HEAD. A folder named diff opens as ./diff.

        heres link prints the heres:// URL that opens the same target, for a link to click, without opening Heres.
        A folder named link opens as ./link.

        heres selection prints the commit, file and diff lines selected in each open window as JSON,
        the most recently focused window first. A folder named selection opens as ./selection.

        heres selection --wait waits for the next selection sent from Heres with Edit ▸ Send Selection to Agent (⌘↩)
        and prints it. It gives up after --timeout seconds, 600 by default, with exit status 3.

        heres hook is a Claude Code UserPromptSubmit hook that reads the hook's input on stdin. It adds a selection
        sent from Heres for the session's repository to the prompt. The README shows how to set it up.
        A folder named hook opens as ./hook.

        """

    /// Runs the command line after the executable name and returns the exit code.
    static func run(_ arguments: [String]) async -> Int32 {
        let command: CLICommand
        do throws(UsageError) {
            command = try parse(arguments)
        } catch {
            printError("heres: \(error.message)\n\(usage)")
            // exit 2 from a UserPromptSubmit hook blocks the user's prompt
            return arguments.first == "hook" ? 1 : 2
        }
        switch command {
        case .help:
            print(help, terminator: "")
            return 0
        case .open(let arguments, let background):
            return await open(arguments, uncommitted: false, background: background)
        case .diff(let arguments, let background):
            return await open(OpenArguments(path: ".", commit: nil, file: arguments.file, lines: arguments.lines), uncommitted: true, background: background)
        case .link(let arguments):
            do throws(CLIError) {
                let target = try await target(arguments, uncommitted: false, background: false)
                print(target.url.absoluteString)
                return 0
            } catch {
                printError("heres: \(error.message)")
                return 1
            }
        case .selection:
            do throws(CLIError) {
                var output = ""
                try printSelection(fileURL: SelectionSnapshot.fileURL, isAppRunning: isAppRunning(), to: &output)
                print(output, terminator: "")
                return 0
            } catch {
                printError("heres: \(error.message)")
                return 1
            }
        case .waitForSend(let timeout):
            do throws(CLIError) {
                let window = try await waitForSend(fileURL: SelectionSnapshot.fileURL, timeout: .seconds(timeout), isAppRunning: { isAppRunning() })
                guard let window else {
                    printError("heres: No selection was sent within \(timeout) seconds.")
                    return 3
                }
                var output = ""
                try printSnapshot(SelectionSnapshot(windows: [window]), to: &output)
                print(output, terminator: "")
                return 0
            } catch {
                printError("heres: \(error.message)")
                return 1
            }
        case .hook:
            do throws(CLIError) {
                let input: Data
                do {
                    input = try FileHandle.standardInput.readToEnd() ?? Data()
                } catch {
                    throw CLIError("The hook's input couldn't be read: \(error.localizedDescription)")
                }
                let output = try await hookOutput(
                    input: input, fileURL: SelectionSnapshot.fileURL, isAppRunning: isAppRunning(), now: Date(), commonDir: commonDir(of:)
                )
                if let output { print(output) }
                return 0
            } catch {
                printError("heres: \(error.message)")
                return 1
            }
        }
    }

    /// Parses the arguments after the executable name; throws a usage error naming the problem.
    static func parse(_ arguments: [String]) throws(UsageError) -> CLICommand {
        if arguments.first == "selection" { return try parseSelection(arguments.dropFirst()) }
        if arguments.first == "hook" {
            guard arguments.count == 1 else { throw UsageError(message: "hook takes no arguments") }
            return .hook
        }
        if arguments.first == "diff" { return try parseDiff(arguments.dropFirst()) }
        let isLink = arguments.first == "link"
        var path: String?, values: [String: String] = [:], background = false
        var remaining = arguments.dropFirst(isLink ? 1 : 0)
        while let argument = remaining.popFirst() {
            switch argument {
            case "-h", "--help":
                return .help
            case "--commit", "--file", "--lines", "--side":
                guard let value = remaining.popFirst() else { throw UsageError(message: "\(argument) needs a value") }
                if values.updateValue(value, forKey: argument) != nil { throw UsageError(message: "\(argument) is given more than once") }
            case "--background":
                if background { throw UsageError(message: "--background is given more than once") }
                background = true
            default:
                if argument.hasPrefix("-") { throw UsageError(message: "unknown option \(argument)") }
                if path != nil { throw UsageError(message: "only one path may be given") }
                path = argument
            }
        }
        if isLink, background { throw UsageError(message: "--background can't be used with link") }
        let commit = values["--commit"], file = values["--file"]
        if file != nil, commit == nil { throw UsageError(message: "--file requires --commit") }
        let target = OpenArguments(path: path ?? ".", commit: commit, file: file, lines: try lines(values))
        return isLink ? .link(target) : .open(target, background: background)
    }

    private static func parseDiff(_ arguments: ArraySlice<String>) throws(UsageError) -> CLICommand {
        var values: [String: String] = [:], background = false
        var remaining = arguments
        while let argument = remaining.popFirst() {
            switch argument {
            case "-h", "--help":
                return .help
            case "--file", "--lines", "--side":
                guard let value = remaining.popFirst() else { throw UsageError(message: "\(argument) needs a value") }
                if values.updateValue(value, forKey: argument) != nil { throw UsageError(message: "\(argument) is given more than once") }
            case "--background":
                if background { throw UsageError(message: "--background is given more than once") }
                background = true
            default:
                if argument.hasPrefix("-") { throw UsageError(message: "unknown option \(argument)") }
                throw UsageError(message: "unexpected argument \(argument): heres diff opens the repository of the current folder")
            }
        }
        return .diff(DiffArguments(file: values["--file"], lines: try lines(values)), background: background)
    }

    private static func lines(_ values: [String: String]) throws(UsageError) -> LineRange? {
        if values["--lines"] != nil, values["--file"] == nil { throw UsageError(message: "--lines requires --file") }
        if values["--side"] != nil, values["--lines"] == nil { throw UsageError(message: "--side requires --lines") }
        let side = try values["--side"].map { (raw) throws(UsageError) in
            guard let side = LineRange.Side(rawValue: raw) else { throw UsageError(message: "--side expects old or new") }
            return side
        }
        return try values["--lines"].map { (raw) throws(UsageError) in
            guard let lines = try? LineRange(raw, side: side ?? .new) else {
                throw UsageError(message: "--lines expects <n>[-<m>], lines n to m with 1 ≤ n ≤ m, such as 40 or 40-58")
            }
            return lines
        }
    }

    private static func parseSelection(_ arguments: ArraySlice<String>) throws(UsageError) -> CLICommand {
        var wait = false, timeout: String?
        var remaining = arguments
        while let argument = remaining.popFirst() {
            switch argument {
            case "--wait":
                if wait { throw UsageError(message: "--wait is given more than once") }
                wait = true
            case "--timeout":
                guard let value = remaining.popFirst() else { throw UsageError(message: "--timeout needs a value") }
                if timeout != nil { throw UsageError(message: "--timeout is given more than once") }
                timeout = value
            default:
                throw UsageError(message: "selection takes only --wait and --timeout <seconds>")
            }
        }
        guard wait else {
            if timeout != nil { throw UsageError(message: "--timeout requires --wait") }
            return .selection
        }
        guard let seconds = Int(timeout ?? "600"), (1...3600).contains(seconds) else {
            throw UsageError(message: "--timeout expects whole seconds from 1 to 3600")
        }
        return .waitForSend(timeout: seconds)
    }

    /// Turns a `--file` argument into a path relative to the repo's top level; throws when it is outside the repo or is the top level itself.
    static func repoPath(_ argument: String, currentDirectory: URL, root: URL) throws(CLIError) -> RepoPath {
        let joined = argument.hasPrefix("/") ? argument : currentDirectory.path + "/" + argument
        var components: [Substring] = []
        for component in joined.split(separator: "/") where component != "." {
            if component == ".." { _ = components.popLast() } else { components.append(component) }
        }
        func path(_ count: Int) -> String { "/" + components.prefix(count).joined(separator: "/") }

        // a symlink is a file git tracks, so only the folders above it are resolved; a file the commit deleted may not exist
        var existing = components.count - (isSymbolicLink(path(components.count)) ? 1 : 0)
        var resolved = realPath(path(existing))
        while resolved == nil, existing > 0 {
            existing -= 1
            resolved = realPath(path(existing))
        }
        let base = resolved.map { $0 == "/" ? "" : $0 } ?? ""
        let full = base + components.dropFirst(existing).map { "/" + $0 }.joined()

        let rootPrefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        guard (full + "/").hasPrefix(rootPrefix) else { throw CLIError("“\(argument)” is outside the repository at \(root.path).") }
        let relative = String(full.dropFirst(rootPrefix.count))
        if relative.isEmpty { throw CLIError("“\(argument)” is the repository's top level; --file expects a file in it.") }
        return try reportingGitErrors { () throws(GitError) in try RepoPath(relative) }
    }

    /// Prints the open windows' selection as JSON, or throws when Heres isn't running or the state file is unreadable.
    static func printSelection(fileURL: URL, isAppRunning: Bool, to output: inout some TextOutputStream) throws(CLIError) {
        // a crash leaves the file behind, so it is only read while the app runs
        guard isAppRunning else { throw CLIError("Heres isn't running.") }
        try printSnapshot(try readSnapshot(fileURL: fileURL), to: &output)
    }

    /// Reads the state file, a missing one as no windows; throws when it is unreadable.
    static func readSnapshot(fileURL: URL) throws(CLIError) -> SelectionSnapshot {
        do {
            return try JSONDecoder().decode(SelectionSnapshot.self, from: Data(contentsOf: fileURL))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // the app hasn't written it yet, so no window has a selection
            return SelectionSnapshot(windows: [])
        } catch {
            throw CLIError("The selection file \(fileURL.path) can't be read: \(describe(error))")
        }
    }

    private static func printSnapshot(_ snapshot: SelectionSnapshot, to output: inout some TextOutputStream) throws(CLIError) {
        do {
            print(try snapshot.printed.json(within: outputLimit), to: &output)
        } catch {
            throw CLIError("The selection couldn't be written as JSON: \(error.localizedDescription)")
        }
    }

    private static func open(_ arguments: OpenArguments, uncommitted: Bool, background: Bool) async -> Int32 {
        do throws(CLIError) {
            let target = try await target(arguments, uncommitted: uncommitted, background: background)
            try await openInApp(target.url, activates: !background)
            return 0
        } catch {
            printError("heres: \(error.message)")
            return 1
        }
    }

    private static func target(_ arguments: OpenArguments, uncommitted: Bool, background: Bool) async throws(CLIError) -> OpenTarget {
        let currentDirectory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        let folder = URL(fileURLWithPath: arguments.path, isDirectory: true, relativeTo: currentDirectory).absoluteURL
        let runner = try reportingGitErrors { () throws(GitError) in
            GitRunner(git: try GitLocator.find(), environment: ProcessInfo.processInfo.environment)
        }
        let client: GitClient
        do throws(GitError) { client = try await GitClient.open(folder, runner: runner) } catch { throw CLIError(error) }

        var hash: CommitHash?
        if let commit = arguments.commit {
            let revision = try reportingGitErrors { () throws(GitError) in try Revision(commit) }
            do throws(GitError) { hash = try await client.resolveCommit(revision) } catch { throw CLIError(error) }
            if hash == nil { throw CLIError("\(commit) doesn't name a commit in \(client.repo.name).") }
        }
        let root = URL(fileURLWithPath: realPath(client.repo.root) ?? client.repo.root, isDirectory: true)
        let repoFile = try arguments.file.map { (file) throws(CLIError) in try repoPath(file, currentDirectory: currentDirectory, root: root) }
        return try reportingGitErrors { () throws(GitError) in
            try OpenTarget(folder: root, commit: hash, uncommitted: uncommitted, file: repoFile, lines: arguments.lines, background: background)
        }
    }

    private static func commonDir(of folder: URL) async throws(GitError) -> String? {
        let runner = GitRunner(git: try GitLocator.find(), environment: ProcessInfo.processInfo.environment)
        do throws(GitError) {
            return try await GitClient.open(folder, runner: runner).repo.commonDir
        } catch .notARepository, .bareRepository {
            return nil
        }
    }

    private static func isAppRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: AppIdentity.bundleID).isEmpty
    }

    private static func openInApp(_ url: URL, activates: Bool) async throws(CLIError) {
        let app = try findApp()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activates
        do {
            _ = try await NSWorkspace.shared.open([url], withApplicationAt: app, configuration: configuration)
        } catch {
            throw CLIError("Heres couldn't be opened: \(error.localizedDescription)")
        }
    }

    // the helper sits at <app>/Contents/Helpers/heres, run directly or through the ~/.local/bin link
    private static func findApp() throws(CLIError) -> URL {
        if let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() {
            let app = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            if Array(executable.pathComponents.suffix(3)) == ["Contents", "Helpers", "heres"], app.pathExtension == "app",
               Bundle(url: app)?.bundleIdentifier == AppIdentity.bundleID {
                return app
            }
        }
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: AppIdentity.bundleID) { return app }
        throw CLIError("Heres.app wasn't found; install it with scripts/install.sh.")
    }

    private static func describe(_ error: any Error) -> String {
        guard let error = error as? DecodingError else { return error.localizedDescription }
        let context: DecodingError.Context
        switch error {
        case .dataCorrupted(let found), .keyNotFound(_, let found), .typeMismatch(_, let found), .valueNotFound(_, let found): context = found
        @unknown default: return String(describing: error)
        }
        let path = context.codingPath.map { key in key.intValue.map { "[\($0)]" } ?? ".\(key.stringValue)" }.joined().drop { $0 == "." }
        return path.isEmpty ? context.debugDescription : "\(path): \(context.debugDescription)"
    }

    private static func reportingGitErrors<T>(_ body: () throws(GitError) -> T) throws(CLIError) -> T {
        do throws(GitError) { return try body() } catch { throw CLIError(error) }
    }

    private static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    private static func isSymbolicLink(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFLNK
    }

    private static func printError(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }
}
