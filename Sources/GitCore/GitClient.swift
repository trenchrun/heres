import Foundation

/// An opened repo's top level, name, git dirs, object format and state, read once when it opens.
public struct RepoInfo: Sendable, Codable, Equatable {
    public let root: String, name: String, gitDir: String, commonDir: String, objectFormat: String, isShallow: Bool, hasCommits: Bool
    /// `git` for a repository; `heres` for a folder's history, whose `root` is the folder and whose git dirs are the history.
    public let history: String
}

/// A file's bytes at a version, as the `content` request reads them.
public enum FileContent: Sendable, Equatable {
    case present(Data), absent, notRegular, tooLarge(size: Int)
}

/// What `copyFile` did with a file's version.
public enum FileCopy: Sendable, Equatable {
    case copied(size: Int), absent, notRegular, tooLarge(size: Int)
}

/// Runs typed read-only requests, and the user's actions, in one repo opened at its top level.
public struct GitClient: Sendable {
    /// The most bytes of a file the `content` request returns: 10 MiB, whose base64 fits in the runner's output limit.
    public static let contentLimit = 10 << 20
    private static let smallBlobLimit = 1024
    private static let fileModes: Set<String> = ["100644", "100755"]
    // the longest id and its newline take 65 bytes of cat-file's stdin
    private static let blobBatch = GitRunner.inputLimit / 65

    public let repo: RepoInfo
    let runner: GitRunner
    let root: URL
    let emptyTree: String

    /// Opens the repo containing a folder; throws `notARepository` outside a work tree and `bareRepository` for a bare repo.
    public static func open(_ path: URL, runner: GitRunner) async throws(GitError) -> GitClient {
        try await open(path, runner: runner, history: "git")
    }

    /// Opens the repo containing a folder, or a folder's history from `histories` outside any repo.
    public static func open(_ path: URL, runner: GitRunner, histories: URL?) async throws(GitError) -> GitClient {
        do {
            return try await open(path, runner: runner)
        } catch .notARepository(let outside) {
            guard let histories, let history = FolderHistory.find(for: path, in: histories) else { throw .notARepository(path: outside) }
            return try await open(path, runner: runner.withGitDir(history), history: "heres")
        }
    }

    static func open(_ path: URL, runner: GitRunner, history: String) async throws(GitError) -> GitClient {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw .notARepository(path: path.path)
        }
        let isBare: String
        do {
            isBare = try await runner.run(.isBareRepository, in: path)
        } catch .failed(exitCode: 128, let stderr) where stderr.contains("not a git repository") {
            throw .notARepository(path: path.path)
        }
        if isBare == "true\n" { throw .bareRepository(path: path.path) }

