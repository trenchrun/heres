import Foundation
import GitCore
import ProcessLookup

/// What the server's tools reach outside the process; tests replace it.
struct MCPEnvironment: Sendable {
    /// The folder tools use without `repo`.
    let defaultFolder: URL
    let stateFile: URL
    let isAppRunning: @Sendable () -> Bool
    let openInApp: @Sendable (_ url: URL, _ activates: Bool) async throws(CLIError) -> Void
    /// How often a wait reports progress: 60 seconds, shorter in tests.
    let progressInterval: Duration
    /// `serverInfo.version`.
    let version: String
    /// The Claude Code process the server runs under.
    var sessionProcess: SessionProcess? = nil
    var isRunning: @Sendable (SessionProcess) -> Bool = { ProcessLookup.isRunning($0) }
    /// The folder of the histories of folders without git.
    var histories: URL = FolderHistory.folderURL
    /// Writes a line to stderr, after `heres mcp: `.
    var log: @Sendable (_ message: String) -> Void = { message in FileHandle.standardError.write(Data("heres mcp: \(message)\n".utf8)) }

    /// `CLAUDE_PROJECT_DIR` when set and not empty, else the working directory; the real state file, running check, handoff and session process.
    static func live(environment: [String: String], currentDirectory: URL) -> MCPEnvironment {
        let project = environment["CLAUDE_PROJECT_DIR"].flatMap { path in
            path.isEmpty ? nil : URL(fileURLWithPath: path, isDirectory: true, relativeTo: currentDirectory).absoluteURL
        }
        let version = CLI.enclosingApp().flatMap { Bundle(url: $0)?.infoDictionary?["CFBundleShortVersionString"] as? String }
        return MCPEnvironment(
            defaultFolder: project ?? currentDirectory, stateFile: SelectionSnapshot.fileURL, isAppRunning: { CLI.isAppRunning() },
            openInApp: { (url, activates) async throws(CLIError) in try await CLI.openInApp(url, activates: activates) }, progressInterval: .seconds(60),
            version: version ?? "dev", sessionProcess: ProcessLookup.sessionProcess())
    }
}

/// A tool as `tools/list` lists it, and what a call runs.
struct MCPTool: Sendable {
    let name: String
    let title: String
    /// The group whose switch lists the tool.
    let group: MCPToolGroup
    let description: String
    /// A JSON Schema object with `"additionalProperties": false`.
    let inputSchema: JSONValue
    let annotations: [String: JSONValue]
    let call: @Sendable (_ arguments: [String: JSONValue], _ context: MCPCallContext) async -> MCPCallOutcome

    /// The tool as `tools/list` lists it.
    var listing: JSONValue {
        .object([
            "name": .string(name), "title": .string(title), "description": .string(description), "inputSchema": inputSchema,
            "annotations": .object(annotations),
        ])
    }
}

/// A tool's settings group.
enum MCPToolGroup: String, CaseIterable, Sendable {
    case places, selection, reviews, worktrees, push

    /// The groups whose switches `settings` leave on.
    static func listed(by settings: AgentSettings) -> Set<MCPToolGroup> {
        Set(allCases.filter { group in
            switch group {
            case .places: settings.mcpPlaceTools
            case .selection: settings.mcpSelectionTools
            case .reviews: settings.mcpReviewTools
            case .worktrees: settings.mcpWorktreeTools
            case .push: settings.mcpPush
            }
        })
    }
}

/// What a running call reaches.
struct MCPCallContext: Sendable {
    let environment: MCPEnvironment
    let client: MCPClient
    /// Sends `notifications/progress` when the request's `_meta.progressToken` was given; does nothing otherwise.
    let progress: @Sendable (_ progress: Double, _ total: Double?, _ message: String?) async -> Void
}

/// A block of a tool's result.
enum MCPContent: Equatable, Sendable {
    /// `{"type": "text", "text": …}`.
    case text(String)
    /// `{"type": "image", "data": <base64>, "mimeType": …}`.
    case image(Data, mimeType: String)
}

/// How a tool call ended.
enum MCPCallOutcome: Equatable {
    /// `{"content": [...]}`, with `"isError": true` when it failed.
    case result(content: [MCPContent], isError: Bool)
    /// Ended on cancellation: no response.
    case cancelled

    /// A result of one text block.
    static func result(text: String, isError: Bool) -> MCPCallOutcome {
        .result(content: [.text(text)], isError: isError)
    }
}

/// A read-only resource as `resources/list` lists it, and what a read returns.
struct MCPResource: Sendable {
    let uri: String
    let name: String
    let title: String
    let description: String
    let mimeType: String
    /// The resource's text; a failure's message is the read's `-32603` error.
    let read: @Sendable (_ environment: MCPEnvironment) async throws(CLIError) -> String

    /// The resource as `resources/list` lists it.
    var listing: JSONValue {
        .object([
            "uri": .string(uri), "name": .string(name), "title": .string(title), "description": .string(description), "mimeType": .string(mimeType),
        ])
    }
}

extension MCPTool {
    /// The tools that open Heres, cite it or keep notes in it.
    static let placeTools = [open, link, showNotes, keepNotes]

    /// The tools that read the user's selection in Heres or wait for a Send.
    static let selectionTools = [readSelection, waitForSelection]

    /// The tools that read reviews sent from Heres and their screenshots, wait for one or reply to its comments.
    static let reviewTools = [readReviews, readScreenshot, waitForReview, replyToReview]

    /// The tools that read the repository's worktree overview.
    static let worktreeTools = [readWorktrees]

