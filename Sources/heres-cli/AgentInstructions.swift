import Foundation
import GitCore

extension CLI {
    /// Plain replies' sentence in a review's instructions.
    static let plainRepliesSentence = "The user asks for replies in plain words, without code, file names or git terms."
    /// Task commits' sentence in a review's instructions.
    static let taskCommitsReviewSentence = "The user asks you to commit once every comment has its reply."

    /// The modes file beside the state file, none chosen when it's missing; throws naming the key and the file when it's invalid.
    static func readModes(besides stateFile: URL) throws(CLIError) -> ModeSettings {
        try reportingGitErrors { () throws(GitError) in try ModeSettings.read(from: ModeSettings.fileURL(besides: stateFile)) }
    }

    /// A review's instructions for the tools on: Plain replies' sentence, then Task commits', joined by a space; nil when neither is on.
    static func reviewInstructions(_ tools: ResolvedTools) -> String? {
        let sentences = [("plainReplies", plainRepliesSentence), ("taskCommits", taskCommitsReviewSentence)]
            .filter { tools.on.contains($0.0) }.map(\.1)
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }

    /// The review instructions of the repository with `commonDir`, none for nil; an unreadable modes file gives none and goes to `report`.
    static func reviewInstructions(commonDir: String?, besides stateFile: URL, report: (CLIError) -> Void) -> String? {
        guard let commonDir else { return nil }
        do throws(CLIError) {
            return reviewInstructions(try readModes(besides: stateFile).tools(ofRepository: commonDir))
        } catch {
            let message = error.message.hasSuffix(".") ? String(error.message.dropLast()) : error.message
            report(CLIError(message + "; Task commits and Plain replies are off until it's fixed."))
            return nil
        }
    }
}
