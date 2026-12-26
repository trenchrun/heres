import AppKit
import GitCore
import ProcessLookup

/// What the command line asks for.
enum CLICommand: Equatable {
    case open(OpenArguments, background: Bool)
    case link(OpenArguments)
    case diff(DiffArguments, background: Bool)
    case linkDiff(DiffArguments)
    /// nil and "-" read stdin; `keep` keeps the set with its commit instead of showing it.
    case notes(file: String?, background: Bool, keep: Bool = false)
    case selection(all: Bool)
    case waitForSend(timeout: Int)
    case review(all: Bool)
    case waitForReview(timeout: Int)
    /// nil and "-" read stdin.
    case reviewReply(file: String?)
    case worktrees(all: Bool)
    case hook
    case mcp
    case pluginPath
    case help
}

/// The target arguments `heres` and `heres link` share, as typed.
struct OpenArguments: Equatable {
    let path: String
    let commit: String?
    let file: String?
    let lines: LineRange?
}

/// What `heres diff` compares, as typed; an omitted side of `..` or `...` is "HEAD".
enum DiffRevisions: Hashable {
    case uncommitted
    case workingTree(base: String, mergeBase: Bool)
    case commits(base: String, head: String, mergeBase: Bool)
}

/// The arguments of `heres diff` and `heres link diff`, as typed.
struct DiffArguments: Equatable {
    let revisions: DiffRevisions
    let file: String?
    let lines: LineRange?
}

/// What a comparison's resolved ends are: `base` with `head`, or with the working tree when `head` is nil.
struct DiffEnds: Equatable {
    let base: CommitHash
    let head: CommitHash?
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

    /// The message the app shows for a GitCore error, with the install command when the developer tools are missing.
    init(_ error: GitError) {
        guard case .failure(_, let message) = BridgeReply(error) else { preconditionFailure("BridgeReply(GitError) is always a failure") }
        self.message = error == .developerToolsMissing ? message + "\nInstall them with: xcode-select --install" : message
    }
}

/// The `heres` command: opens a target in the app or prints its link, or prints the app's selection.
enum CLI {
    /// What `--lines` and a note's `lines` take, for their messages.
    static let linesSyntax = "<n>[-<m>], lines n to m with 1 ≤ n ≤ m, such as 40 or 40-58"

