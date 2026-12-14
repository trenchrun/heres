import Foundation

/// A live worktree's uncommitted paths and their newest change, and its comparison with a base when one was asked for.
public struct WorktreeState: Sendable, Equatable {
    /// The records `git status` lists: staged, unstaged, conflicted and untracked paths.
    public let uncommitted: Int
    /// The newest modification time among up to 1,000 of those paths, in seconds since 1970; nil when none exists.
    public let modified: Int?
    public let comparison: WorktreeComparison?

    public init(uncommitted: Int, modified: Int?, comparison: WorktreeComparison?) {
        self.uncommitted = uncommitted
        self.modified = modified
        self.comparison = comparison
    }
}

/// A worktree's HEAD and working tree against a base commit.
public struct WorktreeComparison: Sendable, Equatable {
    public let ahead: Int
    public let behind: Int
    /// The best merge base; nil for unrelated histories, which leave `files` at 0, `paths` empty and `merged` nil.
    public let mergeBase: CommitHash?
    /// The changes from the merge base to the working tree, a rename or copy counting once.
    public let files: Int
    /// Their paths, a rename's or copy's old path included, sorted and without duplicates.
    public let paths: [String]
    public let merged: WorktreeMerge?

    public init(ahead: Int, behind: Int, mergeBase: CommitHash?, files: Int, paths: [String], merged: WorktreeMerge?) {
        self.ahead = ahead
        self.behind = behind
        self.mergeBase = mergeBase
        self.files = files
        self.paths = paths
        self.merged = merged
    }
}

/// How a worktree's branch is merged into the base.
public enum WorktreeMerge: Sendable, Equatable {
    /// HEAD is an ancestor of the base.
    case ancestor
    /// The newest first-parent base commit since the merge base that holds HEAD's version of every path the branch changed.
    case content(CommitHash)
}

extension GitClient {
    private static let modifiedPathLimit = 1_000
    private static let mergedPathLimit = 1_000

    /// Reads a live worktree of this repository in its folder; `full` adds modification times, and a base adds the comparison.
    public func state(of worktree: Worktree, base: CommitHash?, full: Bool) async throws(GitError) -> WorktreeState {
        let folder = URL(fileURLWithPath: worktree.root, isDirectory: true)
        let status = try StatusRecord.list(parsing: try await runner.run(.uncommittedStatus, in: folder))
        guard full else { return WorktreeState(uncommitted: status.count, modified: nil, comparison: nil) }
        let dates = status.prefix(Self.modifiedPathLimit).compactMap { record in
            (try? RepoPath(record.path)).flatMap { Self.attributes(of: $0, in: folder)?[.modificationDate] as? Date }
        }
        var comparison: WorktreeComparison?
        if let base, let head = worktree.head { comparison = try await compare(head, with: base, status: status, in: folder) }
        return WorktreeState(
            uncommitted: status.count, modified: dates.max().map { Int($0.timeIntervalSince1970.rounded(.down)) }, comparison: comparison
        )
    }

    private func compare(_ head: CommitHash, with base: CommitHash, status: [StatusRecord], in folder: URL) async throws(GitError) -> WorktreeComparison {
        let mergeBase = try await mergeBases(base, head).first
        let (ahead, behind) = try Self.counts(try await runner.run(.commitCounts(head: head, base: base), in: folder))
        guard let mergeBase else { return WorktreeComparison(ahead: ahead, behind: behind, mergeBase: nil, files: 0, paths: [], merged: nil) }

        let branchPaths = try Self.paths(try await runner.run(.changedPaths(base: mergeBase, head: .commit(head), emptyTree: emptyTree), in: folder))
        let diffIndex = try await runner.run(.uncommittedChanges(base: .commit(mergeBase), emptyTree: emptyTree), in: folder)
        let listed = Set(status.filter { $0.kind != .untracked }.map(\.path)).union(branchPaths)
        // the range rule of the uncommitted request: counted changes that status lists or HEAD changed since the merge base, and the untracked paths
        let changes = try CountedChange.list(parsing: diffIndex).filter { listed.contains($0.path) }
        let untracked = status.filter { $0.kind == .untracked }.map(\.path)
        let paths = Set(changes.flatMap { [$0.path] + [$0.oldPath].compactMap { $0 } } + untracked).sorted()
        let merged: WorktreeMerge? = if ahead == 0 {
            .ancestor
        } else {
            try await mergedByContent(head, base: base, mergeBase: mergeBase, branchPaths: branchPaths, in: folder)
        }
        return WorktreeComparison(ahead: ahead, behind: behind, mergeBase: mergeBase, files: changes.count + untracked.count, paths: paths, merged: merged)
    }

