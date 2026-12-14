import Foundation

/// What Get back writes: every tracked file, or one path.
public enum GetBackScope: Sendable, Equatable {
    case all
    case file(RepoPath)

    /// The one path, nil for every tracked file.
    var path: RepoPath? {
        switch self {
        case .all: nil
        case .file(let path): path
        }
    }
}

/// A Get back as the page asks for it: the HEAD it showed, the commit to take files from, the scope, and whether a Claude Code session works in the worktree.
public struct GetBackRequest: Sendable, Equatable {
    public let head: ShownHead
    public let source: CommitHash
    public let scope: GetBackScope
    public let agentSession: Bool

    public init(head: ShownHead, source: CommitHash, scope: GetBackScope, agentSession: Bool) {
        self.head = head
        self.source = source
        self.scope = scope
        self.agentSession = agentSession
    }
}

/// The confirmation asked before a Get back; false cancels it.
public struct GetBackQuestion: Sendable, Equatable {
    public let scope: GetBackScope
    /// True when the scope holds changes not saved as a version yet, untracked files included.
    public let setsAside: Bool
    public let agentSession: Bool

    public init(scope: GetBackScope, setsAside: Bool, agentSession: Bool) {
        self.scope = scope
        self.setsAside = setsAside
        self.agentSession = agentSession
    }
}

/// What Undo needs: HEAD and the scope's status right after the Get back, and its stash.
public struct UndoGetBack: Sendable, Equatable {
    public let head: CommitHash
    public let scope: GetBackScope
    public let status: String
    public let stash: CommitHash?

    public init(head: CommitHash, scope: GetBackScope, status: String, stash: CommitHash?) {
        self.head = head
        self.scope = scope
        self.status = status
        self.stash = stash
    }
}

/// A finished Get back: the stash's name when changes were set aside, and what Undo needs.
public struct GetBackResult: Sendable, Equatable {
    public let stashName: String?
    public let undo: UndoGetBack

    public init(stashName: String?, undo: UndoGetBack) {
        self.stashName = stashName
        self.undo = undo
    }
}

extension GitClient {
    private static let regularModes: Set<Substring> = ["100644", "100755"]
    private static let symlinkMode: Substring = "120000", submoduleMode: Substring = "160000"
    private static let listedCollisions = 5

    /// Gets files back from a commit; nil when the answer cancels it; throws `failed` with the refusal or git's message.
    public func getBack(_ request: GetBackRequest, ask: @Sendable (GetBackQuestion) async -> Bool) async throws(GitError) -> GetBackResult? {
        guard try await resolveCommit(Revision("HEAD")) != nil else { throw Self.refusal("Nothing is saved here yet.") }
        _ = try await checkHead(request.head)
        guard let source = try await resolveCommit(Revision(request.source.value)) else {
            throw Self.refusal("\(request.source.value.prefix(7)) isn't a commit in this repository.")
        }
        let path = request.scope.path
        if let path { try await checkFile(path, source: source, head: request.head.commit) }
        try await checkIgnored(source: source, path: path)

        var setsAside = try await !git(.statusSnapshot(path: path)).isEmpty
        if path == nil || setsAside || request.agentSession {
            guard await ask(GetBackQuestion(scope: request.scope, setsAside: setsAside, agentSession: request.agentSession)) else { return nil }
            // HEAD and the files may change while the question shows
            _ = try await checkHead(request.head)
            try await checkIgnored(source: source, path: path)
            setsAside = try await !git(.statusSnapshot(path: path)).isEmpty
        }
        let stash = setsAside ? try await setAside(path: path, message: "Heres: before getting back \(source.value.prefix(7))") : nil
        do throws(GitError) {
            _ = try await git(.restore(from: source, path: path))
        } catch {
            throw await revertRestore(error, head: request.head.commit, path: path, stash: stash)
        }
        let status = try await git(.statusSnapshot(path: path))
        return GetBackResult(stashName: stash?.name, undo: UndoGetBack(head: request.head.commit, scope: request.scope, status: status, stash: stash?.hash))
    }

    /// Undoes a Get back; returns what came of its stash, nil without one; throws `failed`, changing nothing, when anything changed since.
    public func undoGetBack(_ undo: UndoGetBack) async throws(GitError) -> StashOutcome? {
        let path = undo.scope.path
        guard try await resolveCommit(Revision("HEAD")) == undo.head, try await git(.statusSnapshot(path: path)) == undo.status else {
            var reason = "Files changed since Heres got the version back."
            if let stash = undo.stash { reason += " Your earlier changes are in \(await stashName(stash))." }
            throw Self.refusal(reason)
        }
        _ = try await git(.restore(from: undo.head, path: path))
        guard let stash = undo.stash else { return nil }
        return await restoreStash(stash)
    }

    /// Writes a commit's files as a zip holding one folder, `prefix`, as a checkout writes them.
    public func saveArchive(_ commit: CommitHash, prefix: String, to file: URL) async throws(GitError) {
        guard !prefix.isEmpty, prefix != ".", prefix != "..", !prefix.contains("/"), !prefix.contains("\u{0}") else {
            throw .invalidRequest(field: "prefix", reason: "expected one path component, without / or NUL")
        }
        try await replace(file) { (temporary: URL) async throws(GitError) in
            _ = try await git(.archive(commit, prefix: prefix, to: temporary.path))
        }
    }

