import Foundation

/// What Clean Up can remove, against the detected base; `unchecked` counts unmerged branches past the content check's cap.
public struct CleanupCandidates: Sendable, Equatable {
    public let base: WorktreeBase?
    /// In `worktree list` order.
    public let worktrees: [CleanupWorktree]
    /// In name order.
    public let branches: [CleanupBranch]
    public let unchecked: Int

    public init(base: WorktreeBase?, worktrees: [CleanupWorktree], branches: [CleanupBranch], unchecked: Int) {
        self.base = base
        self.worktrees = worktrees
        self.branches = branches
        self.unchecked = unchecked
    }

    /// The candidates as the bridge hands them on.
    public var json: JSONValue {
        .object([
            "base": base?.json ?? .null, "worktrees": .array(worktrees.map(\.json)), "branches": .array(branches.map(\.json)),
            "unchecked": .number(Double(unchecked)),
        ])
    }
}

/// A linked worktree Clean Up can remove: merged, clean and unlocked; clean and unlocked with its upstream gone; or unlocked with its folder gone.
public struct CleanupWorktree: Sendable, Equatable {
    /// `unmerged` counts HEAD's commits the base lacks; nil without a base.
    public enum Reason: Sendable, Equatable { case merged(WorktreeMerge), folderMissing, upstreamGone(upstream: String, unmerged: Int?) }

    public let path: String
    public let branch: String?
    public let head: CommitHash?
    public let reason: Reason

    public init(path: String, branch: String?, head: CommitHash?, reason: Reason) {
        self.path = path
        self.branch = branch
        self.head = head
        self.reason = reason
    }
}

/// A local branch Clean Up can delete; `worktree` names the listed worktree that has it checked out and must go first.
public struct CleanupBranch: Sendable, Equatable {
    /// `unmerged` counts the tip's commits the base lacks; nil without a base.
    public enum Reason: Sendable, Equatable { case merged(WorktreeMerge), upstreamGone(upstream: String, unmerged: Int?) }

    /// The full ref name, such as `refs/heads/feature/x`.
    public let name: String
    public let tip: CommitHash
    public let reason: Reason
    public let worktree: String?

    public init(name: String, tip: CommitHash, reason: Reason, worktree: String?) {
        self.name = name
        self.tip = tip
        self.reason = reason
        self.worktree = worktree
    }
}

extension GitClient {
    private struct BranchTip: Sendable {
        let name: String, tip: CommitHash, upstream: String, upstreamGone: Bool, time: Int
    }

    private static let contentCheckLimit = 100
    private static let concurrentContentChecks = 4

    /// Reads the candidates; throws only when the base, the worktree list or a repository-level read fails.
    public func cleanupCandidates() async throws(GitError) -> CleanupCandidates {
        let overview = try await worktreeOverview(full: true)
        let base = overview.base
        let allTips = try Self.branchTips(parsing: try await git(.branchTips))
        let goneUpstreams = Dictionary(allTips.filter(\.upstreamGone).map { ($0.name, $0.upstream) }) { first, _ in first }
        let worktrees = overview.entries.compactMap { Self.candidate($0, goneUpstreams: goneUpstreams) }
        let removed = Set(worktrees.map(\.path))
        var excluded: Set<String> = ["refs/heads/main", "refs/heads/master"]
        if let base { excluded.insert(Self.ownBranch(of: base)) }
        for entry in overview.entries where !removed.contains(entry.worktree.root) {
            if let branch = entry.worktree.branch { excluded.insert(branch) }
        }
        let tied = Dictionary(worktrees.compactMap { worktree in worktree.branch.map { ($0, worktree) } }) { first, _ in first }
        let tips = allTips.filter { !excluded.contains($0.name) && $0.upstream != base?.ref }

        var merges: [String: WorktreeMerge] = [:], unchecked = 0
        if let base {
            let ancestors = try Self.refNames(parsing: try await git(.mergedBranches(into: base.commit)))
            var unmerged: [BranchTip] = []
            for tip in tips {
                if ancestors.contains(tip.name) {
                    merges[tip.name] = .ancestor
                } else if case .merged(let merge)? = tied[tip.name]?.reason {
                    merges[tip.name] = merge
                } else if case .upstreamGone? = tied[tip.name]?.reason {
                    continue
                } else {
                    unmerged.append(tip)
                }
            }
            unmerged.sort { $0.time > $1.time }
            unchecked = max(0, unmerged.count - Self.contentCheckLimit)
            let checked = unmerged.prefix(Self.contentCheckLimit)
            let merged = try await self.merges(of: checked.map(\.tip), into: base.commit)
            for tip in checked { merges[tip.name] = merged[tip.tip] }
        }

        var branches: [CleanupBranch] = []
        for tip in tips {
            let reason: CleanupBranch.Reason
            if let merge = merges[tip.name] {
                reason = .merged(merge)
            } else if case .upstreamGone(let upstream, let unmerged)? = tied[tip.name]?.reason {
                reason = .upstreamGone(upstream: upstream, unmerged: unmerged)
            } else if tip.upstreamGone {
                let count = if let base { try Self.count(try await git(.unmergedCount(tip: tip.tip, base: base.commit))) } else { nil as Int? }
                reason = .upstreamGone(upstream: tip.upstream, unmerged: count)
            } else {
                continue
            }
            branches.append(CleanupBranch(name: tip.name, tip: tip.tip, reason: reason, worktree: tied[tip.name]?.path))
        }
        return CleanupCandidates(base: base, worktrees: worktrees, branches: branches, unchecked: unchecked)
    }

