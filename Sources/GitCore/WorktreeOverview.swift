import Foundation

/// A repository's worktrees against its detected base, as the page, `heres worktrees` and `read_worktrees` show them.
public struct WorktreeOverview: Sendable, Equatable {
    public let base: WorktreeBase?
    public let commonDir: String
    /// One entry per worktree in `worktree list` order, without bare entries.
    public let entries: [WorktreeEntry]

    public init(base: WorktreeBase?, commonDir: String, entries: [WorktreeEntry]) {
        self.base = base
        self.commonDir = commonDir
        self.entries = entries
    }

    /// The overview as the bridge and the CLI hand it on.
    public var json: JSONValue {
        .object(["base": base?.json ?? .null, "commonDir": .string(commonDir), "worktrees": .array(entries.map(\.json))])
    }
}

/// The branch the worktrees are measured against: origin/HEAD's target, else main, else master.
public struct WorktreeBase: Sendable, Equatable {
    /// The full ref name, such as `refs/remotes/origin/main`.
    public let ref: String
    /// The ref name without `refs/remotes/` or `refs/heads/`, such as `origin/main`.
    public let name: String
    public let commit: CommitHash

    public init(ref: String, name: String, commit: CommitHash) {
        self.ref = ref
        self.name = name
        self.commit = commit
    }
}

/// One worktree of the overview: its list fields and uncommitted count, and what a full read adds.
public struct WorktreeEntry: Sendable, Equatable {
    /// The worktree as listed; a locked one whose folder is gone counts as prunable.
    public let worktree: Worktree
    public let isMain: Bool
    /// The paths `git status` lists; nil when prunable or failed.
    public let uncommitted: Int?
    /// The branch's `branch.<name>.description`; set only by a full read, as are the fields below.
    public let description: String?
    /// The branch's upstream is configured, but its ref is missing.
    public let upstreamGone: Bool
    /// The later of HEAD's commit time and the newest modification among the uncommitted paths, in seconds since 1970.
    public let lastActivity: Int?
    public let comparison: WorktreeComparison?
    public let overlaps: [WorktreeOverlap]
    public let hints: [WorktreeHint]
    /// Git's message when the worktree's reads failed; its other read fields are then nil.
    public let error: String?

    public init(
        worktree: Worktree, isMain: Bool, uncommitted: Int?, description: String?, upstreamGone: Bool, lastActivity: Int?,
        comparison: WorktreeComparison?, overlaps: [WorktreeOverlap], hints: [WorktreeHint], error: String?
    ) {
        self.worktree = worktree
        self.isMain = isMain
        self.uncommitted = uncommitted
        self.description = description
        self.upstreamGone = upstreamGone
        self.lastActivity = lastActivity
        self.comparison = comparison
        self.overlaps = overlaps
        self.hints = hints
        self.error = error
    }
}

/// Another unmerged worktree whose changes since the base share paths with this one's: its top level and the shared paths, sorted.
public struct WorktreeOverlap: Sendable, Equatable {
    public let path: String
    public let paths: [String]

    public init(path: String, paths: [String]) {
        self.path = path
        self.paths = paths
    }
}

/// A command to copy that cleans up a linked worktree, run from any folder.
public struct WorktreeHint: Sendable, Equatable {
    public enum Kind: String, Sendable { case remove, unlock, prune }

    public let kind: Kind
    public let command: String

    public init(kind: Kind, command: String) {
        self.kind = kind
        self.command = command
    }
}

extension GitClient {
    private static let concurrentStates = 4