    static let usage = """
        Usage: heres [--commit <rev>] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background] [path]
               heres diff [<rev> | <a> <b> | <a>..<b> | <a>...<b>] [--merge-base] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background]
               heres link [--commit <rev>] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [path]
               heres link diff (<a> <b> | <a>..<b> | <a>...<b>) [--merge-base] [--file <path>] [--lines <n>[-<m>]] [--side old|new]
               heres notes [--background | --keep] [<file> | -]
               heres selection [--all | --wait [--timeout <seconds>]]
               heres review [--all | --wait [--timeout <seconds>]]
               heres review reply [<file> | -]
               heres worktrees [--all]
               heres hook
               heres mcp
               heres plugin path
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
        With a revision, it compares the working tree with that revision; with two, as <a> <b> or <a>..<b>, it compares
        commit <b> with commit <a>. <a>...<b> compares <b> with the merge base of <a> and <b>, and --merge-base does
        the same for two revisions, or compares the working tree with the merge base of the revision and HEAD.
        An omitted side of .. or ... is HEAD. The window lists the range's commits beside their combined changes.
        --file, --lines and --background work as above, without --commit. The lines are numbered in the working tree
        or the second commit, or with --side old in HEAD or the base. A folder named diff opens as ./diff.

        heres link prints the heres:// URL that opens the same target, for a link to click, without opening Heres.
        heres link diff prints the URL of a range between two commits; uncommitted changes get no links, since their
        lines move. A folder named link opens as ./link.

        heres notes reads a note set as JSON from a file, or from stdin without a file or with -, checks it in the current
        folder's repository and shows it in Heres on its first note. The set is an object with an optional "title" and
        "notes": 1 to 100 notes, in the order to read them. Each note has "text", in a Markdown subset, and is on a
        "commit" or the uncommitted changes, with "uncommitted": true. "base" makes it a range, as heres diff <base>
        [<commit>] compares, and "mergeBase": true compares with the merge base. "file" is a path relative to the
        repository's top level, "lines" takes <n>[-<m>] and "side" takes "old" or "new", as above. A new set replaces
        the one the window shows. --background works as above.
        --keep keeps the notes with their commit instead of showing them: every note is on the same commit, and a note
        may carry "image", the path of a PNG or JPEG of up to 10 MiB. Heres shows them with that version.
        A folder named notes opens as ./notes.

        heres selection prints the commit, file and diff lines selected in one window as JSON: the most recently focused
        window of the current folder's repository, in any of its worktrees, or of any repository when none of its
        windows is open. --all prints every worktree open in a window, the most recently shown first. A folder named
        selection opens as ./selection.

        heres selection --wait waits for the next selection sent from Heres with Edit ▸ Send Selection to Agent (⌘↩)
        and prints it. It gives up after --timeout seconds, 600 by default, with exit status 3.

        heres review prints the reviews sent from Heres with Edit ▸ Send Review to Agent (⇧⌘↩) for the current folder's
        repository, in any of its worktrees, as JSON: each worktree's sent comments still without a reply, the most
        recently shown first, leaving out a review without any. --all prints every sent comment with its reply, and those
        sent to a Claude cloud session, which makes their changes, with its id as session.
        It takes the latest Send of each review it prints, so the prompt hook doesn't add it again. When the repository's
        mode turns on Task commits or Plain replies, instructions says what the user asks of the replies and commits.
        A folder named review opens as ./review.

        heres review --wait waits for the next review sent for the current folder's repository and prints it with the
        comments it carried. It gives up after --timeout seconds, 600 by default, with exit status 3.

        heres review reply reads replies to a review's comments as JSON from a file, or from stdin without a file or with -,
        and shows each on its comment in the review's window, without bringing Heres to the front. The input is an object
        with "review", the id heres review prints, and "replies": 1 to 100 replies to distinct comments. Each reply has
        "comment", the comment's number, "text" in the notes' Markdown subset, and "addressed": true when the code changed
        as the comment asks, or false with the answer in "text". A later reply to a comment replaces the earlier one.

        heres worktrees prints the current folder's repository's worktrees as JSON, without Heres: each one's path and branch,
        its commits ahead of and behind the base branch (origin/HEAD's target, else main, else master), the files changed
        since their merge base, its uncommitted changes, its last activity and whether it is merged, squash merges included.
        Its lock, a missing folder, the other worktrees changing the same files and commands that clean it up show when
        present. --all adds HEAD, the merge base, the merging commit, the branch's description, a gone upstream and every
        path. To fit the size limit, the longest path lists are shortened first, counted in pathCount or more, then the
        last worktrees are left out, counted in omitted. A folder named worktrees opens as ./worktrees.

        heres hook is a Claude Code hook for the events docs/claude-code.md lists, reading the hook's input on stdin. It
        records the session's status for Heres. On UserPromptSubmit, it also adds a selection or review sent from Heres
        to the prompt: a Send reaches the next prompt in the session working in the worktree it was sent from, and, when
        no session works there, in any session of the repository. On SessionStart, it adds Task commits' instruction
        when the session's repository's mode turns it on. docs/claude-code.md shows how to set it up. A folder named
        hook opens as ./hook.

        heres mcp serves the agent commands as Model Context Protocol tools on stdin and stdout, for an MCP client such
        as Claude Code to start. docs/mcp.md shows how to add it. A folder named mcp opens as ./mcp.

        heres plugin path prints the folder of the Claude Code plugin in the Heres.app this command belongs to, for Claude
        Code's marketplace to install. A folder named plugin opens as ./plugin.

        """

