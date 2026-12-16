import Foundation
import GitCore
import ProcessLookup

/// One Claude Code hook event `heres hook` takes.
struct HookEvent: Equatable {
    enum Kind: Equatable {
        case sessionStart(source: String), userPromptSubmit(prompt: String), preToolUse(tool: String), permissionRequest
        case postToolUse, postToolUseFailure, notification(type: String), stop, sessionEnd
    }
    let kind: Kind
    let session: String
    let cwd: URL
    /// A subagent's `agent_id`; nil in the main conversation.
    let agentID: String?
}

/// The hook's stdout, and a recording failure it reports beside a delivery.
struct HookResult: Equatable {
    let output: String?
    let recordingFailure: CLIError?
    /// The modes file's failure, when a review was delivered without its instructions.
    var modesFailure: CLIError? = nil
}

extension CLI {
    /// How long a Send waits for a prompt to take it.
    static let sendLifetime: TimeInterval = 30 * 60
    /// The Claude Code hook events `heres hook` takes; the plugin registers all but `PermissionRequest`, which hand-added hooks may still run on.
    static let hookEvents = [
        "SessionStart", "UserPromptSubmit", "PreToolUse", "PermissionRequest", "PostToolUse", "PostToolUseFailure", "Notification", "Stop", "SessionEnd",
    ]
    // how old a record's last event may get before an event that changes nothing else is written
    private static let statusRefresh: TimeInterval = 60
    private static let maxTask = 200

    private static let hookIntroduction =
        "The user sent this selection from Heres, their Git client, with their prompt, in `heres selection`'s JSON format:"
    private static let reviewIntroduction = "The user sent this review from Heres, their Git client, with their prompt. "
        + "Fix what each comment asks, as the heres skill describes. In `heres review`'s JSON format:"

    /// Records the event, then for `UserPromptSubmit` delivers the Sends `takesSend` routes to the session, and at a session's start its instructions.
    static func hookOutput(
        input: Data, fileURL: URL, isAppRunning: Bool, now: Date, settings: AgentSettings = .defaults, environment: [String: String] = [:],
        process: SessionProcess? = nil, isRunning: (SessionProcess) -> Bool = ProcessLookup.isRunning,
        repo: (URL) async throws(GitError) -> (root: String, commonDir: String)?
    ) async throws(CLIError) -> HookResult {
        let event = try hookEvent(input)
        var record: AgentSession?, recordingFailure: CLIError?
        do throws(CLIError) {
            record = try await recordStatus(
                event, folder: AgentSession.folder(besides: fileURL), settings: settings, now: now, environment: environment, process: process, repo: repo)
        } catch {
            recordingFailure = error
        }
        let delivery: (output: String?, modesFailure: CLIError?)
        switch event.kind {
        case .userPromptSubmit:
            delivery = try await sendsContext(
                folder: event.cwd, record: record, fileURL: fileURL, isAppRunning: isAppRunning, now: now, settings: settings, isRunning: isRunning,
                repo: repo)
        // a resumed or forked session's transcript already holds the instruction
        case .sessionStart(let source) where ["startup", "clear", "compact"].contains(source):
            delivery = try await sessionStartContext(folder: event.cwd, record: record, fileURL: fileURL, repo: repo)
        default:
            delivery = (nil, nil)
        }
        return HookResult(output: delivery.output, recordingFailure: recordingFailure, modesFailure: delivery.modesFailure)
    }

    /// Whether a session working in `own` (nil without a record) takes a Send from a page of `page`, given the worktrees live sessions work in.
    static func takesSend(fromPage page: String, own: String?, liveWorktrees: Set<RepoKey>) -> Bool {
        guard let own else { return true }
        let worktree = RepoKey(root: page)
        return worktree == RepoKey(root: own) || !liveWorktrees.contains(worktree)
    }

