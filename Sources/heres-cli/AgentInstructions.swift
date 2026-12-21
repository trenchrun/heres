import Foundation
import GitCore

extension CLI {
    /// Task commits' instruction at the start of an agent session.
    static let taskCommitsSessionInstruction = """
        The user reviews this repository in Heres, their Git client, one version per task, so they want a commit after each task without being \
        asked. Its subject, under 60 characters, says in plain words what changed, as the project's users would see it; its body says in one to \
        three sentences what changed for those users, without code terms, then your usual trailers follow. They want nothing pushed unless they \
        ask. New branches and worktrees get names of a few plain words, such as new-pricing-page.
        """

    /// Version notes' instruction at the start of an agent session.
    static let versionNotesSessionInstruction = """
        The user reviews each version in Heres, which shows changed files, documents, images and static web pages but can't run the software. \
        When a task changes what an app's screens, an email, a bot's messages or a server's responses show or do, keep notes with the task's \
        commit once it's made, with Heres' keep_notes tool or `heres notes --keep` as the heres skill's version-notes.md says: a screenshot of \
        each changed screen or email, an example such as a request and its response or a short conversation, and the results of checks you ran, \
        each with a sentence or two in plain words.
        """

    /// The session instructions of the tools on: Task commits', then Version notes'.
    static func sessionInstructions(_ tools: ResolvedTools) -> [String] {
        [("taskCommits", taskCommitsSessionInstruction), ("versionNotes", versionNotesSessionInstruction)]
            .filter { tools.on.contains($0.0) }.map(\.1)
    }

    /// The modes file beside the state file, none chosen when it's missing; throws naming the key and the file when it's invalid.
    static func readModes(besides stateFile: URL) throws(CLIError) -> ModeSettings {
        try reportingGitErrors { () throws(GitError) in try ModeSettings.read(from: ModeSettings.fileURL(besides: stateFile)) }
    }

    /// The review instructions of the repository with `commonDir`, none for nil; an unreadable modes file gives none and goes to `report`.
    static func reviewInstructions(commonDir: String?, besides stateFile: URL, report: (CLIError) -> Void) -> String? {
        tools(ofRepository: commonDir, besides: stateFile, report: report)?.reviewInstructions
    }

    /// The session instructions the repository with `commonDir` has on, joined by a blank line; an unreadable modes file gives none and goes to `report`.
    static func sessionInstruction(commonDir: String?, besides stateFile: URL, report: (CLIError) -> Void) -> String? {
        guard let tools = tools(ofRepository: commonDir, besides: stateFile, report: report) else { return nil }
        let instructions = sessionInstructions(tools)
        return instructions.isEmpty ? nil : instructions.joined(separator: "\n\n")
    }

    /// The tools of the repository with `commonDir`'s mode, none for nil; an unreadable modes file gives none and goes to `report`.
    static func tools(ofRepository commonDir: String?, besides stateFile: URL, report: (CLIError) -> Void) -> ResolvedTools? {
        guard let commonDir else { return nil }
        do throws(CLIError) {
            return try readModes(besides: stateFile).tools(ofRepository: commonDir)
        } catch {
            let message = error.message.hasSuffix(".") ? String(error.message.dropLast()) : error.message
            report(CLIError(message + "; Task commits, Plain replies and Version notes are off until it's fixed."))
            return nil
        }
    }
}
