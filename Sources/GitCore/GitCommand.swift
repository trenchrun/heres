/// One read-only git invocation: its full argument list, its stdin and the exit codes it allows.
/// Only the builders below create commands, so every command is one of the fixed read-only set.
public struct GitCommand: Sendable, Hashable {
    /// The git subcommands the app may run, all read-only.
    public enum Subcommand: String, Sendable {
        case revParse = "rev-parse", revList = "rev-list", forEachRef = "for-each-ref", log, show, diffTree = "diff-tree", diff
        case catFile = "cat-file"
    }

    /// Options before every subcommand, overriding the user config that changes output.
    public static let globalOptions = [
        "--no-pager", "--literal-pathspecs", "-c", "core.quotepath=off", "-c", "color.ui=never", "-c", "log.showSignature=false",
        "-c", "i18n.logOutputEncoding=UTF-8", "-c", "diff.noprefix=false", "-c", "diff.mnemonicPrefix=false",
        "-c", "diff.suppressBlankEmpty=false", "-c", "diff.interHunkContext=0", "-c", "core.fsmonitor=false",
    ]

    /// The most commits a log returns; the log command asks for one more so a longer history shows as truncated.
    public static let logLimit = 50_000

    /// The arguments after the git executable: the global options, the subcommand and its arguments.
    public let arguments: [String]
    public let input: String?
    public let allowedExitCodes: Set<Int32>

    private init(_ subcommand: Subcommand, _ arguments: [String], input: String? = nil, allowedExitCodes: Set<Int32> = [0]) {
        self.arguments = Self.globalOptions + [subcommand.rawValue] + arguments
        self.input = input
        self.allowedExitCodes = allowedExitCodes
    }

    /// Prints whether the current directory is in a bare repository.
    public static let isBareRepository = GitCommand(.revParse, ["--is-bare-repository"])

    /// Prints the top level, git dir, common dir, shallow flag and object format, one per line.
    public static let repoInfo = GitCommand(.revParse, [
        "--path-format=absolute", "--show-toplevel", "--git-dir", "--git-common-dir", "--is-shallow-repository", "--show-object-format",
    ])

    /// Prints one commit reachable from any ref or HEAD, or nothing in a repo without commits.
    public static let anyCommit = GitCommand(.revList, ["-n", "1", "--all"])

    /// Lists local branches, remote branches and tags as NUL-separated fields, one ref per line.
    public static let refs = GitCommand(.forEachRef, [
        "--format=%(objectname)%00%(*objectname)%00%(refname)%00%(symref)%00%(HEAD)", "refs/heads", "refs/remotes", "refs/tags",
    ])

    /// Prints HEAD's commit, or nothing with exit code 1 when HEAD is unborn.
    public static let head = GitCommand(.revParse, ["-q", "--verify", "HEAD"], allowedExitCodes: [0, 1])

    /// Prints the full hash of the commit a revision names (tags peeled), or nothing with exit code 1 when it names none.
    public static func resolveCommit(_ revision: Revision) -> GitCommand {
        GitCommand(.revParse, ["-q", "--verify", "--end-of-options", revision.value + "^{commit}"], allowedExitCodes: [0, 1])
    }

    /// Lists a scope's commits in topological order as NUL-separated fields; the all scope adds HEAD when it resolves.
    public static func log(_ scope: LogScope, headResolves: Bool) -> GitCommand {
        let revisions: [String]
        switch scope {
        case .all: revisions = ["--branches", "--remotes", "--tags"] + (headResolves ? ["HEAD"] : [])
        case .head: revisions = ["HEAD"]
        case .ref(let ref): revisions = ["--end-of-options", ref.value]
        }
        let format = "--format=%H%x00%P%x00%aN%x00%aE%x00%at%x00%s"
        return GitCommand(.log, ["--topo-order", "--max-count=\(logLimit + 1)", "-z", format] + revisions + ["--"])
    }

    /// Prints a commit's parents, author, committer and full message as NUL-separated fields.
    public static func commit(_ hash: CommitHash) -> GitCommand {
        GitCommand(.show, ["-s", "--format=%H%x00%P%x00%aN%x00%aE%x00%at%x00%cN%x00%cE%x00%ct%x00%B", "--end-of-options", hash.value, "--"])
    }

    /// Lists the files a commit changes against a parent, with their status, blobs and line counts.
    public static func changes(_ hash: CommitHash, parent: Parent, emptyTree: String) -> GitCommand {
        GitCommand(.diffTree, [
            "-r", "-z", "-M", "-C", "--raw", "--numstat", "--no-ext-diff", "--no-textconv",
            "--end-of-options", revision(of: parent, emptyTree: emptyTree), hash.value,
        ])
    }

    /// Prints the patch of one file a commit changes against a parent; a rename passes its old path too.
    public static func fileDiff(commit: CommitHash, parent: Parent, path: RepoPath, oldPath: RepoPath?, emptyTree: String) -> GitCommand {
        GitCommand(.diff, [
            "--no-color", "--no-ext-diff", "--no-textconv", "-M", "-C", "--histogram", "-U3", "--src-prefix=a/", "--dst-prefix=b/",
            "--end-of-options", revision(of: parent, emptyTree: emptyTree), commit.value, "--",
        ] + [oldPath, path].compactMap { $0?.value })
    }

    /// Prints each object's id, type and size, one per line, or `<id> missing`.
    public static func blobCheck(_ ids: [CommitHash]) -> GitCommand {
        GitCommand(.catFile, ["--batch-check=%(objectname) %(objecttype) %(objectsize)"], input: lines(ids))
    }

    /// Prints each object's id, type and size, then its content.
    public static func blobContents(_ ids: [CommitHash]) -> GitCommand {
        GitCommand(.catFile, ["--batch"], input: lines(ids))
    }

    /// Returns the empty tree's id for an object format, or nil for an unknown format.
    public static func emptyTree(objectFormat: String) -> String? {
        switch objectFormat {
        case "sha1": "4b825dc642cb6eb9a060e54bf8d69288fbee4904"
        case "sha256": "6ef19b41225c5369f1c104d45d8d85efa9b057b53b14b4b9b939dd74decc5321"
        default: nil
        }
    }

    private static func revision(of parent: Parent, emptyTree: String) -> String {
        switch parent {
        case .commit(let hash): hash.value
        case .emptyTree: emptyTree
        }
    }

    private static func lines(_ ids: [CommitHash]) -> String {
        ids.map { $0.value + "\n" }.joined()
    }
}