    /// Every tool, in the order `tools/list` lists them.
    static let all = placeTools + selectionTools + reviewTools + worktreeTools + [takeSend]

    /// The names of the tools that wait for a Send, which Claude's desktop app ends before the user sends.
    static let waitTools: Set<String> = [waitForSelection.name, waitForReview.name]

    /// The most targets one `link` call takes.
    static let maxLinks = 100

    private static let placeKeys = ["commit", "uncommitted", "base", "mergeBase", "file", "lines", "side"]

    /// Opens Heres on a place, as `heres` and `heres diff` do.
    static let open = MCPTool(
        name: "open", title: "Open in Heres", group: .places,
        description: """
            Opens the repository in Heres on a commit, the uncommitted changes or a range, with a file and lines in its diff when given. Without \
            commit or uncommitted, it opens the repository itself. Call it only when the user asks to see something in Heres: it replaces what \
            the window shows. The place keys are described in the schema.
            """,
        inputSchema: schema(placeProperties(uncommitted: true).merging(["repo": repoProperty, "background": backgroundProperty]) { $1 }),
        annotations: ["readOnlyHint": .bool(false), "destructiveHint": .bool(false), "idempotentHint": .bool(true), "openWorldHint": .bool(false)],
        call: { arguments, context in
            await run { (warn) async throws(CLIError) in
                let fields = InputFields(values: arguments, prefix: "")
                let (folder, background, place) = try decoding { () throws(NotesInputError) in
                    try fields.rejectUnknownKeys(["repo"] + placeKeys + ["background"], of: "open's arguments")
                    return (try fields.string("repo"), try fields.flag("background"), try CLI.decodePlace(fields))
                }
                let repo = try await openRepo(folder, context)
                var resolver = placeResolver(repo, warn: warn)
                let target = try await openTarget(place, in: repo, resolver: &resolver, background: background)
                try await context.environment.openInApp(target.url, !background)
                return "Opened in Heres."
            }
        })

    /// Returns places' `heres://open` URLs, as `heres link` prints them.
    static let link = MCPTool(
        name: "link", title: "Link to Heres", group: .places,
        description: """
            Builds the heres://open URL of each target, without opening anything: a commit, a range, a file or diff lines that Heres opens on. \
            Cite each target as a Markdown link to its URL. Uncommitted changes get no links, since their lines move. A target without commit \
            is the repository itself. The place keys are described in the schema. Returns the URLs one per line, in the targets' order.
            """,
        inputSchema: schema([
            "repo": repoProperty,
            "targets": .object([
                "type": .string("array"), "minItems": .number(1), "maxItems": .number(Double(maxLinks)),
                "description": .string("The places to link, 1 to \(maxLinks)."), "items": schema(placeProperties(uncommitted: false)),
            ]),
        ], required: ["targets"]),
        annotations: ["readOnlyHint": .bool(true), "openWorldHint": .bool(false)],
        call: { arguments, context in
            await run { (warn) async throws(CLIError) in
                let fields = InputFields(values: arguments, prefix: "")
                let (folder, places) = try decoding { () throws(NotesInputError) in
                    try fields.rejectUnknownKeys(["repo", "targets"], of: "link's arguments")
                    return (try fields.string("repo"), try linkTargets(fields))
                }
                let repo = try await openRepo(folder, context)
                var resolver = placeResolver(repo, warn: warn), urls: [String] = []
                for place in places {
                    urls.append(try await openTarget(place, in: repo, resolver: &resolver, background: false).url.absoluteString)
                }
                return urls.joined(separator: "\n")
            }
        })

    /// Shows a note set in Heres, as `heres notes` does.
    static let showNotes = MCPTool(
        name: "show_notes", title: "Show notes in Heres", group: .places,
        description: """
            Shows a set of notes in Heres, on its first note, for the user to step through: a walk through changes, each note on a commit, the \
            uncommitted changes or a range, with a file and lines when given. Call it only when the user asks to be walked through changes in \
            Heres: a new set replaces the one the window shows. The place keys are described in the schema.
            Writing notes: one point per note, in a few sentences, in reading order. Pin notes to lines the diff shows, changed lines and their \
            context; a note on other lines shows at the top of the diff. Notes stay at their line numbers: after editing lines that notes are \
            on, show the set again. Limits: \(NoteSet.maxNotes) notes, \(Note.maxText) characters each, and a \(NoteSet.maxTitle)-character \
            title. Text is a Markdown subset: paragraphs, bulleted or numbered lists one level deep, fenced code blocks, inline code, bold and \
            italic. Headings, quotes, tables and links show as typed, so write no links.
            """,
        inputSchema: schema([
            "repo": repoProperty, "background": backgroundProperty,
            "title": .object(["type": .string("string"), "description": .string("The set's title, one line of up to \(NoteSet.maxTitle) characters.")]),
            "notes": .object([
                "type": .string("array"), "minItems": .number(1), "maxItems": .number(Double(NoteSet.maxNotes)),
                "description": .string("The notes, in reading order."),
                "items": schema(
                    placeProperties(uncommitted: true).merging(["text": string("The note, in the Markdown subset above.")]) { $1 }, required: ["text"]),
            ]),
        ], required: ["notes"]),
        annotations: ["readOnlyHint": .bool(false), "destructiveHint": .bool(false), "idempotentHint": .bool(true), "openWorldHint": .bool(false)],
        call: { arguments, context in
            await run { (warn) async throws(CLIError) in
                let fields = InputFields(values: arguments, prefix: "")
                let (folder, background, input) = try decoding { () throws(NotesInputError) in
                    try fields.rejectUnknownKeys(["repo", "background", "title", "notes"], of: "show_notes' arguments")
                    let set = arguments.filter { $0.key == "title" || $0.key == "notes" }
                    return (try fields.string("repo"), try fields.flag("background"), try CLI.decodeNotes(set))
                }
                let repo = try await openRepo(folder, context)
                let set = try await CLI.resolveNotes(
                    input, repoName: repo.client.repo.name, resolve: { (revision) async throws(CLIError) in try await repo.resolve(revision) },
                    mergeBases: { (a, b) async throws(CLIError) in try await repo.mergeBases(a, b) }, warn: warn)
                try await CLI.handOverNotes(
                    set, repo: repo.root, stateFile: context.environment.stateFile, background: background,
                    openInApp: context.environment.openInApp, warn: warn)
                return "Sent \(set.notes.count) note\(set.notes.count == 1 ? "" : "s") to Heres."
            }
        })