    /// Reads the overview, `full` adding activity, comparisons, overlaps and hints; throws only when the list or a repository-level read fails.
    public func worktreeOverview(full: Bool) async throws(GitError) -> WorktreeOverview {
        let base = try Self.base(parsing: try await git(.baseRefs))
        let listed = try await worktrees()
        let worktrees = listed.filter { !$0.isBare }.map(Self.markingGoneFolder)
        let live = worktrees.filter { !$0.isPrunable }
        var descriptions: [String: String] = [:], gone: Set<String> = [], times: [CommitHash: Int] = [:]
        if full {
            descriptions = try Self.descriptions(parsing: try await git(.branchDescriptions))
            let branches = live.compactMap { $0.branch.flatMap { try? RefName($0) } }
            if !branches.isEmpty { gone = try Self.goneUpstreams(parsing: try await git(.upstreamTracks(branches))) }
            var seen: Set<CommitHash> = []
            let heads = live.compactMap(\.head).filter { seen.insert($0).inserted }
            if !heads.isEmpty { times = try Self.times(parsing: try await git(.headTimes(heads))) }
        }
        let states = await states(of: live, base: full ? base?.commit : nil, full: full)

        let compared = worktrees.compactMap { worktree -> (root: String, paths: [String])? in
            guard case .success(let state) = states[worktree.root], let comparison = state.comparison, comparison.mergeBase != nil,
                  comparison.merged == nil
            else { return nil }
            return (worktree.root, comparison.paths)
        }
        let entries = worktrees.enumerated().map { index, worktree in
            let isMain = index == 0 && listed.first?.isBare == false
            var state: WorktreeState?, error: String?
            switch states[worktree.root] {
            case .success(let read): state = read
            case .failure(let failure): error = Self.message(failure)
            case nil: break
            }
            let read = full && state != nil
            let paths = Set(compared.first { $0.root == worktree.root }?.paths ?? [])
            return WorktreeEntry(
                worktree: worktree, isMain: isMain, uncommitted: state?.uncommitted,
                description: read ? worktree.branch.flatMap { descriptions[$0] } : nil,
                upstreamGone: read && worktree.branch.map(gone.contains) == true,
                lastActivity: read ? [worktree.head.flatMap { times[$0] }, state?.modified].compactMap { $0 }.max() : nil,
                comparison: state?.comparison,
                overlaps: paths.isEmpty ? [] : compared.compactMap { other in
                    let shared = paths.intersection(other.paths)
                    return other.root == worktree.root || shared.isEmpty ? nil : WorktreeOverlap(path: other.root, paths: shared.sorted())
                },
                hints: full && !isMain ? Self.hints(for: worktree, state: state, commonDir: repo.commonDir) : [],
                error: error
            )
        }
        return WorktreeOverview(base: base, commonDir: repo.commonDir, entries: entries)
    }

    /// The client's own worktree's last activity in seconds since 1970, as the overview's `lastActivity`; nil when it has none.
    public func activity() async throws(GitError) -> Int? {
        let key = RepoKey(root: repo.root)
        guard let worktree = try await worktrees().first(where: { RepoKey(root: $0.root) == key }) else {
            throw .failed(exitCode: 0, stderr: "git worktree list doesn't list \(repo.root).")
        }
        let state = try await state(of: worktree, base: nil, full: true)
        var time: Int?
        if let head = worktree.head { time = try Self.times(parsing: try await git(.headTimes([head])))[head] }
        return [time, state.modified].compactMap { $0 }.max()
    }

    /// The best merge base of the detected base and this worktree's HEAD; throws `failed` saying why there is none.
    public func workBase() async throws(GitError) -> CommitHash {
        guard let base = try Self.base(parsing: try await git(.baseRefs)) else {
            throw .failed(exitCode: 0, stderr: "No base branch: origin/HEAD, main and master don't exist.")
        }
        guard let head = try await resolveCommit(try Revision("HEAD")) else { throw .failed(exitCode: 0, stderr: "HEAD has no commits yet.") }
        guard let mergeBase = try await mergeBases(base.commit, head).first else {
            throw .failed(exitCode: 0, stderr: "\(base.name) and HEAD have no merge base.")
        }
        return mergeBase
    }