    private static func sessionStartContext(
        folder: URL, record: AgentSession?, fileURL: URL, repo: (URL) async throws(GitError) -> (root: String, commonDir: String)?
    ) async throws(CLIError) -> (output: String?, modesFailure: CLIError?) {
        let commonDir: String?
        if let record {
            commonDir = record.commonDir
        } else {
            do throws(GitError) { commonDir = try await repo(folder)?.commonDir } catch { throw CLIError(error) }
        }
        var modesFailure: CLIError?
        let instruction = sessionInstruction(commonDir: commonDir, besides: fileURL) { modesFailure = $0 }
        return (try instruction.map { context throws(CLIError) in try hookJSON(event: "SessionStart", context: context) }, modesFailure)
    }

    // the context the prompt gets for the pending Sends routed to the session, its common dir from the record or else from `repo`,
    // and the modes file's failure when a review goes without its instructions
    private static func sendsContext(
        folder: URL, record: AgentSession?, fileURL: URL, isAppRunning: Bool, now: Date, settings: AgentSettings, isRunning: (SessionProcess) -> Bool,
        repo: (URL) async throws(GitError) -> (root: String, commonDir: String)?
    ) async throws(CLIError) -> (output: String?, modesFailure: CLIError?) {
        let none: (output: String?, modesFailure: CLIError?) = (nil, nil)
        guard settings.promptHook, isAppRunning else { return none }
        let delivered = SelectionSnapshot.deliveredFolder(besides: fileURL)
        func isPending(_ id: UUID, at: Date) -> Bool {
            now.timeIntervalSince(at) <= sendLifetime && !FileManager.default.fileExists(atPath: deliveredMarker(id, folder: delivered).path)
        }
        let pending = try readSnapshot(fileURL: fileURL).windows.filter { window in
            window.sent.map { isPending($0.id, at: $0.at) } == true || window.review?.sent.map { isPending($0.id, at: $0.at) } == true
        }
        guard !pending.isEmpty else { return none }

        let sessionDir: String?
        if let record {
            sessionDir = record.commonDir
        } else {
            do throws(GitError) { sessionDir = try await repo(folder)?.commonDir } catch { throw CLIError(error) }
        }
        guard let sessionDir else { return none }
        let session = RepoKey(root: sessionDir)
        let ofSession = pending.filter { window in window.commonDir.map(RepoKey.init(root:)) == session }
        guard !ofSession.isEmpty else { return none }
        // without a record, as with Agent status off, the session takes Sends from every worktree
        let live = record == nil ? [] : liveWorktrees(of: session, folder: AgentSession.folder(besides: fileURL), now: now, isRunning: isRunning)
        var sends: [WindowSelection] = [], reviews: [ReviewEntry] = []
        for window in ofSession where takesSend(fromPage: window.repo, own: record?.worktree, liveWorktrees: live) {
            if let sent = window.sent, isPending(sent.id, at: sent.at), try takeSend(sent.id, folder: delivered) {
                sends.append(WindowSelection(repo: window.repo, report: sent.report))
            }
            if let review = window.review, let sent = review.sent, isPending(sent.id, at: sent.at), try takeSend(sent.id, folder: delivered) {
                reviews.append(ReviewEntry(repo: window.repo, commonDir: window.commonDir, review: review.id, sentID: sent.id, comments: review.sentComments))
            }
        }
        guard !sends.isEmpty || !reviews.isEmpty else { return none }

        var modesFailure: CLIError?
        let instructions = reviews.isEmpty ? nil : reviewInstructions(commonDir: sessionDir, besides: fileURL) { modesFailure = $0 }
        let context = try hookContext(
            reviews: reviews, instructions: instructions, sends: sends, limit: min(AgentCosts.hookLimit, settings.sizeLimit),
            quotingLines: settings.quotedLines)
        return (try hookJSON(event: "UserPromptSubmit", context: context), modesFailure)
    }