    /// Keeps a set of notes with a commit, as `heres notes --keep` does.
    static let keepNotes = MCPTool(
        name: "keep_notes", title: "Keep notes with a version in Heres", group: .places,
        description: """
            Keeps notes with a commit, which Heres shows with that version for a user who can't run the software: a screenshot of each changed \
            screen or email, an example such as a request and its response or a short conversation, and the results of checks you ran. Call it \
            after committing the task, as the session's instructions ask. Every note is on the same commit. Text is a few plain sentences in \
            the Markdown subset show_notes lists. Limits: \(NoteSet.maxNotes) notes, \(Note.maxText) characters each, and \
            \(VersionNoteSet.maxImages) images. Heres keeps every set and never changes what its window shows.
            """,
        inputSchema: schema([
            "repo": repoProperty,
            "title": .object(["type": .string("string"), "description": .string("The set's title, one line of up to \(NoteSet.maxTitle) characters.")]),
            "notes": .object([
                "type": .string("array"), "minItems": .number(1), "maxItems": .number(Double(NoteSet.maxNotes)),
                "description": .string("The notes, in reading order."),
                "items": schema(
                    placeProperties(uncommitted: false).filter { ["file", "lines", "side"].contains($0.key) }.merging([
                        "commit": string("A revision, such as HEAD, that every note names."), "text": string("The note, in plain words."),
                        "image": string("The absolute path of a PNG or JPEG of up to 10 MiB."),
                    ]) { $1 },
                    required: ["commit", "text"]),
            ]),
        ], required: ["notes"]),
        annotations: ["readOnlyHint": .bool(false), "destructiveHint": .bool(false), "idempotentHint": .bool(false), "openWorldHint": .bool(false)],
        call: { arguments, context in
            await run { (_) async throws(CLIError) in
                let fields = InputFields(values: arguments, prefix: "")
                let (folder, input, images) = try decoding { () throws(NotesInputError) in
                    try fields.rejectUnknownKeys(["repo", "title", "notes"], of: "keep_notes' arguments")
                    let folder = try fields.string("repo")
                    let input = try CLI.decodeNotes(arguments.filter { $0.key == "title" || $0.key == "notes" }, keep: true)
                    return (folder, input, try CLI.readImages(input, currentDirectory: nil))
                }
                let environment = context.environment
                let repo = try await openRepo(folder, context)
                do throws(KeepFailure) {
                    return try await CLI.keepNotes(input, images: images, repo: repo, stateFile: environment.stateFile, now: Date(), warn: environment.log)
                } catch {
                    switch error {
                    case .input(let mistake): throw CLIError(mistake.message)
                    case .other(let failure): throw failure
                    }
                }
            }
        })

    /// Returns the user's selection in Heres, as `heres selection [--all]` prints it.
    static let readSelection = MCPTool(
        name: "read_selection", title: "Read the selection in Heres", group: .selection,
        description: """
            Returns what the user selected in Heres, as JSON. Call it when the user refers to what they see in Heres, such as "this commit" or \
            "these lines". It gives the repository's most recently focused window, or another repository's when none of its windows is open: \
            check its repo before acting. all lists every worktree open in a window, the most recently shown first, for one the user names \
            in another worktree or repository. Each entry has repo, its worktree's top level; commit, a full hash or null; uncommitted, true \
            for the uncommitted changes or a range to the working tree; range, true for a range's combined changes; parent, what is compared \
            with: a hash, "empty" or null; file, the diff's path, and oldPath before a rename, or null; note, the note the user is on, or null; \
            lines, the selected diff lines, each with kind (" ", "-" or "+"), old and new line numbers and text; and truncated, true when lines \
            were left out. For more context, or when truncated, read it with git in repo, such as git diff <parent> <commit> -- <path>.
            """,
        inputSchema: schema(["repo": repoProperty, "all": boolean("true lists every worktree open in a window, the most recently shown first.")]),
        annotations: ["readOnlyHint": .bool(true), "openWorldHint": .bool(false)],
        call: { arguments, context in
            await run { (_) async throws(CLIError) -> String in
                let fields = InputFields(values: arguments, prefix: "")
                let (folder, all) = try decoding { () throws(NotesInputError) in
                    try fields.rejectUnknownKeys(["repo", "all"], of: "read_selection's arguments")
                    return (try fields.string("repo"), try fields.flag("all"))
                }
                return try await selection(in: folder, all: all, context.environment)
            }
        })