    /// Runs the command line after the executable name and returns the exit code.
    static func run(_ arguments: [String]) async -> Int32 {
        let command: CLICommand
        do throws(UsageError) {
            command = try parse(arguments)
        } catch {
            printError("heres: \(error.message)\n\(usage)")
            // exit 2 from a hook blocks the user's prompt, a tool call or Claude's stop
            return arguments.first == "hook" ? 1 : 2
        }
        switch command {
        case .help:
            print(help, terminator: "")
            return 0
        case .open(let arguments, let background):
            return await open(background: background) { () async throws(CLIError) in try await target(arguments, background: background) }
        case .diff(let arguments, let background):
            return await open(background: background) { () async throws(CLIError) in try await target(arguments, background: background) }
        case .link(let arguments):
            return await printLink { () async throws(CLIError) in try await target(arguments, background: false) }
        case .linkDiff(let arguments):
            return await printLink { () async throws(CLIError) in try await target(arguments, background: false) }
        case .notes(let file, let background, let keep):
            return await postNotes(file: file == "-" ? nil : file, background: background, keep: keep)
        case .reviewReply(let file):
            return await postReplies(file: file == "-" ? nil : file)
        case .selection(let all):
            do throws(CLIError) {
                let settings = try readSettings(besides: SelectionSnapshot.fileURL)
                let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
                var output = ""
                try await printSelection(
                    fileURL: SelectionSnapshot.fileURL, isAppRunning: isAppRunning(), all: all, limit: settings.sizeLimit,
                    commonDir: { () async throws(CLIError) in
                        do throws(GitError) { return try await commonDir(of: cwd) } catch { throw CLIError(error) }
                    }, to: &output)
                print(output, terminator: "")
                return 0
            } catch {
                printError("heres: \(error.message)")
                return 1
            }
        case .waitForSend(let timeout):
            do throws(CLIError) {
                let settings = try readSettings(besides: SelectionSnapshot.fileURL)
                let window = try await waitForSend(fileURL: SelectionSnapshot.fileURL, timeout: .seconds(timeout), isAppRunning: { isAppRunning() })
                guard let window else {
                    printError("heres: No selection was sent within \(timeout) seconds.")
                    return 3
                }
                var output = ""
                try printSnapshot(SelectionSnapshot(windows: [window]), within: settings.sizeLimit, to: &output)
                print(output, terminator: "")
                return 0
            } catch {
                printError("heres: \(error.message)")
                return 1
            }
        case .review(let all):
            do throws(CLIError) {
                let settings = try readSettings(besides: SelectionSnapshot.fileURL)
                let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
                let commonDir = try await reviewCommonDir(folder: cwd, isAppRunning: isAppRunning())
                let snapshot = try readSnapshot(fileURL: SelectionSnapshot.fileURL)
                let entries = reviews(in: snapshot, commonDir: commonDir, comments: all ? \.comments : \.unrepliedComments)
                let instructions = reviewInstructions(commonDir: commonDir, besides: SelectionSnapshot.fileURL) { printError("heres: \($0.message)") }
                var output = ""
                try printReviews(entries, instructions: instructions, within: settings.sizeLimit, quotingLines: settings.quotedLines, to: &output)
                print(output, terminator: "")
                try takeReviewSends(entries, folder: SelectionSnapshot.deliveredFolder(besides: SelectionSnapshot.fileURL))
                return 0
            } catch {
                printError("heres: \(error.message)")
                return 1
            }
        case .waitForReview(let timeout):
            do throws(CLIError) {
                let settings = try readSettings(besides: SelectionSnapshot.fileURL)
                let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
                let commonDir = try await reviewCommonDir(folder: cwd, isAppRunning: isAppRunning())
                let entry = try await waitForReview(
                    fileURL: SelectionSnapshot.fileURL, commonDir: commonDir, timeout: .seconds(timeout), isAppRunning: { isAppRunning() })
                guard let entry else {
                    printError("heres: No review was sent within \(timeout) seconds.")
                    return 3
                }
                let instructions = reviewInstructions(commonDir: commonDir, besides: SelectionSnapshot.fileURL) { printError("heres: \($0.message)") }
                var output = ""
                try printReviews([entry], instructions: instructions, within: settings.sizeLimit, quotingLines: settings.quotedLines, to: &output)
                print(output, terminator: "")
                return 0
            } catch {
                printError("heres: \(error.message)")
                return 1
            }
        case .worktrees(let all):
            do throws(CLIError) {
                let settings = try readSettings(besides: SelectionSnapshot.fileURL)
                let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
                print(try await worktrees(in: cwd, all: all, limit: settings.sizeLimit))
                return 0
            } catch {
                printError("heres: \(error.message)")
                return 1
            }
        case .mcp:
            let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
            return await MCPServer.serve(environment: .live(environment: ProcessInfo.processInfo.environment, currentDirectory: cwd))
        case .pluginPath:
            do throws(CLIError) {
                print(try pluginFolder(app: enclosingApp()).path)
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
                let settings = try readSettings(besides: SelectionSnapshot.fileURL)
                let result = try await hookOutput(
                    input: input, fileURL: SelectionSnapshot.fileURL, isAppRunning: isAppRunning(), now: Date(), settings: settings,
                    environment: ProcessInfo.processInfo.environment, process: ProcessLookup.sessionProcess(),
                    repo: { (folder) async throws(GitError) in try await repo(of: folder) }
                )
                if let output = result.output { print(output) }
                for case let failure? in [result.recordingFailure, result.modesFailure] { printError("heres: \(failure.message)") }
                return result.output == nil && (result.recordingFailure != nil || result.modesFailure != nil) ? 1 : 0
            } catch {
                printError("heres: \(error.message)")
                return 1
            }
        }
    }