    private func states(of worktrees: [Worktree], base: CommitHash?, full: Bool) async -> [String: Result<WorktreeState, GitError>] {
        await withTaskGroup(of: (String, Result<WorktreeState, GitError>).self) { group in
            var results: [String: Result<WorktreeState, GitError>] = [:]
            for (index, worktree) in worktrees.enumerated() {
                if index >= Self.concurrentStates, let (root, result) = await group.next() { results[root] = result }
                group.addTask {
                    do throws(GitError) {
                        return (worktree.root, .success(try await state(of: worktree, base: base, full: full)))
                    } catch {
                        return (worktree.root, .failure(error))
                    }
                }
            }
            for await (root, result) in group { results[root] = result }
            return results
        }
    }

    // git never lists a locked worktree as prunable; its missing `.git` is what git checks for an unlocked one
    private static func markingGoneFolder(_ worktree: Worktree) -> Worktree {
        guard worktree.locked != nil, !worktree.isPrunable, !FileManager.default.fileExists(atPath: worktree.root + "/.git") else { return worktree }
        return Worktree(root: worktree.root, isPrunable: true, head: worktree.head, branch: worktree.branch, locked: worktree.locked)
    }

    private static func hints(for worktree: Worktree, state: WorktreeState?, commonDir: String) -> [WorktreeHint] {
        let git = "git -C \(quoted(commonDir)) worktree "
        let unlock = WorktreeHint(kind: .unlock, command: git + "unlock " + quoted(worktree.root))
        if worktree.isPrunable { return [worktree.locked == nil ? WorktreeHint(kind: .prune, command: git + "prune") : unlock] }
        guard state?.comparison?.merged != nil, state?.uncommitted == 0 else { return [] }
        return [worktree.locked == nil ? WorktreeHint(kind: .remove, command: git + "remove " + quoted(worktree.root)) : unlock]
    }

    private static func quoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func message(_ error: GitError) -> String {
        if case .failure(_, let message) = BridgeReply(error) { return message }
        return "\(error)"
    }

    private static func base(parsing output: String) throws(GitError) -> WorktreeBase? {
        var refs: [String: (target: String, commit: CommitHash)] = [:]
        for fields in try fieldLines(output, command: "for-each-ref", expected: "a ref, its symref target and its commit, NUL-separated, on each line") {
            guard let commit = fullHash(fields[2]) else {
                throw malformed("for-each-ref", "a ref, its symref target and its commit, NUL-separated, on each line, got \(fields[2])")
            }
            refs[String(fields[0])] = (String(fields[1]), commit)
        }
        // for-each-ref matches its patterns as prefixes, so only exact names count
        if let origin = refs["refs/remotes/origin/HEAD"], !origin.target.isEmpty { return base(origin.target, origin.commit) }
        return ["refs/heads/main", "refs/heads/master"].lazy.compactMap { ref in refs[ref].map { base(ref, $0.commit) } }.first
    }

    private static func base(_ ref: String, _ commit: CommitHash) -> WorktreeBase {
        let name = ["refs/remotes/", "refs/heads/"].first(where: ref.hasPrefix).map { String(ref.dropFirst($0.count)) } ?? ref
        return WorktreeBase(ref: ref, name: name, commit: commit)
    }

    private static func descriptions(parsing output: String) throws(GitError) -> [String: String] {
        guard output.isEmpty || output.hasSuffix("\u{0}") else { throw malformed("config", "output ending in NUL") }
        var descriptions: [String: String] = [:]
        for record in output.split(separator: "\u{0}") {
            let key = record.prefix { $0 != "\n" }
            guard key.hasPrefix("branch."), key.hasSuffix(".description"), key.count > "branch..description".count else {
                throw malformed("config", "branch.<name>.description keys, got \(key)")
            }
            // a key set without a value has no newline, and no description
            guard key.endIndex < record.endIndex else { continue }
            let name = key.dropFirst("branch.".count).dropLast(".description".count)
            descriptions["refs/heads/" + name] = String(record[record.index(after: key.endIndex)...])
        }
        return descriptions
    }

