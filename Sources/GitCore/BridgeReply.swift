import Foundation

/// A reply to the web UI: `{ ok: true, data }`, or `{ ok: false, error: { code, message } }`.
public enum BridgeReply: Sendable, Equatable {
    case success([String: JSONValue])
    case failure(code: String, message: String)

    /// A failure with the error's code and a message for the UI.
    public init(_ error: GitError) {
        switch error {
        case .invalidRequest(let field, let reason): self = .failure(code: "invalidRequest", message: "Invalid \(field): \(reason).")
        case .gitNotFound(let searched): self = .failure(code: "gitNotFound", message: "Git wasn't found at \(searched.joined(separator: ", ")).")
        case .developerToolsMissing:
            self = .failure(code: "developerToolsMissing", message: "Git isn't installed. Heres needs Apple's Command Line Developer Tools, which include git.")
        case .notARepository(let path): self = .failure(code: "notARepository", message: "\(path) isn't in a Git repository.")
        case .bareRepository(let path):
            self = .failure(code: "bareRepository", message: "\(path) is a bare repository, which Heres doesn't support.")
        case .timeout: self = .failure(code: "timeout", message: "Git took too long and was stopped.")
        case .outputTooLarge: self = .failure(code: "outputTooLarge", message: "Git's output was too large to show.")
        case .failed(let exitCode, let stderr):
            self = .failure(code: "gitFailed", message: stderr.isEmpty ? "Git failed with exit code \(exitCode)." : stderr)
        case .contentsNotDownloaded:
            self = .failure(
                code: "contentsNotDownloaded", message: "This partial clone doesn't have these files' contents yet; they need downloading from its remote."
            )
        case .folderTooBig(let path):
            let name = path.split(separator: "/").last.map(String.init) ?? path
            self = .failure(code: "folderTooBig", message: "“\(name)” has too many files for Heres to keep versions of: over 20,000 files or 2 GB.")
        case .folderHistoryMissing(let path):
            self = .failure(code: "folderHistoryMissing", message: "The history Heres kept of this folder is gone: \(path) was deleted.")
        case .imageGone(let path): self = .failure(code: "imageGone", message: "The picture is gone: \(path) was deleted.")
        }
    }

    /// The repo's info without its git dirs.
    public static func repoInfo(_ repo: RepoInfo) -> BridgeReply {
        .success([
            "root": .string(repo.root), "name": .string(repo.name), "objectFormat": .string(repo.objectFormat),
            "isShallow": .bool(repo.isShallow), "hasCommits": .bool(repo.hasCommits), "history": .string(repo.history),
        ])
    }

    /// The `takeNavigation` target: `{ commit, base?, file?, lines?: { side, start, end } }` or `{ uncommitted: true, base?, file?, lines? }`.
    public static func navigation(_ target: OpenTarget) -> BridgeReply {
        .success(place(commit: target.commit, uncommitted: target.uncommitted, base: target.base, file: target.file, lines: target.lines))
    }

    /// The `takeNavigation` reply for a note set: `{ notes: <the set's coded form> }`.
    public static func notes(_ set: NoteSet) -> BridgeReply {
        .success(["notes": set.coded])
    }

    /// The `takeReplies` reply: `{ replies: [{ review, replies: [{ comment, text, addressed }] }] }`, the batches in the order given.
    public static func replies(_ batches: [ReviewReplies]) -> BridgeReply {
        .success(["replies": .array(batches.map { .object($0.batch) })])
    }

    /// The `cleanUp` reply: `{ worktrees: [{ path, error }], branches: [{ name, tip, error }] }`, a null error for each item removed.
    public static func cleanUp(_ request: CleanupRequest, _ result: CleanupResult) -> BridgeReply {
        func error(_ message: String?) -> JSONValue { message.map(JSONValue.string) ?? .null }
        return .success([
            "worktrees": .array(zip(request.worktrees, result.worktrees).map { .object(["path": .string($0.path), "error": error($1)]) }),
            "branches": .array(zip(request.branches, result.branches).map {
                .object(["name": .string($0.name.value), "tip": .string($0.tip.value), "error": error($1)])
            }),
        ])
    }