    private static func hookJSON(event: String, context: String) throws(CLIError) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        do {
            return String(decoding: try encoder.encode(HookOutput(hookSpecificOutput: .init(hookEventName: event, additionalContext: context))), as: UTF8.self)
        } catch {
            throw CLIError("The hook's output couldn't be written as JSON: \(error.localizedDescription)")
        }
    }

    // the worktrees of the repository with `commonDir` that live sessions work in; unreadable records are left out
    private static func liveWorktrees(of commonDir: RepoKey, folder: URL, now: Date, isRunning: (SessionProcess) -> Bool) -> Set<RepoKey> {
        Set(AgentSession.readAll(in: folder).sessions
            .filter { session in RepoKey(root: session.commonDir) == commonDir && session.isLive(now: now, isRunning: isRunning) }
            .map { RepoKey(root: $0.worktree) })
    }

    /// Parses Claude Code's hook input; throws naming the field at fault.
    static func hookEvent(_ input: Data) throws(CLIError) -> HookEvent {
        func invalid(_ problem: String) -> CLIError {
            CLIError("heres hook expects Claude Code's hook input on stdin: \(problem)")
        }
        guard let fields = try? JSONDecoder().decode([String: JSONValue].self, from: input) else { throw invalid("the input isn't a JSON object") }
        func string(_ key: String) throws(CLIError) -> String {
            switch fields[key] {
            case .string(let value): return value
            case nil: throw invalid("\(key) is missing")
            default: throw invalid("\(key) isn't a string")
            }
        }
        let name = try string("hook_event_name")
        guard hookEvents.contains(name) else {
            throw invalid("hook_event_name is \"\(name)\", expected one of \(hookEvents.joined(separator: ", "))")
        }
        let session = try string("session_id")
        guard AgentSession.isValidID(session) else { throw invalid("session_id \"\(session)\" isn't 1 to 100 letters, digits, - and _") }
        let cwd = try string("cwd")
        guard cwd.hasPrefix("/") else { throw invalid("cwd \"\(cwd)\" isn't an absolute path") }
        let agentID = fields["agent_id"] == nil ? nil : try string("agent_id")
        let kind: HookEvent.Kind
        switch name {
        case "SessionStart": kind = .sessionStart(source: try string("source"))
        case "UserPromptSubmit": kind = .userPromptSubmit(prompt: try string("prompt"))
        case "PreToolUse": kind = .preToolUse(tool: try string("tool_name"))
        case "PermissionRequest": kind = .permissionRequest
        case "PostToolUse": kind = .postToolUse
        case "PostToolUseFailure": kind = .postToolUseFailure
        case "Notification": kind = .notification(type: try string("notification_type"))
        case "Stop": kind = .stop
        default: kind = .sessionEnd
        }
        return HookEvent(kind: kind, session: session, cwd: URL(fileURLWithPath: cwd, isDirectory: true), agentID: agentID)
    }

    /// The state after `kind`, from `current` (nil without a record); nil when the session ends.
    static func nextState(after kind: HookEvent.Kind, agentID: String?, current: AgentSession.State?) -> AgentSession.State? {
        switch kind {
        case .sessionEnd: return nil
        case .sessionStart(let source): return source == "compact" ? current ?? .idle : .idle
        case .userPromptSubmit: return .working
        case .permissionRequest, .preToolUse("AskUserQuestion"): return .needsYou
        case .preToolUse, .postToolUse, .postToolUseFailure:
            // a subagent can still run after the main conversation stopped
            if agentID != nil, let current, current == .idle || current == .done { return current }
            return .working
        case .notification("permission_prompt"): return .needsYou
        case .notification(let type): return type == "idle_prompt" && current == .working ? .idle : current ?? .idle
        case .stop: return .done
        }
    }

    /// Records the event in `folder` and returns the session's record; nil when it ended, is outside a work tree, or Agent status is off.
    static func recordStatus(
        _ event: HookEvent, folder: URL, settings: AgentSettings, now: Date, environment: [String: String], process: SessionProcess?,
        repo: (URL) async throws(GitError) -> (root: String, commonDir: String)?
    ) async throws(CLIError) -> AgentSession? {
        func removed() throws(CLIError) -> AgentSession? {
            try reportingGitErrors { () throws(GitError) in try AgentSession.remove(event.session, in: folder) }
            return nil
        }
        guard settings.agentStatus else { return try removed() }
        // an unreadable record is replaced
        let stored = try? AgentSession.read(event.session, in: folder)
        guard let state = nextState(after: event.kind, agentID: event.agentID, current: stored?.state) else { return try removed() }

        let location: (root: String, commonDir: String)
        if let stored, stored.cwd == event.cwd.path {
            location = (stored.worktree, stored.commonDir)
        } else {
            let found: (root: String, commonDir: String)?
            do throws(GitError) { found = try await repo(event.cwd) } catch { throw CLIError(error) }
            guard let found else { return try removed() }
            location = found
        }

        var task = stored?.task, taskFromPrompt = stored?.taskFromPrompt ?? false
        if let named = environment["HERES_TASK"].flatMap(taskLine) {
            (task, taskFromPrompt) = (named, false)
        } else if taskFromPrompt, !settings.taskDescriptions {
            (task, taskFromPrompt) = (nil, false)
        } else if task == nil, settings.taskDescriptions, case .userPromptSubmit(let prompt) = event.kind, let line = taskLine(prompt) {
            (task, taskFromPrompt) = (line, true)
        }

        let record = AgentSession(
            id: event.session, cwd: event.cwd.path, worktree: location.root, commonDir: location.commonDir, state: state,
            since: stored.map { $0.state == state ? $0.since : now } ?? now, at: now, process: process, task: task, taskFromPrompt: taskFromPrompt)
        if var unchanged = stored, now.timeIntervalSince(unchanged.at) < statusRefresh {
            unchanged.at = now
            if unchanged == record { return stored }
        }
        try reportingGitErrors { () throws(GitError) in try record.write(in: folder) }
        return record
    }

    private static func taskLine(_ text: String) -> String? {
        let lines = text.split(whereSeparator: \.isNewline).lazy.map { $0.trimmingCharacters(in: .whitespaces) }
        guard let line = lines.first(where: { !$0.isEmpty }) else { return nil }
        return line.count > maxTask ? line.prefix(maxTask - 1) + "…" : line
    }

    // the reviews' part in the first form that fits beside the Sends' part without lines, then the Sends' part in what is left
    private static func hookContext(
        reviews: [ReviewEntry], instructions: String?, sends: [WindowSelection], limit: Int, quotingLines: Bool
    ) throws(CLIError) -> String {
        func selectionPart(within limit: Int) throws(CLIError) -> String? {
            guard !sends.isEmpty else { return nil }
            do {
                return hookIntroduction + "\n" + (try SelectionSnapshot(windows: sends).json(within: limit - hookIntroduction.utf16.count - 1))
            } catch {
                throw CLIError("The selection couldn't be written as JSON: \(error.localizedDescription)")
            }
        }
        guard !reviews.isEmpty else { return try selectionPart(within: limit) ?? "" }

        let separator = "\n\n"
        let smallestSelection = try selectionPart(within: 0).map { $0.utf16.count + separator.utf16.count } ?? 0
        let reviewLimit = limit - smallestSelection - reviewIntroduction.utf16.count - 1
        var reviewPart = reviewIntroduction + "\n" + (try reviewsJSON(reviews, instructions: instructions, within: reviewLimit, quotingLines: quotingLines))
        if reviewPart.utf16.count + smallestSelection > limit { reviewPart = reviewPointer(reviews) }
        guard let selection = try selectionPart(within: limit - reviewPart.utf16.count - separator.utf16.count) else { return reviewPart }
        return reviewPart + separator + selection
    }

    private static func reviewPointer(_ reviews: [ReviewEntry]) -> String {
        let count = reviews.reduce(0) { $0 + $1.comments.count }
        let comments = count == 1 ? "1 comment" : "\(count) comments"
        let sent = reviews.count == 1 ? "a review" : "\(reviews.count) reviews", them = reviews.count == 1 ? "it" : "them"
        return "The user sent \(sent) from Heres with \(comments), too long to include here. "
            + "Run `heres review` in \(reviews[0].repo) to read \(them), then fix what each comment asks, as the heres skill describes."
    }
}

private struct HookOutput: Encodable {
    let hookSpecificOutput: Fields

    struct Fields: Encodable {
        let hookEventName: String
        let additionalContext: String
    }
}
