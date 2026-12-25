/// A typed read-only request against the repo a `GitClient` is bound to.
public enum GitRequest: Sendable, Hashable {
    case refs, log(LogScope), commit(CommitHash), changes(CommitHash, Parent)
    case fileDiff(commit: CommitHash, parent: Parent, path: RepoPath, oldPath: RepoPath?, context: DiffContext)
    case blobs([CommitHash]), aheadBehind(RefName), tracks(RefName?)
    case uncommitted(base: CommitHash?), uncommittedDiff(parent: Parent, path: RepoPath, oldPath: RepoPath?, context: DiffContext), untrackedDiff(RepoPath)
    /// A file's bytes at a commit, or in the working tree when `at` is nil.
    case content(at: CommitHash?, path: RepoPath)
    /// The entries of a few paths at a commit, or the sizes of those that are regular files in the working tree when `at` is nil.
    case entries(at: CommitHash?, paths: [RepoPath])
    /// The files under a folder, nil for the top level, that contain any of the names, at a commit or in the working tree when `at` is nil.
    case mentions(at: CommitHash?, root: RepoPath?, names: [String])
    /// The paths of the files under a few folders at a commit, without the folders it lacks.
    case siteFiles(at: CommitHash, folders: [RepoPath])
    /// Every Heres version in the repository, newest first.
    case versions
    /// The commits on any branch or HEAD, committed since a Unix time in seconds, whose messages hold a review's reply lines.
    case commitReplies(code: ReviewCode, since: Int)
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