    /// The folder a zip named `fileName` holds: the name without a final `.zip`, or the whole name when that leaves no folder name.
    public static func archivePrefix(fileName: String) -> String {
        guard fileName.suffix(4).lowercased() == ".zip" else { return fileName }
        let prefix = String(fileName.dropLast(4))
        return ["", ".", ".."].contains(prefix) ? fileName : prefix
    }

    /// Writes a regular file at a commit as a checkout writes it.
    public func saveFile(_ commit: CommitHash, path: RepoPath, to file: URL) async throws(GitError) {
        guard let mode = try await entryMode(path, at: commit), Self.regularModes.contains(mode) else {
            throw Self.refusal("\(path.value) isn't a file in this version.")
        }
        try await replace(file) { (temporary: URL) async throws(GitError) in
            try await runner.run(.filteredBlob(commit, path: path), in: root, writingTo: temporary)
        }
    }

    // a path the source lacks is removed, so it must be a file HEAD tracks
    private func checkFile(_ path: RepoPath, source: CommitHash, head: CommitHash) async throws(GitError) {
        var mode = try await entryMode(path, at: source)
        if mode == nil { mode = try await entryMode(path, at: head) }
        guard let mode else { throw Self.refusal("\(path.value) isn't in this version.") }
        if mode == Self.submoduleMode { throw Self.refusal("\(path.value) is a submodule, which Heres doesn't get back.") }
        guard Self.regularModes.contains(mode) || mode == Self.symlinkMode else { throw Self.refusal("\(path.value) isn't a file in this version.") }
    }

    // restoring replaces whatever is at a path the source writes, or at its folders, and deletes a folder in its way with its contents
    private func checkIgnored(source: CommitHash, path: RepoPath?) async throws(GitError) {
        let ignored = Set(try await git(.ignoredPaths).split(separator: "\u{0}").map { $0.hasSuffix("/") ? $0.dropLast() : $0 })
        guard !ignored.isEmpty else { return }
        let holdingIgnored = Set(ignored.flatMap(Self.folders(of:)))
        let collisions = try await git(.treePaths(source, path: path)).split(separator: "\u{0}").filter { written in
            ignored.contains(written) || holdingIgnored.contains(written) || Self.folders(of: written).contains(where: ignored.contains)
        }
        guard !collisions.isEmpty else { return }
        let more = collisions.count > Self.listedCollisions ? " and \(collisions.count - Self.listedCollisions) more" : ""
        throw Self.refusal("Ignored files are where this version writes: \(collisions.prefix(Self.listedCollisions).joined(separator: ", "))\(more).")
    }

    private func setAside(path: RepoPath?, message: String) async throws(GitError) -> StashEntry {
        let command: GitCommand = path.map { .stashPush(message: message, path: $0) } ?? .stashPush(message: message)
        guard let stash = try await pushStash(command, message: message) else { throw Self.refusal("Git couldn't set the changes aside, so nothing changed.") }
        return stash
    }

    // HEAD didn't move, so the scope goes back to HEAD and the set-aside changes back where they came from
    private func revertRestore(_ failure: GitError, head: CommitHash, path: RepoPath?, stash: StashEntry?) async -> GitError {
        let kept: String
        do throws(GitError) {
            _ = try await git(.restore(from: head, path: path))
            guard let stash, case .kept(let name, _) = await restoreStash(stash.hash) else { return failure }
            kept = name
        } catch {
            guard let stash else { return failure }
            kept = await stashName(stash.hash)
        }
        return .failed(exitCode: 0, stderr: Self.message(failure) + "\nYour changes are in \(kept).")
    }

    private func replace(_ file: URL, writing: (URL) async throws(GitError) -> Void) async throws(GitError) {
        let temporary = file.deletingLastPathComponent().appendingPathComponent(".\(file.lastPathComponent).\(UUID().uuidString).tmp")
        do throws(GitError) {
            try await writing(temporary)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
        do {
            if FileManager.default.fileExists(atPath: file.path) {
                _ = try FileManager.default.replaceItemAt(file, withItemAt: temporary)
            } else {
                try FileManager.default.moveItem(at: temporary, to: file)
            }
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw .failed(exitCode: -1, stderr: "Could not save \(file.path): \(error.localizedDescription)")
        }
    }

    private func entryMode(_ path: RepoPath, at commit: CommitHash) async throws(GitError) -> Substring? {
        let entry = try await git(.treeEntry(commit, path: path))
        guard !entry.isEmpty else { return nil }
        guard entry.hasSuffix("\u{0}"), let mode = entry.split(separator: " ", maxSplits: 1).first, mode.utf8.count == 6 else {
            throw .failed(exitCode: 0, stderr: "Unexpected output from git ls-tree: expected a mode, type, object id and size ending in NUL")
        }
        return mode
    }

    private static func refusal(_ reason: String) -> GitError {
        .failed(exitCode: 0, stderr: reason)
    }

    private static func message(_ error: GitError) -> String {
        guard case .failure(_, let message) = BridgeReply(error) else { return "\(error)" }
        return message
    }

    private static func folders(of path: Substring) -> [Substring] {
        path.indices.filter { path[$0] == "/" }.map { path[..<$0] }
    }
}
