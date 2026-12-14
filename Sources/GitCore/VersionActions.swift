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
    /// Nil when the page showed an unborn HEAD.
    public let head: ShownHead?
    public let source: CommitHash
    public let scope: GetBackScope
    public let agentSession: Bool

    public init(head: ShownHead?, source: CommitHash, scope: GetBackScope, agentSession: Bool) {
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
    /// True when the files are kept as a version first instead of set aside.
    public let keeps: Bool

    public init(scope: GetBackScope, setsAside: Bool, agentSession: Bool, keeps: Bool = false) {
        self.scope = scope
        self.setsAside = setsAside
        self.agentSession = agentSession
        self.keeps = keeps
    }
}

/// What Undo needs: HEAD, the scope's status right after the Get back and its stash; or, where versions keep the files, the versions before and after it.
public enum UndoGetBack: Sendable, Equatable {
    case stash(head: CommitHash, scope: GetBackScope, status: String, stash: CommitHash?)
    case kept(scope: GetBackScope, before: CommitHash, after: CommitHash)
}

/// A finished Get back: the stash's name when changes were set aside, what Undo needs, and the time of the version keeping the files from before.
public struct GetBackResult: Sendable, Equatable {
    public let stashName: String?
    /// Nil when the files were already as in the version.
    public let undo: UndoGetBack?
    /// Set where versions keep the files instead of a stash.
    public let before: Date?

    public init(stashName: String?, undo: UndoGetBack?, before: Date? = nil) {
        self.stashName = stashName
        self.undo = undo
        self.before = before
    }
}

/// How Get back records versions where it keeps the files instead of stashing them: the folder of its temporary indexes, and the clock.
public struct VersionKeeping: Sendable {
    /// An existing folder outside the repository.
    public let temporaryFolder: URL
    public let now: @Sendable () -> Date

    public init(temporaryFolder: URL, now: @escaping @Sendable () -> Date) {
        self.temporaryFolder = temporaryFolder
        self.now = now
    }
}

extension GitClient {
    private static let regularModes: Set<Substring> = ["100644", "100755"]
    private static let symlinkMode: Substring = "120000", submoduleMode: Substring = "160000"
    private static let listedCollisions = 5
    private static let changedSince = "Files changed since Heres got the version back."

    /// Gets files back from a commit, as versions with `keeping` in a history or while HEAD is unborn; nil if cancelled; throws `failed` with why.
    public func getBack(
        _ request: GetBackRequest, keeping: VersionKeeping? = nil, ask: @Sendable (GetBackQuestion) async -> Bool
    ) async throws(GitError) -> GetBackResult? {
        if try await keepsFiles() {
            guard let keeping else { throw Self.refusal("Nothing is saved here yet.") }
            return try await getBackKept(request, keeping: keeping, ask: ask)
        }
        guard let shown = request.head else { throw Self.refusal("HEAD moved since the page read it.") }
        _ = try await checkHead(shown)
        guard let source = try await resolveCommit(Revision(request.source.value)) else {
            throw Self.refusal("\(request.source.value.prefix(7)) isn't a commit in this repository.")
        }
        let path = request.scope.path
        if let path { try await checkFile(path, source: source, head: shown.commit) }
        try await checkIgnored(source: source, path: path)

        var setsAside = try await !git(.statusSnapshot(path: path)).isEmpty
        if path == nil || setsAside || request.agentSession {
            guard await ask(GetBackQuestion(scope: request.scope, setsAside: setsAside, agentSession: request.agentSession)) else { return nil }
            // HEAD and the files may change while the question shows
            _ = try await checkHead(shown)
            try await checkIgnored(source: source, path: path)
            setsAside = try await !git(.statusSnapshot(path: path)).isEmpty
        }
        let stash = setsAside ? try await setAside(path: path, message: "Heres: before getting back \(source.value.prefix(7))") : nil
        do throws(GitError) {
            _ = try await git(.restore(from: source, path: path))
        } catch {
            throw await revertRestore(error, head: shown.commit, path: path, stash: stash)
        }
        let status = try await git(.statusSnapshot(path: path))
        return GetBackResult(stashName: stash?.name, undo: .stash(head: shown.commit, scope: request.scope, status: status, stash: stash?.hash))
    }