    /// Waits for the user's next Send in Heres and returns it, as `heres selection --wait` prints it.
    static let waitForSelection = MCPTool(
        name: "wait_for_selection", title: "Wait for a selection from Heres", group: .selection,
        description: """
            Waits for the next selection the user sends from Heres, and returns the window that sent it, as it was then, as read_selection \
            does. First tell the user to press ⌘↩ (Edit ▸ Send Selection to Agent) when ready. It takes only what is sent after the call starts. \
            On a timeout, ask the user rather than waiting again.
            """,
        inputSchema: schema(["timeout": timeoutProperty]),
        annotations: waitAnnotations,
        call: { arguments, context in
            await wait { () async throws(CLIError) -> String? in
                let fields = InputFields(values: arguments, prefix: "")
                let timeout = try decoding { () throws(NotesInputError) in
                    try fields.rejectUnknownKeys(["timeout"], of: "wait_for_selection's arguments")
                    return try fields.timeout()
                }
                let environment = context.environment
                let settings = try CLI.readSettings(besides: environment.stateFile)
                let window = try await reportingProgress(context, timeout: timeout, "Waiting for the user to press Send in Heres") {
                    () async throws(CLIError) in
                    try await CLI.waitForSend(fileURL: environment.stateFile, timeout: .seconds(timeout), isAppRunning: environment.isAppRunning)
                }
                guard let window else {
                    if Task.isCancelled { return nil }
                    throw CLIError("No selection was sent within \(timeout) seconds.")
                }
                var output = ""
                try CLI.printSnapshot(SelectionSnapshot(windows: [window]), within: settings.sizeLimit, to: &output)
                return String(output.dropLast())
            }
        })

    /// Returns the reviews sent from Heres for the repository and takes their Sends, as `heres review [--all]` does.
    static let readReviews = MCPTool(
        name: "read_reviews", title: "Read reviews from Heres", group: .reviews,
        description: """
            Returns the reviews the user sent from Heres for the repository, as JSON: each worktree's review, the most recently shown first, \
            with its comments still without a reply; all adds the replied ones. Call it when the user asks you to check their Heres comments, or \
            refers to their review in Heres. Without repo, in a session whose folder isn't in a repository, it reads the repository of the most \
            recently used Heres window with such comments. It takes each returned review's latest Send, so that Send doesn't arrive again with \
            a prompt. Each review has repo, review (its id) and \
            comments, each with number, from 1; commit, uncommitted and base, what it is on; file, relative to the top level; lines, with side, \
            start and end, absent on a whole-file comment; diffLines, the lines commented on as the user saw them, absent to fit the size limit \
            or when the user turned quoted lines off; quote, the text the user selected or pinned in a rendered view, to find by its words; \
            side, old or new, the version they saw; page, the website address, without file when the site's server built it; element, the pinned \
            or selected element, with path, a CSS selector, and html, its start, absent as diffLines are; sheet and range, cells in A1 notation \
            on side, and values, their texts as shown, absent as diffLines are; setting, a path of keys and list positions from 0; cell and cellId, a notebook \
            cell's number from 1 and its id; paragraph, a Word paragraph's number; pdfPage and slide, a PDF page's and a slide's number; \
            screenshot, the path of a PNG of what they saw, to look at before fixing: read the file, or call read_screenshot; picture, a \
            picture the user added, such as a phone screenshot, with path, a PNG, and rect, the area they marked in its pixels, outlined in red \
            on it: look at it as at screenshot; text, in Markdown; and reply, with text and addressed, once given.
            """,
        inputSchema: schema([
            "repo": repoProperty,
            "all": boolean("true lists every sent comment, with its reply; one with session went to that Claude cloud session, which makes its change."),
        ]),
        annotations: ["readOnlyHint": .bool(false), "destructiveHint": .bool(false), "openWorldHint": .bool(false)],
        call: { arguments, context in
            await run { (_) async throws(CLIError) -> String in
                let fields = InputFields(values: arguments, prefix: "")
                let (folder, all) = try decoding { () throws(NotesInputError) in
                    try fields.rejectUnknownKeys(["repo", "all"], of: "read_reviews' arguments")
                    return (try fields.string("repo"), try fields.flag("all"))
                }
                let environment = context.environment
                let settings = try CLI.readSettings(besides: environment.stateFile)
                let named = try await reviewCommonDir(folder, context)
                let snapshot = try CLI.readSnapshot(fileURL: environment.stateFile)
                let commonDir = named ?? CLI.recentReviewCommonDir(in: snapshot, comments: all ? \.comments : \.unrepliedComments)
                let entries = commonDir.map { CLI.reviews(in: snapshot, commonDir: $0, comments: all ? \.comments : \.unrepliedComments) } ?? []
                let instructions = CLI.reviewInstructions(commonDir: commonDir, besides: environment.stateFile) { environment.log($0.message) }
                let text = try CLI.reviewsJSON(entries, instructions: instructions, within: settings.sizeLimit, quotingLines: settings.quotedLines)
                try CLI.takeReviewSends(entries, folder: SelectionSnapshot.deliveredFolder(besides: environment.stateFile))
                return text
            }
        })