    /// The tips each base holds, in the order asked: its ancestors, and those whose changes one of its first-parent commits holds.
    public func combinedDrafts(bases: [CommitHash], tips: [CommitHash]) async throws(GitError) -> [CommitHash: [CommitHash]] {
        var combined: [CommitHash: [CommitHash]] = [:]
        for base in bases {
            let merged = try await merges(of: tips, into: base)
            combined[base] = tips.filter { merged[$0] != nil }
        }
        return combined
    }

    private func merges(of tips: [CommitHash], into base: CommitHash) async throws(GitError) -> [CommitHash: WorktreeMerge] {
        let results = await withTaskGroup(of: (CommitHash, Result<WorktreeMerge?, GitError>).self) { group in
            var results: [(CommitHash, Result<WorktreeMerge?, GitError>)] = []
            for (index, tip) in tips.enumerated() {
                if index >= Self.concurrentContentChecks, let result = await group.next() { results.append(result) }
                group.addTask {
                    do throws(GitError) {
                        return (tip, .success(try await merge(of: tip, into: base)))
                    } catch {
                        return (tip, .failure(error))
                    }
                }
            }
            for await result in group { results.append(result) }
            return results
        }
        var merges: [CommitHash: WorktreeMerge] = [:]
        for (tip, result) in results {
            if let merge = try result.get() { merges[tip] = merge }
        }
        return merges
    }

    // the overview's check, on a tip instead of a worktree's HEAD
    private func merge(of tip: CommitHash, into base: CommitHash) async throws(GitError) -> WorktreeMerge? {
        guard let mergeBase = try await mergeBases(base, tip).first else { return nil }
        if mergeBase == tip { return .ancestor }
        let paths = try Self.paths(try await git(.changedPaths(base: mergeBase, head: .commit(tip), emptyTree: emptyTree)))
        let folder = URL(fileURLWithPath: repo.root, isDirectory: true)
        return try await mergedByContent(tip, base: base, mergeBase: mergeBase, branchPaths: paths, in: folder)
    }

    private static func candidate(_ entry: WorktreeEntry, goneUpstreams: [String: String]) -> CleanupWorktree? {
        let reason: CleanupWorktree.Reason
        switch entry.hints.first?.kind {
        case .remove?:
            guard let merge = entry.comparison?.merged else { return nil }
            reason = .merged(merge)
        case .prune?: reason = .folderMissing
        case .unlock?: return nil
        case nil:
            let worktree = entry.worktree
            guard !entry.isMain, let upstream = worktree.branch.flatMap({ goneUpstreams[$0] }), worktree.locked == nil, !worktree.isPrunable,
                  entry.error == nil, entry.uncommitted == 0, entry.comparison?.merged == nil
            else { return nil }
            reason = .upstreamGone(upstream: upstream, unmerged: entry.comparison?.ahead)
        }
        return CleanupWorktree(path: entry.worktree.root, branch: entry.worktree.branch, head: entry.worktree.head, reason: reason)
    }