    private static func goneUpstreams(parsing output: String) throws(GitError) -> Set<String> {
        let lines = try fieldLines(output, command: "for-each-ref", expected: "a branch, its upstream and its tracking state, NUL-separated, on each line")
        return Set(lines.filter { $0[2] == "gone" }.map { String($0[0]) })
    }

    private static func times(parsing output: String) throws(GitError) -> [CommitHash: Int] {
        var times: [CommitHash: Int] = [:]
        for fields in try fieldLines(output, command: "log", expected: "a commit and its time, NUL-separated, on each line", count: 2) {
            guard let hash = fullHash(fields[0]), let seconds = Int(fields[1]) else {
                throw malformed("log", "a commit and its time, NUL-separated, on each line, got \(fields[0])")
            }
            times[hash] = seconds
        }
        return times
    }

    static func fieldLines(_ output: String, command: String, expected: String, count: Int = 3) throws(GitError) -> [[Substring]] {
        var lines = output.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.removeLast().isEmpty else { throw malformed(command, expected) }
        let fields = lines.map { $0.split(separator: "\u{0}", omittingEmptySubsequences: false) }
        guard fields.allSatisfy({ $0.count == count }) else { throw malformed(command, expected) }
        return fields
    }
}

extension BridgeReply {
    /// Reads a client's worktree overview and replies `{ overview }`, or with its error.
    public static func worktrees(full: Bool, on client: GitClient) async -> BridgeReply {
        do throws(GitError) {
            return .success(["overview": try await client.worktreeOverview(full: full).json])
        } catch {
            return BridgeReply(error)
        }
    }
}

extension BridgeReply {
    /// Reads a client's own worktree's last activity and replies `{ lastActivity }`, a number or null, or with its error.
    public static func activity(on client: GitClient) async -> BridgeReply {
        do throws(GitError) {
            return .success(["lastActivity": try await client.activity().map { .number(Double($0)) } ?? .null])
        } catch {
            return BridgeReply(error)
        }
    }
}

extension WorktreeBase {
    var json: JSONValue {
        .object(["ref": .string(ref), "name": .string(name), "commit": .string(commit.value)])
    }
}

extension WorktreeEntry {
    fileprivate var json: JSONValue {
        .object([
            "path": .string(worktree.root), "main": .bool(isMain), "branch": worktree.branch.map(JSONValue.string) ?? .null,
            "head": worktree.head.map { .string($0.value) } ?? .null, "locked": worktree.locked.map(JSONValue.string) ?? .null,
            "prunable": .bool(worktree.isPrunable), "uncommitted": uncommitted.map { .number(Double($0)) } ?? .null,
            "description": description.map(JSONValue.string) ?? .null, "upstreamGone": .bool(upstreamGone),
            "lastActivity": lastActivity.map { .number(Double($0)) } ?? .null, "comparison": comparison?.json ?? .null,
            "overlaps": .array(overlaps.map { .object(["path": .string($0.path), "paths": .array($0.paths.map(JSONValue.string))]) }),
            "hints": .array(hints.map { .object(["kind": .string($0.kind.rawValue), "command": .string($0.command)]) }),
            "error": error.map(JSONValue.string) ?? .null,
        ])
    }
}

extension WorktreeComparison {
    fileprivate var json: JSONValue {
        .object([
            "ahead": .number(Double(ahead)), "behind": .number(Double(behind)), "mergeBase": mergeBase.map { .string($0.value) } ?? .null,
            "files": .number(Double(files)), "paths": .array(paths.map(JSONValue.string)), "merged": merged?.json ?? .null,
        ])
    }
}

extension WorktreeMerge {
    var json: JSONValue {
        switch self {
        case .ancestor: .object(["by": .string("ancestry")])
        case .content(let commit): .object(["by": .string("content"), "commit": .string(commit.value)])
        }
    }
}