        let output: String
        do {
            output = try await runner.run(.repoInfo, in: path)
        } catch .failed(exitCode: 128, let stderr) where stderr.contains("must be run in a work tree") {
            // a folder inside a git dir passes the bare check but has no top level
            throw .notARepository(path: path.path)
        }
        let lines = output.split(separator: "\n").map(String.init)
        guard lines.count == 5, ["true", "false"].contains(lines[3]) else {
            throw .failed(
                exitCode: 0, stderr: "Unexpected output from git rev-parse: expected the top level, git dir, common dir, shallow flag and object format"
            )
        }
        guard let emptyTree = GitCommand.emptyTree(objectFormat: lines[4]) else {
            throw .failed(exitCode: 0, stderr: "Unsupported object format: \(lines[4])")
        }
        let root = URL(fileURLWithPath: lines[0], isDirectory: true)
        // a history's HEAD is its newest version, which isn't a commit of the folder
        let hasCommits = history == "git" ? !(try await runner.run(.anyCommit, in: root)).isEmpty : false
        let repo = RepoInfo(
            root: lines[0], name: root.lastPathComponent, gitDir: lines[1], commonDir: lines[2], objectFormat: lines[4],
            isShallow: lines[3] == "true", hasCommits: hasCommits, history: history
        )
        return GitClient(repo: repo, runner: runner, root: root, emptyTree: emptyTree)
    }

    /// Runs a request's git commands and returns their raw outputs; throws `contentsNotDownloaded` when a partial clone lacks objects they need.
    public func run(_ request: GitRequest) async throws(GitError) -> GitResponse {
        try await withoutLazyFetch { () async throws(GitError) in try await outputs(of: request) }
    }

    /// Runs reads, throwing `contentsNotDownloaded` when git refuses to fetch a partial clone's missing objects for them.
    func withoutLazyFetch<T>(_ read: () async throws(GitError) -> T) async throws(GitError) -> T {
        do {
            return try await read()
        } catch .failed(exitCode: 128, let stderr) where stderr.contains(/transport '[^'\n]+' not allowed/) {
            // reads use no transport otherwise, so git's protocol check only refuses a lazy fetch of missing objects
            throw .contentsNotDownloaded
        }
    }

    private func outputs(of request: GitRequest) async throws(GitError) -> GitResponse {
        switch request {
        case .refs:
            let refs = try await git(.refs), head = try await git(.head), upstreams = try await git(.upstreams), remotes = try await git(.remotes)
            return GitResponse(outputs: [
                "forEachRef": refs, "head": head, "upstreams": upstreams, "remotes": remotes, "worktrees": try await worktreeList(),
                "agentPatterns": try await git(.agentPatterns), "userEmail": try await git(.userEmail),
            ])
        case .log(let scope):
            let headResolves = try await !git(.head).isEmpty
            let toUnbornHEAD = switch scope {
            case .head, .range(base: _, head: nil): !headResolves
            case .all, .ref, .range: false
            }
            let log = toUnbornHEAD ? "" : try await git(.log(scope, headResolves: headResolves))
            return GitResponse(outputs: ["log": log], limit: GitCommand.logLimit)
        case .commit(let hash):
            return GitResponse(outputs: ["show": try await git(.commit(hash))])
        case .changes(let hash, let parent):
            return GitResponse(outputs: ["diffTree": try await git(.changes(hash, parent: parent, emptyTree: emptyTree))])
        case .fileDiff(let commit, let parent, let path, let oldPath, let context):
            let diff = try await git(.fileDiff(commit: commit, parent: parent, path: path, oldPath: oldPath, context: context, emptyTree: emptyTree))
            return GitResponse(outputs: ["diff": diff])
        case .blobs(let ids):
            var check = "", small = ""
            for batch in Self.batches(ids) { check += try await git(.blobCheck(batch)) }
            for batch in Self.batches(try Self.smallBlobs(in: check)) { small += try await git(.blobContents(batch)) }
            return GitResponse(outputs: ["check": check, "small": small])
        case .aheadBehind(let upstream):
            return GitResponse(outputs: ["counts": try await git(.aheadBehind(upstream))])
        case .tracks(let branch):
            return GitResponse(outputs: ["tracks": try await git(.tracks(branch))])
        case .uncommitted(let base):
            let head = try await git(.head)
            let headParent: Parent = head.isEmpty ? .emptyTree : .commit(try Self.fullHash(head))
            let diffIndex = try await git(.uncommittedChanges(base: base.map(Parent.commit) ?? headParent, emptyTree: emptyTree))
            let status = try await git(.uncommittedStatus)
            var outputs = ["head": head, "status": status, "diffIndex": diffIndex]
            if let base {
                outputs["treeDiff"] = try await git(.changedPaths(base: base, head: headParent, emptyTree: emptyTree))
                outputs["keptUntracked"] = try await keptUntracked(diffIndex: diffIndex, status: status)
            }
            return GitResponse(outputs: outputs)
        case .uncommittedDiff(let parent, let path, let oldPath, let context):
            let diff: String
            if oldPath == nil, case .commit(let base) = parent, let kept = try await keptUntrackedEntry(path, in: base) {
                diff = try await keptUntrackedDiff(path, blob: kept.blob, executable: kept.mode == "100755", context: context)
            } else {
                diff = try await git(.uncommittedFileDiff(base: parent, path: path, oldPath: oldPath, context: context, emptyTree: emptyTree))
            }
            return GitResponse(outputs: ["diff": diff, "working": try working(path)])
        case .untrackedDiff(let path):
            let diff = try await git(.untrackedFileDiff(path: path))
            // diff --no-index exits 1 both for a difference and for a file it can't read; only the empty output tells them apart
            guard !diff.isEmpty else {
                throw .failed(exitCode: 1, stderr: "Git couldn't read “\(path.value)” in the working tree; it may have been moved or deleted.")
            }
            return GitResponse(outputs: ["diff": diff, "working": try working(path)])
        case .content(let commit?, let path):
            let entry = try await git(.treeEntry(commit, path: path))
            guard let blob = try Self.contentBlob(in: entry) else { return GitResponse(outputs: ["entry": entry, "content": ""]) }
            let bytes = try await runner.runBytes(.blob(blob), in: root)
            return GitResponse(outputs: ["entry": entry, "content": bytes.base64EncodedString()])
        case .content(nil, let path):
            guard let file = try workingFile(path, limit: Self.contentLimit) else { return GitResponse(outputs: ["working": "", "content": ""]) }
            return GitResponse(outputs: ["working": "\(file.size)\n", "content": file.bytes?.base64EncodedString() ?? ""])
        case .entries(let commit?, let paths):
            return GitResponse(outputs: ["entries": try await git(.treeEntries(commit, paths: paths))])
        case .entries(nil, let paths):
            let unignored = try await unignoredFiles(paths)
            var working = ""
            for path in paths where unignored.contains(path.value) {
                if let size = try workingSize(path) { working += "\(size)\t\(path.value)\u{0}" }
            }
            return GitResponse(outputs: ["working": working])
        case .mentions(let commit, let root, let names):
            return GitResponse(outputs: ["files": try await git(.mentions(at: commit, root: root, names: names))])
        case .siteFiles(let commit, let folders):
            return GitResponse(outputs: ["files": try await git(.treePaths(commit, paths: folders))])
        case .versions:
            return GitResponse(outputs: ["versions": try await git(.versions)])
        case .commitReplies(let code, let since):
            let headResolves = try await !git(.head).isEmpty
            return GitResponse(outputs: ["log": try await git(.commitReplies(code: code, since: since, headResolves: headResolves))])
        }
    }

    /// Reads a file's bytes at a commit, or in the working tree when `commit` is nil, with `content`'s commands and limit.
    public func fileContent(at commit: CommitHash?, path: RepoPath) async throws(GitError) -> FileContent {
        guard let commit else {
            guard let file = try workingFile(path, limit: Self.contentLimit) else { return .absent }
            return file.bytes.map(FileContent.present) ?? .tooLarge(size: file.size)
        }
        return try await withoutLazyFetch { () async throws(GitError) in
            let entry = try await git(.treeEntry(commit, path: path))
            guard !entry.isEmpty else { return .absent }
            guard let blob = try Self.regularBlob(in: entry) else { return .notRegular }
            guard blob.size <= Self.contentLimit else { return .tooLarge(size: blob.size) }
            return .present(try await runner.runBytes(.blob(blob.id), in: root))
        }
    }

    /// Writes a file's bytes at a commit, or a copy of the working file when `commit` is nil, to `file`, whose folder exists.
    public func copyFile(at commit: CommitHash?, path: RepoPath, limit: Int, to file: URL) async throws(GitError) -> FileCopy {
        guard let commit else {
            guard let size = try workingSize(path) else { return .absent }
            guard size <= limit else { return .tooLarge(size: size) }
            do {
                try FileManager.default.copyItem(at: URL(fileURLWithPath: root.path + "/" + path.value), to: file)
                // the copy of a file locked in the Finder is locked too, so it couldn't be deleted
                try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: file.path)
            } catch {
                throw .failed(exitCode: -1, stderr: "Could not copy “\(path.value)” to \(file.path): \(error.localizedDescription)")
            }
            return .copied(size: size)
        }
        return try await withoutLazyFetch { () async throws(GitError) in
            let entry = try await git(.treeEntry(commit, path: path))
            guard !entry.isEmpty else { return .absent }
            guard let blob = try Self.regularBlob(in: entry) else { return .notRegular }
            guard blob.size <= limit else { return .tooLarge(size: blob.size) }
            try await runner.run(.blob(blob.id), in: root, writingTo: file)
            return .copied(size: blob.size)
        }
    }

    /// Runs a user-started action: fetch and pull update from remotes; download fetches a partial clone's objects a comparison needs.
    public func perform(_ action: RepoAction) async throws(GitError) {
        switch action {
        case .fetch:
            _ = try await git(.fetchAll)
        case .pull:
            _ = try await git(.fetchBranchRemote)
            _ = try await git(.fastForward)
        case .download(let hash, let parent):
            _ = try await git(.downloadContents(hash, parent: parent, emptyTree: emptyTree))
        }
    }

    /// Returns the full hash of the commit a revision names, or nil when it names none.
    public func resolveCommit(_ revision: Revision) async throws(GitError) -> CommitHash? {
        let output = try await git(.resolveCommit(revision))
        return output.isEmpty ? nil : try Self.fullHash(output)
    }

    /// Returns the id of the tree a commit's files are in, the same for every commit with the same files.
    public func tree(of commit: CommitHash) async throws(GitError) -> CommitHash {
        try await withoutLazyFetch { () async throws(GitError) in try Self.fullHash(try await git(.tree(of: commit))) }
    }

    /// The repo's worktrees, as `worktree list` gives them.
    public func worktrees() async throws(GitError) -> [Worktree] {
        try Worktree.list(parsing: try await worktreeList())
    }

    // git lists a history's folder at the history's path, which this puts back to the folder
    private func worktreeList() async throws(GitError) -> String {
        let output = try await git(.worktrees)
        guard repo.history == "heres" else { return output }
        let listed = "worktree \(repo.commonDir)\u{0}"
        guard output.hasPrefix(listed) else { throw Self.malformed("worktree list", "the history's own entry first, at \(repo.commonDir)") }
        return "worktree \(repo.root)\u{0}" + output.dropFirst(listed.count)
    }

    /// Returns the merge bases of two commits, best first, or none for unrelated histories.
    public func mergeBases(_ a: CommitHash, _ b: CommitHash) async throws(GitError) -> [CommitHash] {
        let malformed = GitError.failed(exitCode: 0, stderr: "Unexpected output from git merge-base: expected full commit hashes, one per line")
        let lines = try await git(.mergeBases(a, b)).split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.last == "" else { throw malformed }
        var bases: [CommitHash] = []
        for line in lines.dropLast() {
            guard let hash = try? CommitHash(String(line)), [40, 64].contains(hash.value.utf8.count) else { throw malformed }
            bases.append(hash)
        }
        return bases
    }

    func git(_ command: GitCommand) async throws(GitError) -> String {
        try await runner.run(command, in: root)
    }

    /// The working files among or under the paths that git tracks, or that are untracked and not ignored; never one in `.git`.
    func unignoredFiles(_ paths: [RepoPath]) async throws(GitError) -> Set<String> {
        Set(try await git(.unignoredFiles(paths)).split(separator: "\u{0}").map(String.init))
    }

    /// The attributes of the item at a path in a folder, read without following symlinks; nil when absent or reached through anything but folders.
    static func attributes(of path: RepoPath, in folder: URL) -> [FileAttributeKey: Any]? {
        let components = path.value.split(separator: "/")
        var item = folder.path, attributes: [FileAttributeKey: Any]?
        // each component is checked without following symlinks, so the read never leaves the folder
        for (index, component) in components.enumerated() {
            item += "/" + component
            guard let found = try? FileManager.default.attributesOfItem(atPath: item) else { return nil }
            if index < components.count - 1, found[.type] as? FileAttributeType != .typeDirectory { return nil }
            attributes = found
        }
        return attributes
    }

    private func working(_ path: RepoPath) throws(GitError) -> String {
        guard let file = try workingFile(path, limit: Self.smallBlobLimit) else { return "" }
        return "\(file.size)\n" + (file.bytes.map { String(decoding: $0, as: UTF8.self) } ?? "")
    }

    /// A regular working file's size; nil when absent, not a regular file or reached through a symlink.
    func workingSize(_ path: RepoPath) throws(GitError) -> Int? {
        guard let attributes = Self.attributes(of: path, in: root), attributes[.type] as? FileAttributeType == .typeRegular else { return nil }
        guard let size = (attributes[.size] as? NSNumber)?.intValue else {
            throw .failed(exitCode: -1, stderr: "Could not read the size of “\(path.value)” in the working tree.")
        }
        return size
    }

    /// A regular working file's size, and its bytes when within the limit; nil when absent, not a regular file or reached through a symlink.
    func workingFile(_ path: RepoPath, limit: Int) throws(GitError) -> (size: Int, bytes: Data?)? {
        guard let size = try workingSize(path) else { return nil }
        guard size <= limit else { return (size, nil) }
        do {
            let handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: root.path + "/" + path.value))
            defer { try? handle.close() }
            return (size, try handle.read(upToCount: limit) ?? Data())
        } catch {
            throw .failed(exitCode: -1, stderr: "Could not read “\(path.value)” in the working tree: \(error.localizedDescription)")
        }
    }

    // each untracked regular file that the base holds as one, which diff-index lists as deleted: `<base blob>\0<working blob>\0<path>\0`
    private func keptUntracked(diffIndex: String, status: String) async throws(GitError) -> String {
        let records = try StatusRecord.list(parsing: status)
        let untracked = Set(records.filter { $0.kind == .untracked }.map(\.path)).subtracting(records.filter { $0.kind != .untracked }.map(\.path))
        var pairs: [(blob: String, path: RepoPath)] = []
        for change in try CountedChange.list(parsing: diffIndex) where change.status == "D" && Self.fileModes.contains(change.oldMode) {
            guard untracked.contains(change.path), let path = try? RepoPath(change.path), try workingSize(path) != nil else { continue }
            pairs.append((change.oldBlob, path))
        }
        var output = ""
        for batch in try Self.inputBatches(pairs) {
            let lines = try await git(.workingBlobs(batch.map(\.path))).split(separator: "\n", omittingEmptySubsequences: false)
            guard lines.count == batch.count + 1, lines.last == "" else { throw Self.malformed("hash-object", "\(batch.count) object ids, one per line") }
            for (pair, line) in zip(batch, lines) {
                guard let id = Self.fullHash(line) else { throw Self.malformed("hash-object", "an object id, got \(line)") }
                output += "\(pair.blob)\u{0}\(id.value)\u{0}\(pair.path.value)\u{0}"
            }
        }
        return output
    }

    // the base's blob and mode of an untracked regular file that the base holds as one; nil for any other path
    private func keptUntrackedEntry(_ path: RepoPath, in base: CommitHash) async throws(GitError) -> (blob: CommitHash, mode: Substring)? {
        let entry = try await git(.treeEntry(base, path: path))
        guard !entry.isEmpty else { return nil }
        let fields = entry.dropLast().split(separator: " ", omittingEmptySubsequences: false)
        guard entry.hasSuffix("\u{0}"), fields.count == 4, let blob = try? CommitHash(String(fields[2])) else {
            throw Self.malformed("ls-tree", "a mode, type, object id and size ending in NUL")
        }
        guard Self.fileModes.contains(String(fields[0])), fields[1] == "blob", try workingSize(path) != nil else { return nil }
        let records = try StatusRecord.list(parsing: try await git(.uncommittedStatus(of: path)))
        return records == [StatusRecord(kind: .untracked, path: path.value)] ? (blob, fields[0]) : nil
    }

    private func keptUntrackedDiff(_ path: RepoPath, blob: CommitHash, executable: Bool, context: DiffContext) async throws(GitError) -> String {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("heres-base-\(UUID().uuidString)", isDirectory: false)
        defer { try? FileManager.default.removeItem(at: file) }
        try await runner.run(.blob(blob), in: root, writingTo: file)
        if executable {
            do {
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
            } catch {
                throw .failed(exitCode: -1, stderr: "Could not write \(file.path): \(error.localizedDescription)")
            }
        }
        return try Self.naming(try await git(.untrackedFileDiff(path: path, from: file.path, context: context)), outside: file)
    }

    // the patch with the outside file's name in its header lines replaced by the new side's
    private static func naming(_ patch: String, outside file: URL) throws(GitError) -> String {
        guard !patch.isEmpty else { return patch }
        let outside = "a/" + file.path.drop { $0 == "/" }, start = "diff --git \(outside) "
        let first = patch[..<(patch.range(of: "\n", options: .literal)?.lowerBound ?? patch.endIndex)]
        guard first.unicodeScalars.starts(with: start.unicodeScalars) else { throw malformed("diff", "a header from \(outside), got \(first)") }
        let newName = String(String.UnicodeScalarView(first.unicodeScalars.dropFirst(start.unicodeScalars.count)))
        // git quotes a name holding special characters, its prefix included
        let quote = newName.unicodeScalars.first == "\"" ? "\"" : ""
        guard newName.unicodeScalars.starts(with: (quote + "b/").unicodeScalars) else { throw malformed("diff", "a new name starting with b/, got \(newName)") }
        let oldName = quote + "a/" + String(String.UnicodeScalarView(newName.unicodeScalars.dropFirst(quote.count + 2)))
        let headerEnd = patch.range(of: "\n@@ ", options: .literal)?.lowerBound ?? patch.endIndex
        return patch[..<headerEnd].replacingOccurrences(of: outside, with: oldName, options: .literal) + patch[headerEnd...]
    }

    private static func inputBatches(_ items: [(blob: String, path: RepoPath)]) throws(GitError) -> [[(blob: String, path: RepoPath)]] {
        var batches: [[(blob: String, path: RepoPath)]] = [], size = 0
        for item in items {
            let length = GitCommand.quoted(item.path).utf8.count + 1
            guard length <= GitRunner.inputLimit else { throw .failed(exitCode: -1, stderr: "“\(item.path.value)” is too long a path for git to read.") }
            if batches.isEmpty || size + length > GitRunner.inputLimit { (batches, size) = (batches + [[]], 0) }
            batches[batches.count - 1].append(item)
            size += length
        }
        return batches
    }

    // the blob of a regular file's entry within the content limit; nil for no entry, another kind of entry or a larger blob
    private static func contentBlob(in entry: String) throws(GitError) -> CommitHash? {
        guard !entry.isEmpty, let blob = try regularBlob(in: entry), blob.size <= contentLimit else { return nil }
        return blob.id
    }

    // the blob and size of a regular file's `ls-tree -l` entry; nil for another kind of entry
    private static func regularBlob(in entry: String) throws(GitError) -> (id: CommitHash, size: Int)? {
        let fields = entry.dropLast().split(separator: " ", omittingEmptySubsequences: false)
        guard entry.hasSuffix("\u{0}"), fields.count == 4, let id = try? CommitHash(String(fields[2])) else {
            throw .failed(exitCode: 0, stderr: "Unexpected output from git ls-tree: expected a mode, type, object id and size ending in NUL")
        }
        guard fileModes.contains(String(fields[0])), fields[1] == "blob" else { return nil }
        guard let size = Int(fields[3]) else { throw malformed("ls-tree", "a blob's size, got \(fields[3])") }
        return (id, size)
    }

    private static func fullHash(_ output: String) throws(GitError) -> CommitHash {
        guard output.hasSuffix("\n"), let hash = try? CommitHash(String(output.dropLast())), [40, 64].contains(hash.value.utf8.count) else {
            throw .failed(exitCode: 0, stderr: "Unexpected output from git rev-parse: expected a full commit hash on one line")
        }
        return hash
    }

    private static func batches(_ ids: [CommitHash]) -> [[CommitHash]] {
        stride(from: 0, to: ids.count, by: blobBatch).map { Array(ids[$0..<min($0 + blobBatch, ids.count)]) }
    }

    private static func smallBlobs(in check: String) throws(GitError) -> [CommitHash] {
        var ids: [CommitHash] = []
        for line in check.split(separator: "\n") {
            let fields = line.split(separator: " ")
            guard fields.count == 3, fields[1] == "blob", let size = Int(fields[2]), size <= smallBlobLimit else { continue }
            guard let id = try? CommitHash(String(fields[0])) else {
                throw .failed(exitCode: 0, stderr: "Unexpected output from git cat-file: expected an object id, got \(fields[0])")
            }
            ids.append(id)
        }
        return ids
    }
}
