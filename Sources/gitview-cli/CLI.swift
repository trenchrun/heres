import AppKit
import GitCore

/// What the command line asks for.
enum CLICommand: Equatable {
    case open(path: String, commit: String?, file: String?)
    case selection
    case help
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

/// The `gitview` command: opens a repo in the app, optionally selecting a commit and a file, or prints the app's selection.
enum CLI {
    private static let bundleIdentifier = "local.gitview"

    static let usage = """
        Usage: gitview [--commit <rev>] [--file <path>] [path]
               gitview selection
        """
    static let help = """
        \(usage)

        Opens the Git repository containing path, the current folder by default, in gitview.

          --commit <rev>   Selects a commit: any revision git accepts, such as HEAD~2, a tag or a short hash.
          --file <path>    Selects a file the commit changes, relative to the current folder. Requires --commit.
          -h, --help       Shows this help.

        gitview selection prints the commit, file and diff lines selected in each open window as JSON,
        the most recently focused window first. A folder named selection opens as ./selection.

        """

    /// Runs the command line after the executable name and returns the exit code.
    static func run(_ arguments: [String]) async -> Int32 {
        let command: CLICommand
        do throws(UsageError) {
            command = try parse(arguments)
        } catch {
            printError("gitview: \(error.message)\n\(usage)")
            return 2
        }
        switch command {
        case .help:
            print(help, terminator: "")
            return 0
        case .open(let path, let commit, let file):
            do throws(CLIError) {
                try await open(path: path, commit: commit, file: file)
                return 0
            } catch {
                printError("gitview: \(error.message)")
                return 1
            }
        case .selection:
            do throws(CLIError) {
                let isAppRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
                var output = ""
                try printSelection(fileURL: SelectionSnapshot.fileURL, isAppRunning: isAppRunning, to: &output)
                print(output, terminator: "")
                return 0
            } catch {
                printError("gitview: \(error.message)")
                return 1
            }
        }
    }

    /// Parses the arguments after the executable name; throws a usage error naming the problem.
    static func parse(_ arguments: [String]) throws(UsageError) -> CLICommand {
        if arguments.first == "selection" {
            guard arguments.count == 1 else { throw UsageError(message: "selection takes no arguments") }
            return .selection
        }
        var path: String?, commit: String?, file: String?
        var remaining = arguments[...]
        while let argument = remaining.popFirst() {
            switch argument {
            case "-h", "--help":
                return .help
            case "--commit", "--file":
                guard let value = remaining.popFirst() else { throw UsageError(message: "\(argument) needs a value") }
                let previous = argument == "--commit" ? commit : file
                if previous != nil { throw UsageError(message: "\(argument) is given more than once") }
                if argument == "--commit" { commit = value } else { file = value }
            default:
                if argument.hasPrefix("-") { throw UsageError(message: "unknown option \(argument)") }
                if path != nil { throw UsageError(message: "only one path may be given") }
                path = argument
            }
        }
        if file != nil, commit == nil { throw UsageError(message: "--file requires --commit") }
        return .open(path: path ?? ".", commit: commit, file: file)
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

    /// Prints the open windows' selection as JSON, or throws when gitview isn't running or the state file is unreadable.
    static func printSelection(fileURL: URL, isAppRunning: Bool, to output: inout some TextOutputStream) throws(CLIError) {
        // a crash leaves the file behind, so it is only read while the app runs
        guard isAppRunning else { throw CLIError("gitview isn't running.") }
        var snapshot = SelectionSnapshot(windows: [])
        do {
            snapshot = try JSONDecoder().decode(SelectionSnapshot.self, from: Data(contentsOf: fileURL))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // the app hasn't written it yet, so no window has a selection
        } catch {
            throw CLIError("The selection file \(fileURL.path) can't be read: \(describe(error))")
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data: Data
        do { data = try encoder.encode(snapshot) } catch { throw CLIError("The selection couldn't be written as JSON: \(error.localizedDescription)") }
        print(String(decoding: data, as: UTF8.self), to: &output)
    }

    private static func open(path: String, commit: String?, file: String?) async throws(CLIError) {
        let currentDirectory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        let folder = URL(fileURLWithPath: path, isDirectory: true, relativeTo: currentDirectory).absoluteURL
        let runner = try reportingGitErrors { () throws(GitError) in
            GitRunner(git: try GitLocator.find(), environment: ProcessInfo.processInfo.environment)
        }
        let client: GitClient
        do throws(GitError) { client = try await GitClient.open(folder, runner: runner) } catch { throw CLIError(error) }

        var hash: CommitHash?
        if let commit {
            let revision = try reportingGitErrors { () throws(GitError) in try Revision(commit) }
            do throws(GitError) { hash = try await client.resolveCommit(revision) } catch { throw CLIError(error) }
            if hash == nil { throw CLIError("\(commit) doesn't name a commit in \(client.repo.name).") }
        }
        let root = URL(fileURLWithPath: realPath(client.repo.root) ?? client.repo.root, isDirectory: true)
        let repoFile = try file.map { (file) throws(CLIError) in try repoPath(file, currentDirectory: currentDirectory, root: root) }
        let target = try reportingGitErrors { () throws(GitError) in try OpenTarget(folder: root, commit: hash, file: repoFile) }
        try await openInApp(target.url)
    }

    private static func openInApp(_ url: URL) async throws(CLIError) {
        let app = try findApp()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        do {
            _ = try await NSWorkspace.shared.open([url], withApplicationAt: app, configuration: configuration)
        } catch {
            throw CLIError("gitview couldn't be opened: \(error.localizedDescription)")
        }
    }

    // the helper sits at <app>/Contents/Helpers/gitview, run directly or through the ~/.local/bin link
    private static func findApp() throws(CLIError) -> URL {
        if let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() {
            let app = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            if Array(executable.pathComponents.suffix(3)) == ["Contents", "Helpers", "gitview"], app.pathExtension == "app",
               Bundle(url: app)?.bundleIdentifier == bundleIdentifier {
                return app
            }
        }
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) { return app }
        throw CLIError("gitview.app wasn't found; install it with scripts/install.sh.")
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