    // a remote base's own branch is the local one of the same name, as `origin/main`'s is `main`
    private static func ownBranch(of base: WorktreeBase) -> String {
        guard base.ref.hasPrefix("refs/remotes/") else { return base.ref }
        return "refs/heads/" + base.name.drop { $0 != "/" }.dropFirst()
    }

    private static func branchTips(parsing output: String) throws(GitError) -> [BranchTip] {
        let expected = "a branch, its tip, upstream, tracking state and committer time, NUL-separated, on each line"
        return try fieldLines(output, command: "for-each-ref", expected: expected, count: 5).map { fields throws(GitError) in
            guard let tip = fullHash(fields[1]), let time = Int(fields[4]) else { throw malformed("for-each-ref", "\(expected), got \(fields[0])") }
            return BranchTip(name: String(fields[0]), tip: tip, upstream: String(fields[2]), upstreamGone: fields[3] == "gone", time: time)
        }
    }

    private static func refNames(parsing output: String) throws(GitError) -> Set<String> {
        var lines = output.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.removeLast().isEmpty, lines.allSatisfy({ $0.hasPrefix("refs/heads/") }) else {
            throw malformed("for-each-ref", "a branch's ref name on each line")
        }
        return Set(lines.map(String.init))
    }

    private static func count(_ output: String) throws(GitError) -> Int {
        guard output.hasSuffix("\n"), let count = Int(output.dropLast()), count >= 0 else { throw malformed("rev-list", "a count on one line") }
        return count
    }
}

extension BridgeReply {
    /// Reads a client's cleanup candidates and replies `{ candidates }`, or with its error.
    public static func cleanupCandidates(on client: GitClient) async -> BridgeReply {
        do throws(GitError) {
            return .success(["candidates": try await client.cleanupCandidates().json])
        } catch {
            return BridgeReply(error)
        }
    }

    /// Reads which tips each base holds and replies `{ combined: { <base>: [<tip>] } }`, or with its error.
    public static func combinedDrafts(bases: [CommitHash], tips: [CommitHash], on client: GitClient) async -> BridgeReply {
        do throws(GitError) {
            let combined = try await client.combinedDrafts(bases: bases, tips: tips)
            let lists = combined.map { ($0.key.value, JSONValue.array($0.value.map { .string($0.value) })) }
            return .success(["combined": .object(Dictionary(uniqueKeysWithValues: lists))])
        } catch {
            return BridgeReply(error)
        }
    }
}

extension CleanupWorktree {
    fileprivate var json: JSONValue {
        let (reason, merged, upstream, unmerged): (String, JSONValue, JSONValue, JSONValue) = switch self.reason {
        case .merged(let merge): ("merged", merge.json, .null, .null)
        case .folderMissing: ("folderMissing", .null, .null, .null)
        case .upstreamGone(let upstream, let unmerged): ("upstreamGone", .null, .string(upstream), unmerged.map { .number(Double($0)) } ?? .null)
        }
        return .object([
            "path": .string(path), "branch": branch.map(JSONValue.string) ?? .null, "head": head.map { .string($0.value) } ?? .null,
            "reason": .string(reason), "merged": merged, "upstream": upstream, "unmerged": unmerged,
        ])
    }
}

extension CleanupBranch {
    fileprivate var json: JSONValue {
        let (reason, merged, upstream, unmerged): (String, JSONValue, JSONValue, JSONValue) = switch self.reason {
        case .merged(let merge): ("merged", merge.json, .null, .null)
        case .upstreamGone(let upstream, let unmerged): ("upstreamGone", .null, .string(upstream), unmerged.map { .number(Double($0)) } ?? .null)
        }
        return .object([
            "name": .string(name), "tip": .string(tip.value), "reason": .string(reason), "merged": merged, "upstream": upstream, "unmerged": unmerged,
            "worktree": worktree.map(JSONValue.string) ?? .null,
        ])
    }
}
