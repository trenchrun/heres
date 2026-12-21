/// An error from finding git, validating a request, opening a repo or running a git command.
public enum GitError: Error, Equatable, Sendable {
    /// No candidate path was an executable file.
    case gitNotFound(searched: [String])
    /// Only Apple's git stub was found, and no developer folder behind it holds git.
    case developerToolsMissing
    /// A request value failed validation.
    case invalidRequest(field: String, reason: String)
    /// The path is not inside a git work tree.
    case notARepository(path: String)
    /// The path is a bare repository, which has no work tree.
    case bareRepository(path: String)
    /// The command ran past the runner's timeout and was killed.
    case timeout
    /// The command's output passed the runner's output limit and the command was killed.
    case outputTooLarge
    /// The command could not run, exited with a code it doesn't allow, or printed output that couldn't be read.
    case failed(exitCode: Int32, stderr: String)
    /// A read needed objects a partial clone hasn't downloaded, and reads may not fetch them.
    case contentsNotDownloaded
    /// The folder has more files, or more bytes of them, than Heres keeps a history of.
    case folderTooBig(path: String)
    /// The history Heres kept of a folder, at `path`, was deleted after the folder opened.
    case folderHistoryMissing(path: String)
    /// A kept note's image, at `path`, was deleted.
    case imageGone(path: String)
}