    /// Returns a review comment's screenshot, or the picture the user added, as a JPEG image, for agents that can't read Heres' screenshots folder.
    static let readScreenshot = MCPTool(
        name: "read_screenshot", title: "Read a screenshot from Heres", group: .reviews,
        description: """
            Returns what the user saw when they wrote a review comment: its screenshot, or with picture, the picture they added, as a JPEG \
            image. Call it for each comment with a screenshot or a picture when you can't read its file, before fixing that comment.
            """,
        inputSchema: schema([
            "review": string("The review's id, as read_reviews or wait_for_review returns it."),
            "comment": .object(["type": .string("integer"), "minimum": .number(1), "description": .string("The comment's number.")]),
            "picture": boolean("true returns the picture the user added instead of the screenshot."),
        ], required: ["review", "comment"]),
        annotations: ["readOnlyHint": .bool(true), "destructiveHint": .bool(false), "openWorldHint": .bool(false)],
        call: { arguments, context in
            await runBlocks { (_) async throws(CLIError) -> [MCPContent] in
                let fields = InputFields(values: arguments, prefix: "")
                let (review, comment, picture) = try decoding { () throws(NotesInputError) in
                    try fields.rejectUnknownKeys(["review", "comment", "picture"], of: "read_screenshot's arguments")
                    guard let raw = try fields.string("review") else { throw fields.mistake("review", "is missing") }
                    guard let review = UUID(uuidString: raw) else { throw fields.mistake("review", "expected a UUID") }
                    guard fields.isPresent("comment") else { throw fields.mistake("comment", "is missing") }
                    guard case .number(let number) = fields.values["comment"], let comment = Int(exactly: number), comment >= 1 else {
                        throw fields.mistake("comment", "expected a whole number from 1")
                    }
                    return (review, comment, try fields.flag("picture"))
                }
                let environment = context.environment
                let jpeg = try CLI.screenshotJPEG(
                    review: review, comment: comment, picture: picture, stateFile: environment.stateFile, isAppRunning: environment.isAppRunning())
                return [.text("Comment \(comment)'s \(picture ? "picture" : "screenshot"):"), .image(jpeg, mimeType: "image/jpeg")]
            }
        })

    /// Waits for the user's next Send Review in Heres for the repository and returns it, as `heres review --wait` prints it.
    static let waitForReview = MCPTool(
        name: "wait_for_review", title: "Wait for a review from Heres", group: .reviews,
        description: """
            Waits for the next review the user sends from Heres for the repository, and returns it as read_reviews does, with the comments that \
            Send carried. First tell the user to press ⇧⌘↩ (Edit ▸ Send Review to Agent) when ready. It takes only what is sent after the call \
            starts. On a timeout, ask the user rather than waiting again.
            """,
        inputSchema: schema(["repo": repoProperty, "timeout": timeoutProperty]),
        annotations: waitAnnotations,
        call: { arguments, context in
            await wait { () async throws(CLIError) -> String? in
                let fields = InputFields(values: arguments, prefix: "")
                let (folder, timeout) = try decoding { () throws(NotesInputError) in
                    try fields.rejectUnknownKeys(["repo", "timeout"], of: "wait_for_review's arguments")
                    return (try fields.string("repo"), try fields.timeout())
                }
                let environment = context.environment
                let settings = try CLI.readSettings(besides: environment.stateFile)
                let commonDir = try await reviewCommonDir(folder, context)
                let entry = try await reportingProgress(context, timeout: timeout, "Waiting for the user to press Send Review in Heres") {
                    () async throws(CLIError) in
                    try await CLI.waitForReview(
                        fileURL: environment.stateFile, commonDir: commonDir, timeout: .seconds(timeout), isAppRunning: environment.isAppRunning)
                }
                guard let entry else {
                    if Task.isCancelled { return nil }
                    throw CLIError("No review was sent within \(timeout) seconds.")
                }
                let instructions = CLI.reviewInstructions(commonDir: commonDir ?? entry.commonDir, besides: environment.stateFile) {
                    environment.log($0.message)
                }
                return try CLI.reviewsJSON([entry], instructions: instructions, within: settings.sizeLimit, quotingLines: settings.quotedLines)
            }
        })

    /// Shows replies on a review's comments in Heres, as `heres review reply` does.
    static let replyToReview = MCPTool(
        name: "reply_to_review", title: "Reply to a review in Heres", group: .reviews,
        description: """
            Shows replies on a review's comments in Heres, without bringing it to the front. Reply to each comment as soon as it is done, so the \
            user sees your progress. addressed is true when the code changed as the comment asks, and false with the answer in text, for a \
            question, a disagreement or a change not made. text is one short paragraph in the notes' Markdown subset, without links or headings. \
            A later reply to a comment replaces the earlier one. An error saying the review isn't open in Heres means the user closed it: tell \
            them rather than retrying.
            """,
        inputSchema: schema([
            "review": string("The review's id, as read_reviews or wait_for_review returns it."),
            "replies": .object([
                "type": .string("array"), "minItems": .number(1), "maxItems": .number(Double(ReviewReplies.maxReplies)),
                "description": .string("The replies, each to a different comment of the review."),
                "items": schema([
                    "comment": .object(["type": .string("integer"), "minimum": .number(1), "description": .string("The comment's number.")]),
                    "text": string("The reply, one short paragraph of up to \(Note.maxText) characters."),
                    "addressed": boolean("true when the code changed as the comment asks; false with the answer in text."),
                ], required: ["comment", "text", "addressed"]),
            ]),
        ], required: ["review", "replies"]),
        annotations: ["readOnlyHint": .bool(false), "destructiveHint": .bool(false), "idempotentHint": .bool(true), "openWorldHint": .bool(false)],
        call: { arguments, context in
            await run { (_) async throws(CLIError) -> String in
                let input = try decoding { () throws(NotesInputError) in try CLI.decodeReplies(arguments) }
                let environment = context.environment
                try await CLI.sendReplies(input, stateFile: environment.stateFile, isAppRunning: environment.isAppRunning(), openInApp: environment.openInApp)
                return "Sent \(input.replies.count) repl\(input.replies.count == 1 ? "y" : "ies") to Heres."
            }
        })

