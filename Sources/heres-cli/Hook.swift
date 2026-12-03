import Foundation
import GitCore

extension CLI {
    /// How long a Send waits for a prompt to take it.
    static let sendLifetime: TimeInterval = 30 * 60

    private static let hookIntroduction =
        "The user sent this selection from Heres, the Git history viewer, with their prompt, in `heres selection`'s JSON format:"
    private static let reviewIntroduction = "The user sent this review from Heres, the Git history viewer, with their prompt. "
        + "Fix what each comment asks, as the heres skill describes. In `heres review`'s JSON format:"

    /// The hook's stdout for Claude Code's `UserPromptSubmit` input, or nil to print nothing.
    static func hookOutput(
        input: Data, fileURL: URL, isAppRunning: Bool, now: Date, settings: AgentSettings = .defaults,
        commonDir: (URL) async throws(GitError) -> String?
    ) async throws(CLIError) -> String? {
        let folder = try hookFolder(input)
        guard settings.promptHook, isAppRunning else { return nil }
        let delivered = SelectionSnapshot.deliveredFolder(besides: fileURL)
        func isPending(_ id: UUID, at: Date) -> Bool {
            now.timeIntervalSince(at) <= sendLifetime && !FileManager.default.fileExists(atPath: deliveredMarker(id, folder: delivered).path)
        }
        let pending = try readSnapshot(fileURL: fileURL).windows.filter { window in
            window.sent.map { isPending($0.id, at: $0.at) } == true || window.review?.sent.map { isPending($0.id, at: $0.at) } == true
        }
        guard !pending.isEmpty else { return nil }

        let sessionDir: String?
        do throws(GitError) { sessionDir = try await commonDir(folder) } catch { throw CLIError(error) }
        guard let sessionDir else { return nil }
        let session = RepoKey(root: sessionDir)
        var sends: [WindowSelection] = [], reviews: [ReviewEntry] = []
        for window in pending {
            guard let windowDir = window.commonDir, RepoKey(root: windowDir) == session else { continue }
            if let sent = window.sent, isPending(sent.id, at: sent.at), try takeSend(sent.id, folder: delivered) {
                sends.append(WindowSelection(repo: window.repo, report: sent.report))
            }
            if let review = window.review, let sent = review.sent, isPending(sent.id, at: sent.at), try takeSend(sent.id, folder: delivered) {
                reviews.append(ReviewEntry(repo: window.repo, review: review.id, sentID: sent.id, comments: review.sentComments))
            }
        }
        guard !sends.isEmpty || !reviews.isEmpty else { return nil }

        let output = HookOutput(
            hookSpecificOutput: .init(
                hookEventName: "UserPromptSubmit",
                additionalContext: try hookContext(
                    reviews: reviews, sends: sends, limit: min(AgentCosts.hookLimit, settings.sizeLimit), quotingLines: settings.quotedLines)))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        do {
            return String(decoding: try encoder.encode(output), as: UTF8.self)
        } catch {
            throw CLIError("The hook's output couldn't be written as JSON: \(error.localizedDescription)")
        }
    }

    // the reviews' part in the first form that fits beside the Sends' part without lines, then the Sends' part in what is left
    private static func hookContext(reviews: [ReviewEntry], sends: [WindowSelection], limit: Int, quotingLines: Bool) throws(CLIError) -> String {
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
        var reviewPart = reviewIntroduction + "\n" + (try reviewsJSON(reviews, within: reviewLimit, quotingLines: quotingLines))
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

    private static func hookFolder(_ input: Data) throws(CLIError) -> URL {
        func invalid(_ problem: String) -> CLIError {
            CLIError("heres hook expects Claude Code's UserPromptSubmit hook input on stdin: \(problem)")
        }
        guard let fields = try? JSONDecoder().decode([String: JSONValue].self, from: input) else { throw invalid("the input isn't a JSON object") }
        switch fields["hook_event_name"] {
        case .string("UserPromptSubmit"): break
        case .string(let event): throw invalid("hook_event_name is \"\(event)\", expected \"UserPromptSubmit\"")
        case nil: throw invalid("hook_event_name is missing")
        default: throw invalid("hook_event_name isn't a string")
        }
        let cwd: String
        switch fields["cwd"] {
        case .string(let path): cwd = path
        case nil: throw invalid("cwd is missing")
        default: throw invalid("cwd isn't a string")
        }
        guard cwd.hasPrefix("/") else { throw invalid("cwd \"\(cwd)\" isn't an absolute path") }
        return URL(fileURLWithPath: cwd, isDirectory: true)
    }
}

private struct HookOutput: Encodable {
    let hookSpecificOutput: Fields

    struct Fields: Encodable {
        let hookEventName: String
        let additionalContext: String
    }
}