    /// Parses the arguments after the executable name; throws a usage error naming the problem.
    static func parse(_ arguments: [String]) throws(UsageError) -> CLICommand {
        if arguments.first == "selection" {
            let read = try parseRead(arguments.dropFirst(), command: "selection")
            return read.timeout.map(CLICommand.waitForSend) ?? .selection(all: read.all)
        }
        if arguments.first == "review", arguments.dropFirst().first == "reply" { return try parseReviewReply(arguments.dropFirst(2)) }
        if arguments.first == "review" {
            let read = try parseRead(arguments.dropFirst(), command: "review")
            return read.timeout.map(CLICommand.waitForReview) ?? .review(all: read.all)
        }
        if arguments.first == "hook" {
            guard arguments.count == 1 else { throw UsageError(message: "hook takes no arguments") }
            return .hook
        }
        if arguments.first == "mcp" {
            if arguments.contains("-h") || arguments.contains("--help") { return .help }
            guard arguments.count == 1 else { throw UsageError(message: "mcp takes no arguments") }
            return .mcp
        }
        if arguments.first == "plugin" {
            if arguments.contains("-h") || arguments.contains("--help") { return .help }
            guard arguments.dropFirst().elementsEqual(["path"]) else { throw UsageError(message: "plugin takes one subcommand, path") }
            return .pluginPath
        }
        if arguments.first == "notes" { return try parseNotes(arguments.dropFirst()) }
        if arguments.first == "worktrees" { return try parseWorktrees(arguments.dropFirst()) }
        if arguments.first == "diff" { return try parseDiff(arguments.dropFirst(), isLink: false) }
        if arguments.first == "link", arguments.dropFirst().first == "diff" { return try parseDiff(arguments.dropFirst(2), isLink: true) }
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

    private static func parseDiff(_ arguments: ArraySlice<String>, isLink: Bool) throws(UsageError) -> CLICommand {
        var values: [String: String] = [:], background = false, mergeBase = false, revisions: [String] = []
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
            case "--merge-base":
                if mergeBase { throw UsageError(message: "--merge-base is given more than once") }
                mergeBase = true
            default:
                if argument.hasPrefix("-") { throw UsageError(message: "unknown option \(argument)") }
                revisions.append(argument)
            }
        }
        if isLink, background { throw UsageError(message: "--background can't be used with link") }
        let diff = DiffArguments(revisions: try diffRevisions(revisions, mergeBase: mergeBase), file: values["--file"], lines: try lines(values))
        guard isLink else { return .diff(diff, background: background) }
        guard case .commits = diff.revisions else {
            throw UsageError(
                message: "heres link diff needs a range between two commits, such as main...feature: uncommitted changes get no links, since their lines move")
        }
        return .linkDiff(diff)
    }

    private static func parseNotes(_ arguments: ArraySlice<String>) throws(UsageError) -> CLICommand {
        var file: String?, background = false, keep = false
        for argument in arguments {
            switch argument {
            case "-h", "--help":
                return .help
            case "--background":
                if background { throw UsageError(message: "--background is given more than once") }
                background = true
            case "--keep":
                if keep { throw UsageError(message: "--keep is given more than once") }
                keep = true
            default:
                if argument.hasPrefix("-"), argument != "-" { throw UsageError(message: "unknown option \(argument)") }
                if file != nil { throw UsageError(message: "only one file may be given") }
                file = argument
            }
        }
        if keep, background { throw UsageError(message: "--keep and --background can't be combined") }
        return .notes(file: file, background: background, keep: keep)
    }

    private static func parseReviewReply(_ arguments: ArraySlice<String>) throws(UsageError) -> CLICommand {
        var file: String?
        for argument in arguments {
            if argument == "-h" || argument == "--help" { return .help }
            if argument.hasPrefix("-"), argument != "-" { throw UsageError(message: "unknown option \(argument)") }
            if file != nil { throw UsageError(message: "review reply takes one file, or - for stdin") }
            file = argument
        }
        return .reviewReply(file: file)
    }

    private static func parseWorktrees(_ arguments: ArraySlice<String>) throws(UsageError) -> CLICommand {
        var all = false
        for argument in arguments {
            switch argument {
            case "-h", "--help":
                return .help
            case "--all":
                if all { throw UsageError(message: "--all is given more than once") }
                all = true
            default:
                throw UsageError(message: "worktrees takes only --all")
            }
        }
        return .worktrees(all: all)
    }

    private static func diffRevisions(_ revisions: [String], mergeBase: Bool) throws(UsageError) -> DiffRevisions {
        if revisions.count > 2 { throw UsageError(message: "only two revisions may be given") }
        for revision in revisions {
            guard let range = try dottedRange(revision) else { continue }
            if revisions.count > 1 { throw UsageError(message: "\(revision) can't be given with another revision") }
            if mergeBase { throw UsageError(message: "--merge-base takes one or two revisions, not the range \(revision)") }
            return range
        }
        switch revisions.count {
        case 0:
            if mergeBase { throw UsageError(message: "--merge-base needs one or two revisions") }
            return .uncommitted
        case 1: return .workingTree(base: revisions[0], mergeBase: mergeBase)
        default: return .commits(base: revisions[0], head: revisions[1], mergeBase: mergeBase)
        }
    }

    private static func dottedRange(_ revision: String) throws(UsageError) -> DiffRevisions? {
        guard let dots = revision.range(of: "..") else { return nil }
        let mergeBase = revision[dots.upperBound...].hasPrefix(".")
        let base = revision[..<dots.lowerBound], head = revision[(mergeBase ? revision.index(after: dots.upperBound) : dots.upperBound)...]
        if base.isEmpty, head.isEmpty { throw UsageError(message: "\(revision) needs a revision on at least one side") }
        return .commits(base: base.isEmpty ? "HEAD" : String(base), head: head.isEmpty ? "HEAD" : String(head), mergeBase: mergeBase)
    }

    private static func lines(_ values: [String: String]) throws(UsageError) -> LineRange? {
        if values["--lines"] != nil, values["--file"] == nil { throw UsageError(message: "--lines requires --file") }
        if values["--side"] != nil, values["--lines"] == nil { throw UsageError(message: "--side requires --lines") }
        let side = try values["--side"].map { (raw) throws(UsageError) in
            guard let side = LineRange.Side(rawValue: raw) else { throw UsageError(message: "--side expects old or new") }
            return side
        }
        return try values["--lines"].map { (raw) throws(UsageError) in
            guard let lines = try? LineRange(raw, side: side ?? .new) else { throw UsageError(message: "--lines expects \(linesSyntax)") }
            return lines
        }
    }

    private static func parseRead(_ arguments: ArraySlice<String>, command: String) throws(UsageError) -> (all: Bool, timeout: Int?) {
        var all = false, wait = false, timeout: String?
        var remaining = arguments
        while let argument = remaining.popFirst() {
            switch argument {
            case "--all":
                if all { throw UsageError(message: "--all is given more than once") }
                all = true
            case "--wait":
                if wait { throw UsageError(message: "--wait is given more than once") }
                wait = true
            case "--timeout":
                guard let value = remaining.popFirst() else { throw UsageError(message: "--timeout needs a value") }
                if timeout != nil { throw UsageError(message: "--timeout is given more than once") }
                timeout = value
            default:
                throw UsageError(message: "\(command) takes only --all, --wait and --timeout <seconds>")
            }
        }
        if all, wait || timeout != nil { throw UsageError(message: "--all can't be used with --wait or --timeout") }
        guard wait else {
            if timeout != nil { throw UsageError(message: "--timeout requires --wait") }
            return (all, nil)
        }
        guard let seconds = Int(timeout ?? "600"), (1...3600).contains(seconds) else {
            throw UsageError(message: "--timeout expects whole seconds from 1 to 3600")
        }
        return (false, seconds)
    }

    /// Resolves a comparison's ends, or returns nil for the uncommitted changes against HEAD; reports a choice among merge bases through `warn`.
    static func resolveEnds(
        _ revisions: DiffRevisions, repoName: String,
        resolve: (String) async throws(CLIError) -> CommitHash?,
        mergeBases: (CommitHash, CommitHash) async throws(CLIError) -> [CommitHash],
        warn: (String) -> Void
    ) async throws(CLIError) -> DiffEnds? {
        func commit(_ revision: String) async throws(CLIError) -> CommitHash {
            guard let hash = try await resolve(revision) else { throw CLIError("\(revision) doesn't name a commit in \(repoName).") }
            return hash
        }
        func mergeBase(_ a: String, _ aHash: CommitHash, _ b: String, _ bHash: CommitHash) async throws(CLIError) -> CommitHash {
            let bases = try await mergeBases(aHash, bHash)
            guard let first = bases.first else { throw CLIError("\(a) and \(b) have no merge base.") }
            if bases.count > 1 { warn("warning: \(a) and \(b) have several merge bases; using \(first.value).") }
            return first
        }

        switch revisions {
        case .uncommitted:
            return nil
        case .workingTree(let base, let usesMergeBase):
            let baseHash = try await commit(base)
            guard usesMergeBase else { return DiffEnds(base: baseHash, head: nil) }
            return DiffEnds(base: try await mergeBase(base, baseHash, "HEAD", try await commit("HEAD")), head: nil)
        case .commits(let base, let head, let usesMergeBase):
            let baseHash = try await commit(base), headHash = try await commit(head)
            guard usesMergeBase else { return DiffEnds(base: baseHash, head: headHash) }
            return DiffEnds(base: try await mergeBase(base, baseHash, head, headHash), head: headHash)
        }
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

    /// Prints the windows `selectedWindows` picks as JSON within `limit`; throws when Heres isn't running, before running `commonDir`, or a file is unreadable.
    static func printSelection(
        fileURL: URL, isAppRunning: Bool, all: Bool = false, limit: Int = AgentSettings.defaults.sizeLimit,
        commonDir: () async throws(CLIError) -> String?, to output: inout some TextOutputStream
    ) async throws(CLIError) {
        // a crash leaves the file behind, so it is only read while the app runs
        guard isAppRunning else { throw CLIError("Heres isn't running.") }
        let repo = all ? nil : try await commonDir()
        try printSnapshot(selectedWindows(try readSnapshot(fileURL: fileURL), commonDir: repo, all: all), within: limit, to: &output)
    }

    /// The windows `heres selection` prints: all, or the most recently focused of `commonDir`'s repository, else of any.
    static func selectedWindows(_ snapshot: SelectionSnapshot, commonDir: String?, all: Bool) -> SelectionSnapshot {
        guard !all else { return snapshot }
        let repo = commonDir.map(RepoKey.init(root:))
        let window = snapshot.windows.first { window in repo != nil && window.commonDir.map(RepoKey.init(root:)) == repo } ?? snapshot.windows.first
        return SelectionSnapshot(windows: window.map { [$0] } ?? [])
    }

    /// The settings beside the state file, the defaults when it is missing; throws naming the file and key when it is invalid.
    static func readSettings(besides stateFile: URL) throws(CLIError) -> AgentSettings {
        try reportingGitErrors { () throws(GitError) in try AgentSettings.read(from: AgentSettings.fileURL(besides: stateFile)) ?? .defaults }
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

    /// Prints a snapshot as JSON within `limit`, as `heres selection` and its wait do.
    static func printSnapshot(_ snapshot: SelectionSnapshot, within limit: Int, to output: inout some TextOutputStream) throws(CLIError) {
        do {
            print(try snapshot.printed.json(within: limit), to: &output)
        } catch {
            throw CLIError("The selection couldn't be written as JSON: \(error.localizedDescription)")
        }
    }

    private static func open(background: Bool, _ target: () async throws(CLIError) -> OpenTarget) async -> Int32 {
        do throws(CLIError) {
            try await openInApp(try await target().url, activates: !background)
            return 0
        } catch {
            printError("heres: \(error.message)")
            return 1
        }
    }

    private static func printLink(_ target: () async throws(CLIError) -> OpenTarget) async -> Int32 {
        do throws(CLIError) {
            print(try await target().url.absoluteString)
            return 0
        } catch {
            printError("heres: \(error.message)")
            return 1
        }
    }

    private static func postNotes(file: String?, background: Bool, keep: Bool) async -> Int32 {
        let input: NotesInput, images: [Int: Data]
        do throws(NotesInputError) {
            let data = try readNotesInput(file, terminalMessage: "heres notes reads a note set as JSON from a file or stdin")
            do throws(NotesInputError) {
                input = try decodeNotes(data, keep: keep)
                let currentDirectory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
                images = keep ? try readImages(input, currentDirectory: currentDirectory) : [:]
            } catch {
                throw NotesInputError(message: "\(file ?? "stdin"): \(error.message)")
            }
        } catch {
            printError("heres: \(error.message)")
            return 2
        }
        if keep { return await keepNotes(input, images: images, file: file) }
        do throws(CLIError) {
            let repo = try await Repo(".")
            let set = try await resolveNotes(
                input, repoName: repo.client.repo.name, resolve: { (revision) async throws(CLIError) in try await repo.resolve(revision) },
                mergeBases: { (a, b) async throws(CLIError) in try await repo.mergeBases(a, b) }, warn: { printError("heres: \($0)") })
            try await handOverNotes(
                set, repo: repo.root, stateFile: SelectionSnapshot.fileURL, background: background,
                openInApp: { (url, activates) async throws(CLIError) in try await openInApp(url, activates: activates) },
                warn: { printError("heres: \($0)") })
            return 0
        } catch {
            printError("heres: \(error.message)")
            return 1
        }
    }

    private static func keepNotes(_ input: NotesInput, images: [Int: Data], file: String?) async -> Int32 {
        do throws(KeepFailure) {
            let repo: Repo
            do throws(CLIError) { repo = try await Repo(".") } catch { throw .other(error) }
            print(try await keepNotes(input, images: images, repo: repo, stateFile: SelectionSnapshot.fileURL, now: Date()) { printError("heres: \($0)") })
            return 0
        } catch {
            switch error {
            case .input(let mistake):
                printError("heres: \(file ?? "stdin"): \(mistake.message)")
                return 2
            case .other(let failure):
                printError("heres: \(failure.message)")
                return 1
            }
        }
    }

    /// Writes a note set beside the state file and hands the app its URL, discarding the set when the handoff fails.
    static func handOverNotes(
        _ set: NoteSet, repo: URL, stateFile: URL, background: Bool, openInApp: (URL, Bool) async throws(CLIError) -> Void, warn: (String) -> Void
    ) async throws(CLIError) {
        let folder = NoteSet.folder(besides: stateFile)
        let id = try reportingGitErrors { () throws(GitError) in try set.write(to: folder) }
        do throws(CLIError) {
            let target = try reportingGitErrors { () throws(GitError) in
                try OpenTarget(folder: repo, commit: nil, file: nil, notes: id, background: background)
            }
            try await openInApp(target.url, !background)
        } catch let failure {
            do throws(GitError) { try NoteSet.discard(id, from: folder) } catch { warn(CLIError(error).message) }
            throw failure
        }
    }

    private static func postReplies(file: String?) async -> Int32 {
        let input: RepliesInput
        do throws(NotesInputError) {
            let data = try readNotesInput(file, terminalMessage: "heres review reply reads replies as JSON from a file or stdin")
            do throws(NotesInputError) {
                input = try decodeReplies(data)
            } catch {
                throw NotesInputError(message: "\(file ?? "stdin"): \(error.message)")
            }
        } catch {
            printError("heres: \(error.message)")
            return 2
        }
        do throws(CLIError) {
            try await sendReplies(
                input, stateFile: SelectionSnapshot.fileURL, isAppRunning: isAppRunning(),
                openInApp: { (url, activates) async throws(CLIError) in try await openInApp(url, activates: activates) })
            return 0
        } catch {
            printError("heres: \(error.message)")
            return 1
        }
    }

    /// Checks replies against the state file, writes them and hands the app their URL without activating; deletes the file when the handoff fails.
    static func sendReplies(
        _ input: RepliesInput, stateFile: URL, isAppRunning: Bool, openInApp: (URL, Bool) async throws(CLIError) -> Void
    ) async throws(CLIError) {
        guard isAppRunning else { throw CLIError("Heres isn't running.") }
        let repo = try checkReplies(input, in: try readSnapshot(fileURL: stateFile))
        let folder = ReviewReplies.folder(besides: stateFile)
        let id = try reportingGitErrors { () throws(GitError) in try ReviewReplies(review: input.review, replies: input.replies).write(to: folder) }
        do throws(CLIError) {
            let target = try reportingGitErrors { () throws(GitError) in
                try OpenTarget(folder: URL(fileURLWithPath: repo, isDirectory: true), commit: nil, file: nil, replies: id, background: true)
            }
            try await openInApp(target.url, false)
        } catch let failure {
            do throws(GitError) { try ReviewReplies.discard(id, from: folder) } catch { printError("heres: \(CLIError(error).message)") }
            throw failure
        }
    }

    private static func readNotesInput(_ path: String?, terminalMessage: String) throws(NotesInputError) -> Data {
        guard path != nil || isatty(STDIN_FILENO) == 0 else { throw NotesInputError(message: terminalMessage) }
        let descriptor = path.map { Darwin.open($0, O_RDONLY | O_CLOEXEC) } ?? STDIN_FILENO
        func unreadable() -> NotesInputError {
            NotesInputError(message: "\(path ?? "stdin") can't be read: \(String(cString: strerror(errno)))")
        }
        guard descriptor >= 0 else { throw unreadable() }
        defer { if path != nil { close(descriptor) } }
        guard let data = readFile(descriptor, upTo: notesInputLimit) else { throw unreadable() }
        if data.count > notesInputLimit { throw NotesInputError(message: "the input is over 1 MiB") }
        return data
    }

    /// Reads a descriptor to its end, or to one byte past `limit`; nil when a read fails, with `errno` set.
    static func readFile(_ descriptor: Int32, upTo limit: Int) -> Data? {
        var data = Data(), buffer = [UInt8](repeating: 0, count: 1 << 16)
        while true {
            // one byte past the limit at most, so a longer file is rejected without reading it all
            let count = read(descriptor, &buffer, min(buffer.count, limit + 1 - data.count))
            if count == 0 { return data }
            if count < 0 {
                if errno == EINTR { continue }
                return nil
            }
            data.append(contentsOf: buffer[..<count])
            if data.count > limit { return data }
        }
    }

    private static func target(_ arguments: OpenArguments, background: Bool) async throws(CLIError) -> OpenTarget {
        let repo = try await Repo(arguments.path)
        var hash: CommitHash?
        if let commit = arguments.commit {
            hash = try await repo.resolve(commit)
            if hash == nil { throw CLIError("\(commit) doesn't name a commit in \(repo.client.repo.name).") }
        }
        let file = try repo.file(arguments.file)
        return try reportingGitErrors { () throws(GitError) in
            try OpenTarget(folder: repo.root, commit: hash, file: file, lines: arguments.lines, background: background)
        }
    }

    private static func target(_ arguments: DiffArguments, background: Bool) async throws(CLIError) -> OpenTarget {
        let repo = try await Repo(".")
        let ends = try await resolveEnds(
            arguments.revisions, repoName: repo.client.repo.name, resolve: { (revision) async throws(CLIError) in try await repo.resolve(revision) },
            mergeBases: { (a, b) async throws(CLIError) in try await repo.mergeBases(a, b) }, warn: { printError("heres: \($0)") })
        let file = try repo.file(arguments.file)
        return try reportingGitErrors { () throws(GitError) in
            try OpenTarget(
                folder: repo.root, commit: ends?.head, uncommitted: ends?.head == nil, base: ends?.base, file: file, lines: arguments.lines,
                background: background)
        }
    }

    /// A repo the CLI works in, opened from a folder in it.
    struct Repo {
        let client: GitClient, root: URL, currentDirectory: URL

        init(_ path: String) async throws(CLIError) {
            let currentDirectory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
            let folder = URL(fileURLWithPath: path, isDirectory: true, relativeTo: currentDirectory).absoluteURL
            try await self.init(folder: folder, currentDirectory: currentDirectory)
        }

        /// Opens the repo or history containing an absolute folder; `file` reads relative paths from `currentDirectory`, the folder by default.
        init(folder: URL, currentDirectory: URL? = nil, histories: URL = FolderHistory.folderURL) async throws(CLIError) {
            self.currentDirectory = currentDirectory ?? folder
            let runner = try reportingGitErrors { () throws(GitError) in
                GitRunner(git: try GitLocator.find(), environment: ProcessInfo.processInfo.environment)
            }
            do throws(GitError) { client = try await GitClient.open(folder, runner: runner, histories: histories) } catch { throw CLIError(error) }
            root = URL(fileURLWithPath: realPath(client.repo.root) ?? client.repo.root, isDirectory: true)
        }

        func resolve(_ typed: String) async throws(CLIError) -> CommitHash? {
            let revision = try reportingGitErrors { () throws(GitError) in try Revision(typed) }
            do throws(GitError) { return try await client.resolveCommit(revision) } catch { throw CLIError(error) }
        }

        func mergeBases(_ a: CommitHash, _ b: CommitHash) async throws(CLIError) -> [CommitHash] {
            do throws(GitError) { return try await client.mergeBases(a, b) } catch { throw CLIError(error) }
        }

        func file(_ argument: String?) throws(CLIError) -> RepoPath? {
            try argument.map { (file) throws(CLIError) in try repoPath(file, currentDirectory: currentDirectory, root: root) }
        }
    }

    /// Checks Heres is running, then returns the common dir of the repo or history containing an absolute folder; throws outside both.
    static func reviewCommonDir(folder: URL, isAppRunning: Bool, histories: URL = FolderHistory.folderURL) async throws(CLIError) -> String {
        guard isAppRunning else { throw CLIError("Heres isn't running.") }
        return try await Repo(folder: folder, histories: histories).client.repo.commonDir
    }

    /// The worktree overview of the repo or history containing an absolute folder, as `heres worktrees` prints it within `limit`; throws outside both.
    static func worktrees(in folder: URL, all: Bool, limit: Int, histories: URL = FolderHistory.folderURL) async throws(CLIError) -> String {
        let client = try await Repo(folder: folder, histories: histories).client
        do throws(GitError) {
            return worktreesOutput(try await client.worktreeOverview(full: true), all: all, within: limit)
        } catch {
            throw CLIError(error)
        }
    }

    /// The common dir of the repo or history containing a folder; nil outside both.
    static func commonDir(of folder: URL) async throws(GitError) -> String? {
        try await repo(of: folder)?.commonDir
    }

    /// The top level and common dir of the worktree, or of the folder's history, containing a folder; nil outside both.
    static func repo(of folder: URL, histories: URL = FolderHistory.folderURL) async throws(GitError) -> (root: String, commonDir: String)? {
        let runner = GitRunner(git: try GitLocator.find(), environment: ProcessInfo.processInfo.environment)
        do throws(GitError) {
            let repo = try await GitClient.open(folder, runner: runner, histories: histories).repo
            return (repo.root, repo.commonDir)
        } catch .notARepository, .bareRepository {
            return nil
        }
    }

    static func isAppRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: AppIdentity.bundleID).isEmpty
    }

    static func openInApp(_ url: URL, activates: Bool) async throws(CLIError) {
        let app = try findApp()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activates
        do {
            _ = try await NSWorkspace.shared.open([url], withApplicationAt: app, configuration: configuration)
        } catch {
            throw CLIError("Heres couldn't be opened: \(error.localizedDescription)")
        }
    }

    /// The app the running helper belongs to, at `<app>/Contents/Helpers/heres`, run directly or through a link; nil outside a bundle.
    static func enclosingApp() -> URL? {
        guard let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
        let app = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard Array(executable.pathComponents.suffix(3)) == ["Contents", "Helpers", "heres"], app.pathExtension == "app",
              Bundle(url: app)?.bundleIdentifier == AppIdentity.bundleID
        else { return nil }
        return app
    }

    /// `<app>/Contents/Resources/plugin`; throws when `app` is nil or the folder has no `.claude-plugin/plugin.json`.
    static func pluginFolder(app: URL?) throws(CLIError) -> URL {
        guard let app else { throw CLIError("heres plugin path works only for the heres command inside Heres.app, not one built with swift run.") }
        let folder = app.appendingPathComponent("Contents/Resources/plugin", isDirectory: true)
        let manifest = folder.appendingPathComponent(".claude-plugin/plugin.json", isDirectory: false)
        guard FileManager.default.fileExists(atPath: manifest.path) else { throw CLIError("Heres.app has no Claude Code plugin: \(manifest.path) is missing.") }
        return folder
    }

    private static func findApp() throws(CLIError) -> URL {
        if let app = enclosingApp() { return app }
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

    static func reportingGitErrors<T>(_ body: () throws(GitError) -> T) throws(CLIError) -> T {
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