    /// Returns the repository's worktree overview, as `heres worktrees [--all]` prints it.
    static let readWorktrees = MCPTool(
        name: "read_worktrees", title: "Read worktrees from Heres", group: .worktrees,
        description: """
            Returns the repository's worktrees as JSON, whether or not Heres is running. Call it when the user asks what their worktrees \
            hold, which overlap or which can be removed. base is the branch they're compared with: origin/HEAD's target, else main, else master. Each \
            worktree has path, branch, ahead and behind the base, files changed since the merge base, uncommitted, lastActivity and merged, \
            squash merges included; locked, prunable (its folder is gone), overlaps (other worktrees changing the same files) and hints show \
            when present. Hints are commands that clean a worktree up: run one only when the user asks. all adds head, the merge base, the \
            merging commit, the description, upstreamGone and every path. To fit the size limit, path lists are shortened first, counted in \
            pathCount or more, then the last worktrees are left out, counted in omitted.
            """,
        inputSchema: schema(["repo": repoProperty, "all": boolean("true adds every field and every changed path.")]),
        annotations: ["readOnlyHint": .bool(true), "openWorldHint": .bool(false)],
        call: { arguments, context in
            await run { (_) async throws(CLIError) -> String in
                let fields = InputFields(values: arguments, prefix: "")
                let (folder, all) = try decoding { () throws(NotesInputError) in
                    try fields.rejectUnknownKeys(["repo", "all"], of: "read_worktrees' arguments")
                    return (try fields.string("repo"), try fields.flag("all"))
                }
                let environment = context.environment
                let settings = try CLI.readSettings(besides: environment.stateFile)
                return try await CLI.worktrees(in: folderURL(folder, environment), all: all, limit: settings.sizeLimit)
            }
        })

    /// Takes the Send or Send Review a channel notice names and returns it, as the CLI's waits print it.
    static let takeSend = MCPTool(
        name: "take_send", title: "Take a Send from Heres", group: .push,
        description: """
            Takes the selection or review the user sent from Heres that a Heres channel notice names, and returns it: a selection as \
            wait_for_selection does, a review as wait_for_review does, with the comments that Send carried. Call it with the id the notice \
            gives as soon as the notice arrives, then act on what it returns as if it came with the user's prompt. When it says the Send was \
            already taken, do nothing more.
            """,
        inputSchema: schema(["id": string("The Send's id, as the channel notice gives it.")], required: ["id"]),
        annotations: ["readOnlyHint": .bool(false), "destructiveHint": .bool(false), "openWorldHint": .bool(false)],
        call: { arguments, context in
            await run { (_) async throws(CLIError) -> String in
                let fields = InputFields(values: arguments, prefix: "")
                let id = try decoding { () throws(NotesInputError) in
                    try fields.rejectUnknownKeys(["id"], of: "take_send's arguments")
                    guard let raw = try fields.string("id") else { throw fields.mistake("id", "is missing") }
                    guard let id = UUID(uuidString: raw) else { throw fields.mistake("id", "expected a UUID") }
                    return id
                }
                let environment = context.environment
                guard environment.isAppRunning() else { throw CLIError("Heres isn't running.") }
                let settings = try CLI.readSettings(besides: environment.stateFile)
                guard let text = try sentText(id, in: CLI.readSnapshot(fileURL: environment.stateFile), settings: settings, environment) else {
                    throw CLIError("The Send \(id.uuidString) isn't in Heres any more: its window sent again or closed, or Heres quit.")
                }
                guard try CLI.takeSend(id, folder: SelectionSnapshot.deliveredFolder(besides: environment.stateFile)) else {
                    return "Another session, a wait or a prompt already took this Send; there is nothing to do."
                }
                return text
            }
        })

    fileprivate static func selection(in folder: String?, all: Bool, _ environment: MCPEnvironment) async throws(CLIError) -> String {
        let settings = try CLI.readSettings(besides: environment.stateFile)
        let folder = folderURL(folder, environment)
        var output = ""
        try await CLI.printSelection(
            fileURL: environment.stateFile, isAppRunning: environment.isAppRunning(), all: all, limit: settings.sizeLimit,
            commonDir: { () async throws(CLIError) in
                do throws(GitError) { return try await CLI.commonDir(of: folder) } catch { throw CLIError(error) }
            }, to: &output)
        return String(output.dropLast())
    }

    private static func sentText(
        _ id: UUID, in snapshot: SelectionSnapshot, settings: AgentSettings, _ environment: MCPEnvironment
    ) throws(CLIError) -> String? {
        for window in snapshot.windows {
            if let sent = window.sent, sent.id == id {
                var output = ""
                let snapshot = SelectionSnapshot(windows: [WindowSelection(repo: window.repo, report: sent.report)])
                try CLI.printSnapshot(snapshot, within: settings.sizeLimit, to: &output)
                return String(output.dropLast())
            }
            if let review = window.review, let sent = review.sent, sent.id == id {
                let entry = ReviewEntry(repo: window.repo, commonDir: window.commonDir, review: review.id, sentID: sent.id, comments: review.sentComments)
                let instructions = CLI.reviewInstructions(commonDir: window.commonDir, besides: environment.stateFile) { environment.log($0.message) }
                return try CLI.reviewsJSON([entry], instructions: instructions, within: settings.sizeLimit, quotingLines: settings.quotedLines)
            }
        }
        return nil
    }

