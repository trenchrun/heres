/// A typed read-only request against the repo a `GitClient` is bound to.
public enum GitRequest: Sendable, Hashable {
    case refs, log(LogScope), commit(CommitHash), changes(CommitHash, Parent)
    case fileDiff(commit: CommitHash, parent: Parent, path: RepoPath, oldPath: RepoPath?, context: DiffContext)
    case blobs([CommitHash]), aheadBehind(RefName), tracks(RefName?)
    case uncommitted(base: CommitHash?), uncommittedDiff(parent: Parent, path: RepoPath, oldPath: RepoPath?, context: DiffContext), untrackedDiff(RepoPath)
    /// A file's bytes at a commit, or in the working tree when `at` is nil.
    case content(at: CommitHash?, path: RepoPath)
}

/// How much of a file a patch holds around its changes.
public enum DiffContext: Sendable, Hashable {
    case hunks, wholeFile
}

/// A user-started action that writes to the repo a `GitClient` is bound to.
public enum RepoAction: Sendable, Hashable {
    case fetch, pull, download(CommitHash, Parent)
}

/// The raw stdout of a request's git commands by output key, with the commit cap for a log.
public struct GitResponse: Sendable, Codable, Equatable {
    public let outputs: [String: String]
    public let limit: Int?

    public init(outputs: [String: String], limit: Int? = nil) {
        self.outputs = outputs
        self.limit = limit
    }
}
