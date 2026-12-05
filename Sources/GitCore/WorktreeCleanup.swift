import Foundation

/// A worktree to remove, with the HEAD the page showed for it (nil when unborn).
public struct WorktreeTarget: Sendable, Equatable {
    public let path: String
    public let head: CommitHash?

    public init(path: String, head: CommitHash?) {
        self.path = path
        self.head = head
    }
}

/// A local branch to delete (`refs/heads/…`), with the tip the page showed for it.
public struct BranchTarget: Sendable, Equatable {
    public let name: RefName
    public let tip: CommitHash

    /// Throws `invalidRequest` for a name outside `refs/heads/`.
    public init(name: RefName, tip: CommitHash) throws(GitError) {
        guard name.value.hasPrefix("refs/heads/") else { throw .invalidRequest(field: "name", reason: "expected a local branch under refs/heads/") }
        self.name = name
        self.tip = tip
    }

    /// The name without `refs/heads/`.
    public var shortName: String {
        String(name.value.dropFirst("refs/heads/".count))
    }
}

/// One Clean Up run: its worktrees are removed first, then its branches deleted.
public struct CleanupRequest: Sendable, Equatable {
    public let worktrees: [WorktreeTarget]
    public let branches: [BranchTarget]

    public init(worktrees: [WorktreeTarget], branches: [BranchTarget]) {
        self.worktrees = worktrees
        self.branches = branches
    }
}

/// Each item's outcome in the request's order: nil when it was removed, else why not.
public struct CleanupResult: Sendable, Equatable {
    public let worktrees: [String?]
    public let branches: [String?]

    public init(worktrees: [String?], branches: [String?]) {
        self.worktrees = worktrees
        self.branches = branches
    }
}

extension GitClient {
    /// Removes a linked worktree still listed as the page showed it; throws `failed` with the reason or git's message.
    public func removeWorktree(_ target: WorktreeTarget) async throws(GitError) {
        let list = try await worktrees(), key = RepoKey(root: target.path)
        guard let index = list.firstIndex(where: { $0.root == target.path || RepoKey(root: $0.root) == key }), !list[index].isBare else {
            throw Self.refusal("\(target.path) isn't a worktree of this repository anymore.")
        }
        let worktree = list[index], name = URL(fileURLWithPath: worktree.root).lastPathComponent
        guard index > 0 else { throw Self.refusal("The main worktree can't be removed.") }
        guard RepoKey(root: worktree.root) != RepoKey(root: repo.root) else { throw Self.refusal("The worktree this page shows can't be removed from it.") }
        if let reason = worktree.locked { throw Self.refusal(reason.isEmpty ? "\(name) is locked." : "\(name) is locked: \(reason).") }
        guard worktree.head == target.head else { throw Self.refusal("\(name)'s HEAD moved since the list was read.") }
        _ = try await gitInCommonDir(.removeWorktree(worktree.root))
    }

    /// Deletes a local branch still at the tip the page showed; throws `failed` with the reason or git's message.
    public func deleteBranch(_ target: BranchTarget) async throws(GitError) {
        guard let tip = try await resolveCommit(try Revision(target.name.value)) else { throw Self.refusal("\(target.shortName) no longer exists.") }
        guard tip == target.tip else { throw Self.refusal("\(target.shortName) moved to \(tip.value.prefix(7)) since the list was read.") }
        _ = try await gitInCommonDir(.deleteBranch(target.name))
    }

    /// Runs the removals, then the deletions, one at a time; a failure doesn't stop the rest.
    public func cleanUp(_ request: CleanupRequest) async -> CleanupResult {
        var worktrees: [String?] = [], branches: [String?] = []
        for target in request.worktrees {
            do throws(GitError) {
                try await removeWorktree(target)
                worktrees.append(nil)
            } catch {
                worktrees.append(Self.message(error))
            }
        }
        for target in request.branches {
            do throws(GitError) {
                try await deleteBranch(target)
                branches.append(nil)
            } catch {
                branches.append(Self.message(error))
            }
        }
        return CleanupResult(worktrees: worktrees, branches: branches)
    }

    // the hints run git from the common dir too, so a removal never depends on the worktree it runs in
    private func gitInCommonDir(_ command: GitCommand) async throws(GitError) -> String {
        try await runner.run(command, in: URL(fileURLWithPath: repo.commonDir, isDirectory: true))
    }

    private static func refusal(_ reason: String) -> GitError {
        .failed(exitCode: 0, stderr: reason)
    }

    private static func message(_ error: GitError) -> String {
        guard case .failure(_, let message) = BridgeReply(error) else { return "\(error)" }
        return message
    }
}