    /// Undoes a Get back, the kept form with `keeping`; returns what came of its stash, nil without one; throws `failed`, changing nothing, if files changed.
    public func undoGetBack(_ undo: UndoGetBack, keeping: VersionKeeping? = nil) async throws(GitError) -> StashOutcome? {
        switch undo {
        case .kept(let scope, let before, let after):
            guard let keeping else { throw Self.refusal(Self.changedSince) }
            try await undoKept(scope: scope, before: before, after: after, keeping: keeping)
            return nil
        case .stash(let head, let scope, let status, let stash):
            return try await undoStash(head: head, scope: scope, status: status, stash: stash)
        }
    }

    private func undoStash(head: CommitHash, scope: GetBackScope, status: String, stash: CommitHash?) async throws(GitError) -> StashOutcome? {
        let path = scope.path
        guard try await resolveCommit(Revision("HEAD")) == head, try await git(.statusSnapshot(path: path)) == status else {
            var reason = Self.changedSince
            if let stash { reason += " Your earlier changes are in \(await stashName(stash))." }
            throw Self.refusal(reason)
        }
        _ = try await git(.restore(from: head, path: path))
        guard let stash else { return nil }
        return await restoreStash(stash)
    }

    // a folder's history, and a repository whose HEAD is unborn, keep the files as versions before and after Get back instead of a stash
    private func keepsFiles() async throws(GitError) -> Bool {
        if repo.history == "heres" { return true }
        return try await resolveCommit(Revision("HEAD")) == nil
    }

    private func getBackKept(
        _ request: GetBackRequest, keeping: VersionKeeping, ask: @Sendable (GetBackQuestion) async -> Bool
    ) async throws(GitError) -> GetBackResult? {
        try await checkKeptHead(request.head)
        guard let source = try await resolveCommit(Revision(request.source.value)) else {
            throw Self.refusal("\(request.source.value.prefix(7)) isn't a commit in this repository.")
        }
        let path = request.scope.path
        if let path { try await checkKeptFile(path, source: source) }
        try await checkIgnored(source: source, path: path)

        let changed = try await keptChanges(since: try await newestKept(), path: path, keeping: keeping)
        if path == nil || changed || request.agentSession {
            let question = GetBackQuestion(scope: request.scope, setsAside: changed, agentSession: request.agentSession, keeps: true)
            guard await ask(question) else { return nil }
            // HEAD and the files may change while the question shows
            try await checkKeptHead(request.head)
            try await checkIgnored(source: source, path: path)
        }
        let from = try await commitTimes(source).author, newest = try await newestKept()
        var last: Date? = nil
        if let newest { last = try await commitTimes(newest).committer }
        let kept = try await recordKept(.beforeGetBack, agent: request.agentSession ? "Claude" : nil, from: from, after: &last, keeping: keeping)
        let before = kept ?? newest, beforeTime = last
        do throws(GitError) {
            try await restoreKept(source, over: before, path: path, keeping: keeping)
        } catch {
            guard before != nil else { throw error }
            throw .failed(exitCode: 0, stderr: Self.message(error) + "\nYour files as they were are kept as a version.")
        }
        guard let after = try await recordKept(.gotBack, agent: nil, from: from, after: &last, keeping: keeping), let before else {
            return GetBackResult(stashName: nil, undo: nil, before: beforeTime)
        }
        return GetBackResult(stashName: nil, undo: .kept(scope: request.scope, before: before, after: after), before: beforeTime)
    }

    // refuses unless the files, or the scope's file, are still as Get back left them in `after`
    private func undoKept(scope: GetBackScope, before: CommitHash, after: CommitHash, keeping: VersionKeeping) async throws(GitError) {
        guard try await keepsFiles(), try await !keptChanges(since: after, path: scope.path, keeping: keeping) else {
            throw Self.refusal(Self.changedSince)
        }
        try await restoreKept(before, over: after, path: scope.path, keeping: keeping)
        var last: Date? = try await commitTimes(after).committer
        _ = try await recordKept(.undoneGetBack, agent: nil, from: nil, after: &last, keeping: keeping)
    }