    /// The `switchBranch` reply: `{ switched: false }` when an answer cancelled it,
    /// else `{ switched: true, branch, stash?: { restored, name?, message? }, pullError?, hookError? }`.
    public static func switchBranch(_ result: SwitchResult?) -> BridgeReply {
        guard let result else { return .success(["switched": .bool(false)]) }
        var data: [String: JSONValue] = ["switched": .bool(true), "branch": .string(result.branch.value)]
        if let stash = result.stash { data["stash"] = coded(stash) }
        if let pullError = result.pullError { data["pullError"] = .string(pullError) }
        if let hookError = result.hookError { data["hookError"] = .string(hookError) }
        return .success(data)
    }

    /// The `getBack` reply: `{ gotBack: false }` when cancelled, else `{ gotBack: true, stash: <name> | null, undo: <id> | null, before?: <Unix time> }`.
    public static func getBack(_ done: (stash: String?, undo: String?)?, before: Date? = nil) -> BridgeReply {
        guard let done else { return .success(["gotBack": .bool(false)]) }
        var data: [String: JSONValue] = [
            "gotBack": .bool(true), "stash": done.stash.map(JSONValue.string) ?? .null, "undo": done.undo.map(JSONValue.string) ?? .null,
        ]
        if let before { data["before"] = .number(before.timeIntervalSince1970.rounded(.down)) }
        return .success(data)
    }

    /// The `undoGetBack` reply: `{ stash: null }` without a stash, else `{ stash: { restored, name?, message? } }`.
    public static func undoGetBack(_ stash: StashOutcome?) -> BridgeReply {
        .success(["stash": stash.map(coded) ?? .null])
    }

    /// The `saveCopy` reply: `{ saved: null }` when cancelled, else `{ saved: <id>, name: <the file name written> }`.
    public static func saveCopy(_ saved: (id: String, name: String)?) -> BridgeReply {
        guard let saved else { return .success(["saved": .null]) }
        return .success(["saved": .string(saved.id), "name": .string(saved.name)])
    }

    private static func coded(_ stash: StashOutcome) -> JSONValue {
        switch stash {
        case .restored: .object(["restored": .bool(true)])
        case .kept(let name, let message): .object(["restored": .bool(false), "name": .string(name), "message": .string(message)])
        }
    }

    /// The keys a navigation and a coded note give what they are on: each present field, and `uncommitted` only when true.
    static func place(commit: CommitHash?, uncommitted: Bool, base: CommitHash?, file: RepoPath?, lines: LineRange?) -> [String: JSONValue] {
        var data: [String: JSONValue] = [:]
        if uncommitted { data["uncommitted"] = .bool(true) }
        if let commit { data["commit"] = .string(commit.value) }
        if let base { data["base"] = .string(base.value) }
        if let file { data["file"] = .string(file.value) }
        if let lines {
            data["lines"] = .object(["side": .string(lines.side.rawValue), "start": .number(Double(lines.start)), "end": .number(Double(lines.end))])
        }
        return data
    }

    /// A git response's outputs by key, plus its `limit` when it has one.
    public static func git(_ response: GitResponse) -> BridgeReply {
        var data = response.outputs.mapValues(JSONValue.string)
        if let limit = response.limit { data["limit"] = .number(Double(limit)) }
        return .success(data)
    }

    /// Runs a git request on a client and replies with its outputs or its error.
    public static func run(_ request: GitRequest, on client: GitClient) async -> BridgeReply {
        do throws(GitError) {
            return .git(try await client.run(request))
        } catch {
            return BridgeReply(error)
        }
    }

    /// The reply as the JSON object both bridges deliver.
    public var json: JSONValue {
        switch self {
        case .success(let data): .object(["ok": .bool(true), "data": .object(data)])
        case .failure(let code, let message): .object(["ok": .bool(false), "error": .object(["code": .string(code), "message": .string(message)])])
        }
    }
}