    func mergedByContent(
        _ head: CommitHash, base: CommitHash, mergeBase: CommitHash, branchPaths: [String], in folder: URL
    ) async throws(GitError) -> WorktreeMerge? {
        guard (1...Self.mergedPathLimit).contains(branchPaths.count) else { return nil }
        var paths: [RepoPath] = []
        for path in branchPaths {
            guard let repoPath = try? RepoPath(path) else { throw Self.malformed("diff-tree", "paths relative to the top level, got \(path)") }
            paths.append(repoPath)
        }
        let candidates = try Self.candidates(try await runner.run(.mergedCandidates(base: base, mergeBase: mergeBase, paths: paths), in: folder))
        guard !candidates.isEmpty else { return nil }
        let differing = try Self.differing(try await runner.run(.candidateDiffs(candidates, head: head, paths: paths), in: folder))
        return candidates.first { !differing.contains($0) }.map(WorktreeMerge.content)
    }

    private static func counts(_ output: String) throws(GitError) -> (ahead: Int, behind: Int) {
        let fields = output.dropLast().split(separator: "\t", omittingEmptySubsequences: false)
        guard output.hasSuffix("\n"), fields.count == 2, let ahead = Int(fields[0]), let behind = Int(fields[1]), ahead >= 0, behind >= 0 else {
            throw malformed("rev-list", "the commits only HEAD has and only the base has, tab-separated on one line")
        }
        return (ahead, behind)
    }

    static func paths(_ output: String) throws(GitError) -> [String] {
        guard output.isEmpty || output.hasSuffix("\u{0}") else { throw malformed("diff-tree", "paths, each followed by NUL") }
        return output.split(separator: "\u{0}", omittingEmptySubsequences: false).dropLast().map(String.init)
    }

    private static func candidates(_ output: String) throws(GitError) -> [CommitHash] {
        let lines = output.split(separator: "\n", omittingEmptySubsequences: false)
        let expected = "at most \(GitCommand.mergedCandidateLimit) full commit hashes, one per line"
        guard lines.last == "", lines.count - 1 <= GitCommand.mergedCandidateLimit else { throw malformed("rev-list", expected) }
        var hashes: [CommitHash] = []
        for line in lines.dropLast() {
            guard let hash = fullHash(line) else { throw malformed("rev-list", expected) }
            hashes.append(hash)
        }
        return hashes
    }

    private static func differing(_ output: String) throws(GitError) -> Set<CommitHash> {
        var tokens = output.split(separator: "\u{0}", omittingEmptySubsequences: false)[...]
        guard tokens.popLast() == "" else { throw malformed("diff-tree", "output ending in NUL") }
        var differing: Set<CommitHash> = []
        while let token = tokens.popFirst() {
            if token.hasPrefix(":") {
                guard tokens.popFirst() != nil else { throw malformed("diff-tree", "a path after the raw entry \(token)") }
            } else {
                guard let hash = fullHash(token) else { throw malformed("diff-tree", "a commit hash or a raw entry, got \(token)") }
                differing.insert(hash)
            }
        }
        return differing
    }

    static func fullHash(_ text: Substring) -> CommitHash? {
        guard [40, 64].contains(text.utf8.count) else { return nil }
        return try? CommitHash(String(text))
    }

    static func malformed(_ command: String, _ expected: String) -> GitError {
        .failed(exitCode: 0, stderr: "Unexpected output from git \(command): expected \(expected)")
    }
}

/// One record of `status --porcelain=v2 -z --no-renames`: a tracked, conflicted or untracked path.
struct StatusRecord: Equatable {
    enum Kind { case tracked, conflicted, untracked }

