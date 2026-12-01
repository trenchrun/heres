import Foundation
import GitCore

extension CLI {
    /// The most UTF-16 code units of context the hook adds, under Claude Code's cap of 10,000.
    static let hookContextLimit = 9_000
    /// How long a Send waits for a prompt to take it.
    static let sendLifetime: TimeInterval = 30 * 60

    private static let hookIntroduction =
        "The user sent this selection from Heres, the Git history viewer, with their prompt, in `heres selection`'s JSON format:"

    /// The hook's stdout for Claude Code's `UserPromptSubmit` input, or nil to print nothing.
    static func hookOutput(
        input: Data, fileURL: URL, isAppRunning: Bool, now: Date, commonDir: (URL) async throws(GitError) -> String?
    ) async throws(CLIError) -> String? {
        let folder = try hookFolder(input)
        guard isAppRunning else { return nil }
        let delivered = SelectionSnapshot.deliveredFolder(besides: fileURL)
        let pending = try readSnapshot(fileURL: fileURL).windows.filter { window in
            guard let sent = window.sent, now.timeIntervalSince(sent.at) <= sendLifetime else { return false }
            return !FileManager.default.fileExists(atPath: deliveredMarker(sent.id, folder: delivered).path)
        }
        guard !pending.isEmpty else { return nil }

        let sessionDir: String?
        do throws(GitError) { sessionDir = try await commonDir(folder) } catch { throw CLIError(error) }
        guard let sessionDir else { return nil }
        let session = RepoKey(root: sessionDir)
        var taken: [WindowSelection] = []
        for window in pending {
            guard let sent = window.sent, let windowDir = window.commonDir, RepoKey(root: windowDir) == session else { continue }
            if try takeSend(sent.id, folder: delivered) { taken.append(WindowSelection(repo: window.repo, report: sent.report)) }
        }
        guard !taken.isEmpty else { return nil }

        do {
            let snapshot = try SelectionSnapshot(windows: taken).json(within: hookContextLimit - hookIntroduction.utf16.count - 1)
            let output = HookOutput(hookSpecificOutput: .init(hookEventName: "UserPromptSubmit", additionalContext: hookIntroduction + "\n" + snapshot))
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            return String(decoding: try encoder.encode(output), as: UTF8.self)
        } catch {
            throw CLIError("The selection couldn't be written as JSON: \(error.localizedDescription)")
        }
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