    private static func linkTargets(_ fields: InputFields) throws(NotesInputError) -> [PlaceInput] {
        guard fields.isPresent("targets") else { throw fields.mistake("targets", "is missing") }
        guard case .array(let items) = fields.values["targets"] else { throw fields.mistake("targets", "expected an array of places") }
        guard (1...maxLinks).contains(items.count) else { throw fields.mistake("targets", "expected 1 to \(maxLinks) targets, not \(items.count)") }
        var places: [PlaceInput] = []
        for (index, item) in items.enumerated() {
            guard case .object(let values) = item else { throw NotesInputError(message: "targets[\(index)]: expected an object") }
            let target = InputFields(values: values, prefix: "targets[\(index)].")
            if target.isPresent("uncommitted") { throw target.mistake(nil, "uncommitted changes get no links, since their lines move") }
            try target.rejectUnknownKeys(placeKeys.filter { $0 != "uncommitted" }, of: "a target")
            places.append(try CLI.decodePlace(target))
        }
        return places
    }

    private static func run(_ body: @escaping @Sendable (_ warn: @escaping (String) -> Void) async throws(CLIError) -> String) async -> MCPCallOutcome {
        await runBlocks { (warn) async throws(CLIError) -> [MCPContent] in [.text(try await body(warn))] }
    }

    // a place tool is short, so it runs apart from the call's cancellation and finishes, as at the end of input;
    // warnings follow the first text, on their own lines, whether the call failed or not
    private static func runBlocks(
        _ body: @escaping @Sendable (_ warn: @escaping (String) -> Void) async throws(CLIError) -> [MCPContent]
    ) async -> MCPCallOutcome {
        await Task {
            var warnings: [String] = []
            do throws(CLIError) {
                var content = try await body { warnings.append($0) }
                if !warnings.isEmpty, case .text(let text)? = content.first { content[0] = .text(([text] + warnings).joined(separator: "\n")) }
                return .result(content: content, isError: false)
            } catch {
                return .result(text: ([error.message] + warnings).joined(separator: "\n"), isError: true)
            }
        }.value
    }

    // a wait runs in the call's task, so cancellation reaches it; it ends without a response once cancelled, unless it took a Send
    private static func wait(_ body: () async throws(CLIError) -> String?) async -> MCPCallOutcome {
        do throws(CLIError) {
            guard let text = try await body() else { return .cancelled }
            return .result(text: text, isError: false)
        } catch {
            return Task.isCancelled ? .cancelled : .result(text: error.message, isError: true)
        }
    }

    private static func reportingProgress<T>(
        _ context: MCPCallContext, timeout: Int, _ message: String, _ body: () async throws(CLIError) -> T
    ) async throws(CLIError) -> T {
        let interval = context.environment.progressInterval
        let reporter = Task {
            for tick in 1... {
                do { try await Task.sleep(for: interval) } catch { return }
                let waited = (interval * tick).components
                await context.progress(Double(waited.seconds) + Double(waited.attoseconds) / 1e18, Double(timeout), message)
            }
        }
        defer { reporter.cancel() }
        return try await body()
    }

    private static func decoding<T>(_ body: () throws(NotesInputError) -> T) throws(CLIError) -> T {
        do throws(NotesInputError) { return try body() } catch { throw CLIError(error.message) }
    }

    private static func folderURL(_ folder: String?, _ environment: MCPEnvironment) -> URL {
        let base = environment.defaultFolder
        return folder.map { URL(fileURLWithPath: $0, isDirectory: true, relativeTo: base).absoluteURL } ?? base
    }

    private static func openRepo(_ folder: String?, _ context: MCPCallContext) async throws(CLIError) -> CLI.Repo {
        try await CLI.Repo(folder: folderURL(folder, context.environment), histories: context.environment.histories)
    }

    // repo's common dir, else the default folder's unless Claude's desktop app calls; nil when neither names one; first checks Heres runs
    private static func reviewCommonDir(_ folder: String?, _ context: MCPCallContext) async throws(CLIError) -> String? {
        let environment = context.environment
        if folder != nil { return try await CLI.reviewCommonDir(folder: folderURL(folder, environment), isAppRunning: environment.isAppRunning()) }
        guard environment.isAppRunning() else { throw CLIError("Heres isn't running.") }
        guard context.client != .claudeDesktop else { return nil }
        do throws(GitError) { return try await CLI.commonDir(of: environment.defaultFolder) } catch { throw CLIError(error) }
    }

    private static func placeResolver(_ repo: CLI.Repo, warn: @escaping (String) -> Void) -> PlaceResolver {
        PlaceResolver(
            repoName: repo.client.repo.name, resolve: { (revision) async throws(CLIError) in try await repo.resolve(revision) },
            mergeBases: { (a, b) async throws(CLIError) in try await repo.mergeBases(a, b) }, warn: warn)
    }

    private static func openTarget(
        _ input: PlaceInput, in repo: CLI.Repo, resolver: inout PlaceResolver, background: Bool
    ) async throws(CLIError) -> OpenTarget {
        let (commit, uncommitted, base) = try await resolver.resolve(input.place)
        return try CLI.reportingGitErrors { () throws(GitError) in
            try OpenTarget(
                folder: repo.root, commit: commit, uncommitted: uncommitted, base: base, file: input.file, lines: input.lines, background: background)
        }
    }

    private static func schema(_ properties: [String: JSONValue], required: [String] = []) -> JSONValue {
        var schema: [String: JSONValue] = ["type": .string("object"), "properties": .object(properties), "additionalProperties": .bool(false)]
        if !required.isEmpty { schema["required"] = .array(required.map(JSONValue.string)) }
        return .object(schema)
    }