    let kind: Kind
    let path: String

    /// Reads the records, a nested repository's `dir/` as `dir`; throws `failed` naming what was expected.
    static func list(parsing output: String) throws(GitError) -> [StatusRecord] {
        let expected = "a status record \"1 …\", \"u …\" or \"? <path>\""
        var records = output.split(separator: "\u{0}", omittingEmptySubsequences: false)
        guard records.removeLast().isEmpty else { throw GitClient.malformed("status", "output ending in NUL") }
        var list: [StatusRecord] = []
        for record in records {
            // the path follows the record's fixed fields, and may itself hold spaces
            let (kind, fixed): (Kind, Int)
            switch record.first {
            case "1": (kind, fixed) = (.tracked, 8)
            case "u": (kind, fixed) = (.conflicted, 10)
            case "?": (kind, fixed) = (.untracked, 1)
            default: throw GitClient.malformed("status", "\(expected), got \(record)")
            }
            let fields = record.split(separator: " ", maxSplits: fixed, omittingEmptySubsequences: false)
            guard fields.count == fixed + 1, fields[0].count == 1, !fields[fixed].isEmpty else {
                throw GitClient.malformed("status", "\(expected), got \(record)")
            }
            let path = fields[fixed]
            list.append(StatusRecord(kind: kind, path: String(kind == .untracked && path.hasSuffix("/") ? path.dropLast() : path)))
        }
        return list
    }
}

/// A file of a `--raw --numstat -z` diff that has line counts: its status, path, old side, and a rename's or copy's old path.
struct CountedChange: Equatable {
    let status: Character
    let path: String
    let oldPath: String?
    let oldMode: String, oldBlob: String

    /// Reads the raw entries that a numstat entry counts; throws `failed` naming what was expected.
    static func list(parsing output: String) throws(GitError) -> [CountedChange] {
        var tokens = output.split(separator: "\u{0}", omittingEmptySubsequences: false)[...]
        guard tokens.popLast() == "" else { throw GitClient.malformed("diff-index", "output ending in NUL") }
        var changes: [CountedChange] = []
        while let entry = tokens.first, entry.hasPrefix(":") {
            tokens.removeFirst()
            let fields = entry.split(separator: " ")
            guard fields.count == 5, let status = fields[4].first, "AMDRCT".contains(status) else {
                throw GitClient.malformed("diff-index", "a raw entry \":<mode> <mode> <blob> <blob> <status>\", got \(entry)")
            }
            let paired = status == "R" || status == "C"
            guard let path = tokens.popFirst(), !paired || !tokens.isEmpty else {
                throw GitClient.malformed("diff-index", "the paths of the raw entry \(entry)")
            }
            let (oldMode, oldBlob) = (String(fields[0].dropFirst()), String(fields[2]))
            let (newPath, oldPath) = paired ? (String(tokens.removeFirst()), String(path)) : (String(path), nil)
            changes.append(CountedChange(status: status, path: newPath, oldPath: oldPath, oldMode: oldMode, oldBlob: oldBlob))
        }

        var counted: Set<String> = []
        while let entry = tokens.popFirst() {
            let fields = entry.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            let isCount = { (field: Substring) in field == "-" || (!field.isEmpty && field.utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }) }
            guard fields.count == 3, isCount(fields[0]), isCount(fields[1]) else {
                throw GitClient.malformed("diff-index", "a numstat entry \"<added>\\t<deleted>\\t<path>\", got \(entry)")
            }
            // a rename or copy leaves the path empty and follows it with the old and new paths
            guard fields[2].isEmpty else {
                counted.insert(String(fields[2]))
                continue
            }
            guard tokens.popFirst() != nil, let path = tokens.popFirst() else {
                throw GitClient.malformed("diff-index", "the old and new paths after a numstat entry with an empty path")
            }
            counted.insert(String(path))
        }
        let unmatched = counted.subtracting(changes.map(\.path))
        guard unmatched.isEmpty else { throw GitClient.malformed("diff-index", "a raw entry for \(unmatched.sorted()[0])") }
        return changes.filter { counted.contains($0.path) }
    }
}