    // a history's HEAD moves with each version; an unborn HEAD must be what the page showed, and still unborn
    private func checkKeptHead(_ shown: ShownHead?) async throws(GitError) {
        guard repo.history != "heres" else { return }
        guard shown == nil, try await resolveCommit(Revision("HEAD")) == nil else { throw Self.refusal("HEAD moved since the page read it.") }
    }

    // a path the source lacks is removed, so it must be a file in the folder
    private func checkKeptFile(_ path: RepoPath, source: CommitHash) async throws(GitError) {
        if let mode = try await entryMode(path, at: source) { return try Self.checkMode(mode, of: path) }
        guard let type = Self.attributes(of: path, in: root)?[.type] as? FileAttributeType else { throw Self.refusal("\(path.value) isn't in this version.") }
        guard type == .typeRegular || type == .typeSymbolicLink else { throw Self.refusal("\(path.value) isn't a file in this version.") }
    }

    // the folder's newest version: a history's HEAD, or the newest recorded while HEAD is unborn
    private func newestKept() async throws(GitError) -> CommitHash? {
        if repo.history == "heres" { return try await resolveCommit(Revision("HEAD")) }
        return try await newestVersion(of: RepoKey(root: repo.root), recordedOn: nil)
    }

    private func keptChanges(since version: CommitHash?, path: RepoPath?, keeping: VersionKeeping) async throws(GitError) -> Bool {
        let tree = try await worktreeTree(temporaryFolder: keeping.temporaryFolder)
        let base = version.map(Parent.commit) ?? .emptyTree
        let changes = try TreeChange.list(parsing: try await git(.treeChanges(from: base, to: tree, emptyTree: emptyTree)))
        return changes.contains { path == nil || $0.path == path?.value }
    }

    // versions are ordered by their whole seconds, so each is recorded at least a second after the one before it
    private func recordKept(
        _ trigger: VersionTrigger, agent: String?, from: Date?, after last: inout Date?, keeping: VersionKeeping
    ) async throws(GitError) -> CommitHash? {
        let now = keeping.now()
        let at = Date(timeIntervalSince1970: max(now, last.map { $0 + 1 } ?? now).timeIntervalSince1970.rounded(.down))
        let request = VersionRequest(trigger: trigger, agent: agent, at: at, temporaryFolder: keeping.temporaryFolder, from: from)
        guard let version = try await recordVersion(request) else { return nil }
        last = at
        return version.hash
    }

    // a history restores through its own index, which recording left as `base`; an unborn repository through a temporary one, leaving its own unchanged
    private func restoreKept(_ source: CommitHash, over base: CommitHash?, path: RepoPath?, keeping: VersionKeeping) async throws(GitError) {
        guard repo.history != "heres" else {
            _ = try await git(.restore(from: source, path: path))
            return
        }
        let index = keeping.temporaryFolder.appendingPathComponent("heres-index-\(UUID().uuidString)")
        defer {
            for file in [index.path, index.path + ".lock"] { try? FileManager.default.removeItem(atPath: file) }
        }
        if let base { _ = try await git(.readTree(base, index: index.path)) }
        _ = try await git(.restore(from: source, path: path, index: index.path))
    }

    private func commitTimes(_ commit: CommitHash) async throws(GitError) -> (author: Date, committer: Date) {
        let fields = try await git(.commit(commit)).split(separator: "\u{0}", maxSplits: 8, omittingEmptySubsequences: false)
        guard fields.count == 9, let author = TimeInterval(fields[4]), let committer = TimeInterval(fields[7]) else {
            throw Self.malformed("log", "a commit's fields with its author and committer times")
        }
        return (Date(timeIntervalSince1970: author), Date(timeIntervalSince1970: committer))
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
        try Self.checkMode(mode, of: path)
    }

    private static func checkMode(_ mode: Substring, of path: RepoPath) throws(GitError) {
        if mode == submoduleMode { throw refusal("\(path.value) is a submodule, which Heres doesn't get back.") }
        guard regularModes.contains(mode) || mode == symlinkMode else { throw refusal("\(path.value) isn't a file in this version.") }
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