    private static func placeProperties(uncommitted: Bool) -> [String: JSONValue] {
        var properties: [String: JSONValue] = [
            "commit": string("A revision, such as HEAD~2, a tag or a short hash: that commit compared with its first parent, or a range's head with base."),
            "base": string("Makes the place a range: commit, or the working tree, compared with this revision, as `git diff <base> [<commit>]` compares."),
            "mergeBase": .object([
                "type": .string("boolean"), "const": .bool(true),
                "description": .string(
                    "true compares with the merge base of base and commit, or of base and HEAD, as `git diff --merge-base` does. Requires base."),
            ]),
            "file": string("A file the place changes, relative to the repository's top level, as git prints it. Requires commit or uncommitted."),
            "lines": string("Lines in the file's diff, <n>[-<m>], such as 40 or 40-58. Requires file."),
            "side": .object([
                "type": .string("string"), "enum": .array([.string("old"), .string("new")]),
                "description": .string(
                    "Numbers lines in the commit or working tree (new, the default) or in what it is compared with (old). Requires lines."),
            ]),
        ]
        if uncommitted {
            properties["uncommitted"] = .object([
                "type": .string("boolean"), "const": .bool(true),
                "description": .string("true is the uncommitted changes, compared with HEAD, or the working tree compared with base. Not with commit."),
            ])
        }
        return properties
    }

    private static let repoProperty = string("A folder in the repository, absolute or relative to the session's project folder, which is the default.")

    private static let backgroundProperty = boolean("true updates Heres without bringing it to the front.")

    private static let timeoutProperty = JSONValue.object([
        "type": .string("integer"), "minimum": .number(1), "maximum": .number(3600), "default": .number(600),
        "description": .string("Seconds to wait before giving up, 1 to 3600; 600 by default."),
    ])

    private static let waitAnnotations: [String: JSONValue] = ["readOnlyHint": .bool(false), "destructiveHint": .bool(false), "openWorldHint": .bool(false)]

    private static func string(_ description: String) -> JSONValue {
        .object(["type": .string("string"), "description": .string(description)])
    }

    private static func boolean(_ description: String) -> JSONValue {
        .object(["type": .string("boolean"), "description": .string(description)])
    }
}

extension CLI {
    /// The instructions for the groups listed, with links unprompted or on request, the session instructions second, and the wait tools only with `waits`.
    static func mcpInstructions(groups: Set<MCPToolGroup>, links: Bool, sessionInstructions: [String] = [], waits: Bool = true) -> String {
        let waitForSelectionLine = "- When the user will pick something in Heres, tell them to press ⌘↩ to send a selection, then call `wait_for_selection`."
        func part(_ group: MCPToolGroup) -> String {
            switch group {
            case .places:
                """
                - \(links ? "Whenever you point the user at" : "When the user asks for Heres and you point them at") a commit, a range of commits, a \
                file or diff lines, cite it as a Markdown link to the URL `link` returns, such as [a1b2c3d](heres://open?…). Uncommitted lines get \
                no links: cite them as plain text, such as `src/app.js:40-58`.
                - Call `open` or `show_notes` only when the user asks to see something, or to be walked through changes, in Heres. Never call them \
                unprompted, even in the background: they replace what the window shows.
                """
            case .selection:
                """
                - When the user refers to what they're looking at in Heres, such as "this commit" or "these lines", call `read_selection`. When they \
                name another repository, pass a folder in it as `repo`, or call it with `all`.
                """ + (waits ? "\n" + waitForSelectionLine : "")
            case .reviews:
                "- When the user asks you to check their Heres comments, call `read_reviews`. "
                    + (waits ? "When they will review in Heres, tell them to press ⇧⌘↩ to send a review, then call `wait_for_review`. " : "")
                    + """
                    Fix what each comment asks and reply with `reply_to_review` as each is done. Find working-tree lines by `diffLines`' text: \
                    numbers are as of the comment. Find rendered comments by `quote`, file-view ones also by `sheet`, `range`, `setting`, \
                    `cell`, `paragraph`, `pdfPage` or `slide`, and look at each `screenshot` and `picture`: read the file, or call \
                    `read_screenshot`. Don't commit work under review unless asked.
                    """
            case .worktrees:
                """
                - When the user asks what their worktrees hold, which overlap or which can be removed, call `read_worktrees`, and run its hints, \
                cleanup commands, only when the user asks.
                """
            case .push:
                """
                - In Claude Code, Heres can push a notice into the session when the user presses Send or Send Review: a <channel> message from \
                this server. Call `take_send` with its id first. If it says the Send was taken, do nothing more. Otherwise act on it: a selection as \
                the one the user means, a review by fixing and replying.
                """
            }
        }
        let opening = "Heres is a Git client for macOS: a commit graph, each commit's changed files and their diffs."
        return ([opening] + sessionInstructions + MCPToolGroup.allCases.filter(groups.contains).map(part)).joined(separator: "\n")
    }
}

extension MCPResource {
    /// The selection `read_selection` returns without arguments, for a prompt to @-mention.
    static let selection = MCPResource(
        uri: "heres://selection", name: "selection", title: "Selection in Heres",
        description: """
            What the user selected in Heres, as read_selection returns it: the session's repository's most recently focused window, or another \
            repository's when none of its windows is open.
            """,
        mimeType: "application/json", read: { (environment) async throws(CLIError) in try await MCPTool.selection(in: nil, all: false, environment) })
}

extension InputFields {
    fileprivate func flag(_ key: String) throws(NotesInputError) -> Bool {
        guard isPresent(key) else { return false }
        guard case .bool(let flag) = values[key] else { throw mistake(key, "expected true or false") }
        return flag
    }

    fileprivate func timeout() throws(NotesInputError) -> Int {
        guard isPresent("timeout") else { return 600 }
        guard case .number(let raw) = values["timeout"], let seconds = Int(exactly: raw), (1...3600).contains(seconds) else {
            throw mistake("timeout", "expected whole seconds from 1 to 3600")
        }
        return seconds
    }
}
