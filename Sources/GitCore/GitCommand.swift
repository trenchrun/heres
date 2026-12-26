import Foundation

/// One git invocation: its full argument list, its stdin and environment, the exit codes it allows and its own timeout.
/// Only the builders below create commands: the read builders run read-only commands, and only the action builders run writing ones.
public struct GitCommand: Sendable, Hashable {
    /// The git subcommands the app may run.
    public enum Subcommand: String, Sendable {
        case revParse = "rev-parse", revList = "rev-list", forEachRef = "for-each-ref", log, diffTree = "diff-tree", diffIndex = "diff-index", diff
        case catFile = "cat-file", remote, fetch, merge, status, mergeBase = "merge-base", worktree, config, branch, `switch`, stash
        case lsTree = "ls-tree", lsFiles = "ls-files", grep, restore, archive, hashObject = "hash-object"
        case add, writeTree = "write-tree", commitTree = "commit-tree", updateRef = "update-ref", `init`, gc, readTree = "read-tree"
    }

    /// Options before every subcommand, overriding the user config that changes output; `stashPush(message:)` leaves out `--literal-pathspecs`.
    public static let globalOptions = [
        "--no-pager", "--literal-pathspecs", "-c", "core.quotepath=off", "-c", "color.ui=never", "-c", "log.showSignature=false",
        "-c", "i18n.logOutputEncoding=UTF-8", "-c", "diff.noprefix=false", "-c", "diff.mnemonicPrefix=false",
        "-c", "diff.suppressBlankEmpty=false", "-c", "diff.interHunkContext=0", "-c", "core.fsmonitor=false",
    ]

    /// The most commits a log returns; the log command asks for one more so a longer history shows as truncated.
    public static let logLimit = 50_000

    /// The lines of context a whole-file patch takes: one hunk holds all of a file under a million lines.
    public static let wholeFileContext = 1_000_000

    /// How long an action command may run before it is killed.
    public static let actionTimeout = Duration.seconds(300)

    // sixty pairs of 64-digit hashes take 7,800 bytes of candidateDiffs' stdin, within GitRunner.inputLimit
    static let mergedCandidateLimit = 60

    private static let fetchOptions = ["--prune", "--no-auto-maintenance", "--no-write-fetch-head", "--recurse-submodules=no", "--no-progress"]
    private static let switchOptions = ["--no-guess", "--quiet", "--no-progress", "--no-recurse-submodules"]
    // git reads an empty filter command as no filter; required=false keeps a user's filter.lfs.required=true from failing the read
    private static let lfsFilterOff = ["-c", "filter.lfs.process=", "-c", "filter.lfs.clean=", "-c", "filter.lfs.required=false"]
    private static let hooksOff = ["-c", "core.hooksPath=/dev/null"]
    private static let heresIdentity = [
        "-c", "author.name=Heres", "-c", "author.email=versions@heres.invalid", "-c", "committer.name=Heres", "-c", "committer.email=versions@heres.invalid",
        "-c", "i18n.commitEncoding=UTF-8",
    ]

    public let subcommand: Subcommand
    /// The arguments after the git executable: the global options, any extra config, the subcommand and its arguments.
    public let arguments: [String]
    public let input: String?
    public let allowedExitCodes: Set<Int32>
    /// True when the command writes to the repo; only the action builders return such commands.
    public let writes: Bool
    /// Overrides the runner's timeout; set on the action commands only.
    public let timeout: Duration?
    /// Variables set over the runner's environment for this command only; set on the recording and history commands only.
    public let environment: [String: String]

    private init(
        _ subcommand: Subcommand, _ arguments: [String], config: [String] = [], input: String? = nil, allowedExitCodes: Set<Int32> = [0],
        writes: Bool = false, timeout: Duration? = nil, literalPathspecs: Bool = true, environment: [String: String] = [:]
    ) {
        self.subcommand = subcommand
        let options = literalPathspecs ? Self.globalOptions : Self.globalOptions.filter { $0 != "--literal-pathspecs" }
        self.arguments = options + config + [subcommand.rawValue] + arguments
        self.input = input
        self.allowedExitCodes = allowedExitCodes
        self.writes = writes
        self.timeout = timeout
        self.environment = environment
    }

    /// Prints whether the current directory is in a bare repository.
    public static let isBareRepository = GitCommand(.revParse, ["--is-bare-repository"])

    /// Prints the top level, git dir, common dir, shallow flag and object format, one per line.
    public static let repoInfo = GitCommand(.revParse, [
        "--path-format=absolute", "--show-toplevel", "--git-dir", "--git-common-dir", "--is-shallow-repository", "--show-object-format",
    ])

    /// Prints one commit reachable from any ref but Heres' versions or from HEAD, or nothing in a repo without commits.
    public static let anyCommit = GitCommand(.revList, ["-n", "1", "--exclude=refs/heres/*", "--all"])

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

    /// Prints the full id of a commit's tree, failing for an unknown commit.
    public static func tree(of commit: CommitHash) -> GitCommand {
        GitCommand(.revParse, ["--verify", "--end-of-options", commit.value + "^{tree}"])
    }

    /// Prints every merge base of two commits, best first, one full hash per line; exits 1 without output when they have none.
    public static func mergeBases(_ a: CommitHash, _ b: CommitHash) -> GitCommand {
        GitCommand(.mergeBase, ["--all", "--end-of-options", a.value, b.value], allowedExitCodes: [0, 1])
    }

    /// Lists a scope's commits in topological order as NUL-separated fields, the co-authors last; the all scope adds HEAD when it resolves.
    public static func log(_ scope: LogScope, headResolves: Bool) -> GitCommand {
        let revisions: [String]
        switch scope {
        case .all(let heads):
            revisions = ["--branches", "--remotes", "--tags"] + (headResolves ? ["HEAD"] : [])
                + (heads.isEmpty ? [] : ["--end-of-options"] + heads.map(\.value))
        case .head: revisions = ["HEAD"]
        case .ref(let ref): revisions = ["--end-of-options", ref.value]
        case .range(let base, let head): revisions = ["--end-of-options", head?.value ?? "HEAD", "^" + base.value]
        }
        let format = "--format=%H%x00%P%x00%aN%x00%aE%x00%at%x00%s%x00%(trailers:key=Co-authored-by,valueonly,unfold,separator=%x1f)"
        return GitCommand(.log, ["--topo-order", "--max-count=\(logLimit + 1)", "-z", format] + revisions + ["--"])
    }

    /// Prints a commit's parents, author, committer and full message as NUL-separated fields.
    public static func commit(_ hash: CommitHash) -> GitCommand {
        GitCommand(.log, ["--no-walk", "--format=%H%x00%P%x00%aN%x00%aE%x00%at%x00%cN%x00%cE%x00%ct%x00%B", "--end-of-options", hash.value, "--"])
    }

    /// Lists the branches', remote branches' and a resolving HEAD's commits holding a review's reply lines, as hash, commit time and full message.
    public static func commitReplies(code: ReviewCode, since: Int, headResolves: Bool) -> GitCommand {
        GitCommand(.log, [
            // git reads a bare number under 100,000,000 as an approximate date
            "-z", "-E", "-i", "--since=@\(since) +0000", "--grep=^heres-reply:[[:space:]]*\(code.value)-", "--format=%H%x00%ct%x00%B",
            "--branches", "--remotes",
        ] + (headResolves ? ["HEAD"] : []) + ["--"])
    }

    /// Lists the files a commit changes against a parent, with their status, blobs and line counts.
    public static func changes(_ hash: CommitHash, parent: Parent, emptyTree: String) -> GitCommand {
        GitCommand(.diffTree, changesArguments(hash, parent: parent, emptyTree: emptyTree))
    }

    /// Lists the paths whose entries differ between a base commit and a head tree, each followed by NUL; a move lists both its paths.
    public static func changedPaths(base: CommitHash, head: Parent, emptyTree: String) -> GitCommand {
        GitCommand(.diffTree, ["-r", "-z", "--name-only", "--no-renames", "--end-of-options", base.value, revision(of: head, emptyTree: emptyTree)])
    }

    /// Prints the patch of one file a commit changes against a parent; a rename passes its old path too.
    public static func fileDiff(
        commit: CommitHash, parent: Parent, path: RepoPath, oldPath: RepoPath?, context: DiffContext = .hunks, emptyTree: String
    ) -> GitCommand {
        GitCommand(.diff, [
            "--no-color", "--no-ext-diff", "--no-textconv", "-M", "-C", "--histogram", contextOption(context), "--src-prefix=a/", "--dst-prefix=b/",
            "--end-of-options", revision(of: parent, emptyTree: emptyTree), commit.value, "--",
        ] + [oldPath, path].compactMap { $0?.value })
    }

    /// Lists the paths that differ from HEAD in the index or the work tree, and the untracked ones, without renames or submodule contents.
    public static let uncommittedStatus = GitCommand(.status, [
        "--porcelain=v2", "-z", "--untracked-files=all", "--ignore-submodules=dirty", "--no-renames",
    ])

    /// Lists `uncommittedStatus`'s records of one path.
    public static func uncommittedStatus(of path: RepoPath) -> GitCommand {
        GitCommand(.status, ["--porcelain=v2", "-z", "--untracked-files=all", "--ignore-submodules=dirty", "--no-renames", "--", path.value])
    }

    /// Lists the files the work tree changes against a base, as `changes` lists a commit's, with Git LFS's filter off.
    public static func uncommittedChanges(base: Parent, emptyTree: String) -> GitCommand {
        GitCommand(.diffIndex, [
            "-r", "-z", "-M", "-C", "--raw", "--numstat", "--no-ext-diff", "--no-textconv", "--ignore-submodules=dirty",
            "--end-of-options", revision(of: base, emptyTree: emptyTree), "--",
        ], config: lfsFilterOff)
    }

    /// Prints the patch of one file the work tree changes against a base, with Git LFS's filter off; a move passes its old path too.
    public static func uncommittedFileDiff(
        base: Parent, path: RepoPath, oldPath: RepoPath?, context: DiffContext = .hunks, emptyTree: String
    ) -> GitCommand {
        GitCommand(.diffIndex, [
            "-p", "--no-color", "--no-ext-diff", "--no-textconv", "-M", "-C", "--histogram", contextOption(context), "--src-prefix=a/", "--dst-prefix=b/",
            "--ignore-submodules=dirty", "--end-of-options", revision(of: base, emptyTree: emptyTree), "--",
        ] + [oldPath, path].compactMap { $0?.value }, config: lfsFilterOff)
    }

    /// Prints an untracked file's patch as an added file, with Git LFS's filter off, or nothing when git can't read the file.
    public static func untrackedFileDiff(path: RepoPath) -> GitCommand {
        GitCommand(.diff, [
            "--no-index", "--no-color", "--no-ext-diff", "--no-textconv", "--histogram", "-U3", "--src-prefix=a/", "--dst-prefix=b/",
            "--", "/dev/null", path.value,
        ], config: lfsFilterOff, allowedExitCodes: [0, 1])
    }

    /// Prints the patch from a file outside the repository to an untracked file, with Git LFS's filter off; its headers name the outside file.
    public static func untrackedFileDiff(path: RepoPath, from file: String, context: DiffContext) -> GitCommand {
        GitCommand(.diff, [
            "--no-index", "--no-color", "--no-ext-diff", "--no-textconv", "--histogram", contextOption(context), "--src-prefix=a/", "--dst-prefix=b/",
            "--", file, path.value,
        ], config: lfsFilterOff, allowedExitCodes: [0, 1])
    }

    /// Prints the blob id of each working file through the repository's clean filters, one per line, without writing the blobs.
    public static func workingBlobs(_ paths: [RepoPath]) -> GitCommand {
        GitCommand(.hashObject, ["--stdin-paths"], input: paths.map { quoted($0) + "\n" }.joined())
    }

    /// A path C-quoted as `hash-object --stdin-paths` reads it, so any byte but NUL stays part of it.
    static func quoted(_ path: RepoPath) -> String {
        var text = "\""
        for scalar in path.value.unicodeScalars {
            switch scalar {
            case "\\": text += "\\\\"
            case "\"": text += "\\\""
            case "\n": text += "\\n"
            default: text.unicodeScalars.append(scalar)
            }
        }
        return text + "\""
    }

    /// Prints each object's id, type and size, one per line, or `<id> missing`.
    public static func blobCheck(_ ids: [CommitHash]) -> GitCommand {
        GitCommand(.catFile, ["--batch-check=%(objectname) %(objecttype) %(objectsize)"], input: lines(ids))
    }

    /// Prints each object's id, type and size, then its content.
    public static func blobContents(_ ids: [CommitHash]) -> GitCommand {
        GitCommand(.catFile, ["--batch"], input: lines(ids))
    }

    /// Prints a path's entry at a commit as its mode, type, object id and size (`-` for a tree or a submodule) ending in NUL, or nothing without one.
    public static func treeEntry(_ commit: CommitHash, path: RepoPath) -> GitCommand {
        GitCommand(.lsTree, [
            "-z", "--format=%(objectmode) %(objecttype) %(objectname) %(objectsize)", "--end-of-options", commit.value, "--", path.value,
        ])
    }

    /// Prints each path's entry at a commit that exists, as mode, type, object id and size, a tab and the path, each ending in NUL.
    public static func treeEntries(_ commit: CommitHash, paths: [RepoPath]) -> GitCommand {
        GitCommand(.lsTree, [
            "-z", "--format=%(objectmode) %(objecttype) %(objectname) %(objectsize)%x09%(path)", "--end-of-options", commit.value, "--",
        ] + paths.map(\.value))
    }

    /// Lists the files under a folder holding any of the names, at a commit as `<commit>:<path>` or in the working tree with untracked files, NUL-ended.
    public static func mentions(at commit: CommitHash?, root: RepoPath?, names: [String]) -> GitCommand {
        GitCommand(
            .grep, ["-l", "-z", "-I", "-F", "--no-color", "--no-line-number", "--no-column", "--no-recurse-submodules"] + (commit == nil ? ["--untracked"] : [])
                + names.flatMap { ["-e", $0] } + [commit?.value, "--", root?.value].compactMap { $0 },
            allowedExitCodes: [0, 1]
        )
    }

    /// Lists the files among or under the paths that git tracks, or that are untracked and not ignored, each ending in NUL.
    public static func unignoredFiles(_ paths: [RepoPath]) -> GitCommand {
        GitCommand(.lsFiles, ["-z", "--cached", "--others", "--exclude-standard", "--"] + paths.map(\.value))
    }

    /// Lists the ignored untracked paths, an ignored folder as one entry ending in `/`, each ending in NUL.
    public static let ignoredPaths = GitCommand(.lsFiles, ["-z", "--others", "--ignored", "--exclude-standard", "--directory"])

    /// Lists the paths of a commit's files, or those at or under one path, each ending in NUL.
    public static func treePaths(_ commit: CommitHash, path: RepoPath? = nil) -> GitCommand {
        treePaths(commit, paths: path.map { [$0] } ?? [])
    }

    /// Lists the paths of a commit's files at or under any of the paths it has, or all of them without paths, each ending in NUL.
    public static func treePaths(_ commit: CommitHash, paths: [RepoPath]) -> GitCommand {
        GitCommand(.lsTree, ["-r", "-z", "--name-only", "--end-of-options", commit.value] + (paths.isEmpty ? [] : ["--"] + paths.map(\.value)))
    }

    /// Lists how the index and working files differ from HEAD, and the untracked files, in the whole tree or at one path, for comparing as is.
    public static func statusSnapshot(path: RepoPath?) -> GitCommand {
        // stash sets aside no submodule changes, so the snapshot leaves them out too
        GitCommand(.status, ["--porcelain=v2", "-z", "--untracked-files=all", "--ignore-submodules=all"] + (path.map { ["--", $0.value] } ?? []))
    }

    /// Prints a folder's Heres version with the latest committer date as its hash, NUL and its parent, or nothing without one.
    public static func newestVersion(of folder: RepoKey) -> GitCommand {
        GitCommand(.forEachRef, [
            "--count=1", "--sort=-committerdate", "--format=%(objectname)%00%(parent)", KeptVersions.refPrefix + KeptVersions.folderID(folder) + "/",
        ])
    }

    /// Lists every Heres version, newest first, as ref, commit, parent, committer time and message, each ending in NUL, then a newline.
    public static let versions = GitCommand(.forEachRef, [
        "--sort=-committerdate", "--format=%(refname)%00%(objectname)%00%(parent)%00%(committerdate:unix)%00%(contents)%00", KeptVersions.refPrefix,
    ])

    /// Prints the user's `init.defaultBranch` followed by a newline, or nothing with exit code 1 when it is unset.
    public static let defaultBranch = GitCommand(.config, ["--get", "init.defaultBranch"], allowedExitCodes: [0, 1])

    /// Prints a blob's bytes.
    public static func blob(_ id: CommitHash) -> GitCommand {
        GitCommand(.catFile, ["blob", id.value])
    }

    /// Lists each local branch's ref and its upstream ref, or nothing for none, NUL-separated, one branch per line.
    public static let upstreams = GitCommand(.forEachRef, ["--format=%(refname)%00%(upstream)", "refs/heads"])

    /// Lists the remotes' names, one per line.
    public static let remotes = GitCommand(.remote, [])

    /// Lists every worktree as attribute lines, each ending with NUL, and an empty line after each worktree.
    public static let worktrees = GitCommand(.worktree, ["list", "--porcelain", "-z"])

    /// Prints each `heres.agent` value from every config file git reads, each followed by NUL, or nothing with exit code 1 when it is unset.
    public static let agentPatterns = GitCommand(.config, ["-z", "--get-all", "heres.agent"], allowedExitCodes: [0, 1])

    /// Prints `user.email` from every config file git reads, followed by NUL, or nothing with exit code 1 when it is unset.
    public static let userEmail = GitCommand(.config, ["-z", "--get", "user.email"], allowedExitCodes: [0, 1])

    /// Lists origin/HEAD, main and master, those that exist, as their ref, symref target and commit, NUL-separated, one ref per line.
    public static let baseRefs = GitCommand(.forEachRef, [
        "--format=%(refname)%00%(symref)%00%(objectname)", "refs/remotes/origin/HEAD", "refs/heads/main", "refs/heads/master",
    ])

    /// Prints each branch description's key and value, separated by a newline and followed by NUL, or nothing with exit code 1 when none is set.
    public static let branchDescriptions = GitCommand(.config, ["-z", "--get-regexp", "^branch\\..*\\.description$"], allowedExitCodes: [0, 1])

    /// Lists each branch's ref, upstream ref and tracking state (`gone` for a missing upstream), NUL-separated, one branch per line.
    public static func upstreamTracks(_ branches: [RefName]) -> GitCommand {
        GitCommand(.forEachRef, ["--format=%(refname)%00%(upstream)%00%(upstream:track,nobracket)"] + branches.map(\.value))
    }

    /// Lists each local branch's ref, tip, upstream ref, tracking state (`gone` for a missing upstream) and committer time, NUL-separated, one per line.
    public static let branchTips = GitCommand(.forEachRef, [
        "--format=%(refname)%00%(objectname)%00%(upstream)%00%(upstream:track,nobracket)%00%(committerdate:unix)", "refs/heads",
    ])

    /// Lists the local branches whose tips `base` reaches, one ref per line.
    public static func mergedBranches(into base: CommitHash) -> GitCommand {
        GitCommand(.forEachRef, ["--merged=" + base.value, "--format=%(refname)", "refs/heads"])
    }

    /// Prints the number of commits `tip` has that `base` doesn't.
    public static func unmergedCount(tip: CommitHash, base: CommitHash) -> GitCommand {
        GitCommand(.revList, ["--count", "--end-of-options", tip.value, "^" + base.value, "--"])
    }

    /// Prints each commit's hash and commit time in seconds, NUL-separated, one commit per line.
    public static func headTimes(_ heads: [CommitHash]) -> GitCommand {
        GitCommand(.log, ["--no-walk=unsorted", "--format=%H%x00%ct", "--end-of-options"] + heads.map(\.value) + ["--"])
    }

    /// Lists all local branches, or one, as its ref and tracking state, NUL-separated, one per line.
    /// The state is `ahead N`, `behind N`, `ahead N, behind M`, `gone` for a missing upstream, or empty.
    public static func tracks(_ branch: RefName?) -> GitCommand {
        GitCommand(.forEachRef, ["--format=%(refname)%00%(upstream:track,nobracket)", branch?.value ?? "refs/heads"])
    }

    /// Prints HEAD's full ref name, or `HEAD` when detached; fails while HEAD is unborn.
    public static let headBranch = GitCommand(.revParse, ["--symbolic-full-name", "HEAD"])

    /// Prints the number of commits HEAD has that no branch, tag or remote branch has.
    public static let leftBehindCount = GitCommand(.revList, ["--count", "HEAD", "--not", "--branches", "--tags", "--remotes", "--"])

    /// Lists the stash's entries, newest first, as selector, commit and subject, NUL-separated, one per line; nothing without a stash.
    public static let stashEntries = GitCommand(.log, ["-g", "--ignore-missing", "--format=%gd%x00%H%x00%gs", "refs/stash", "--"])

    /// Prints the number of commits only HEAD has and only the upstream has, tab-separated.
    public static func aheadBehind(_ upstream: RefName) -> GitCommand {
        GitCommand(.revList, ["--left-right", "--count", "--end-of-options", "HEAD..." + upstream.value, "--"])
    }

    /// Prints the number of commits only `head` has and only `base` has, tab-separated.
    public static func commitCounts(head: CommitHash, base: CommitHash) -> GitCommand {
        GitCommand(.revList, ["--left-right", "--count", "--end-of-options", head.value + "..." + base.value, "--"])
    }

    /// Lists up to 60 first-parent commits of `base` since `mergeBase` that touch the paths, newest first, one full hash per line.
    public static func mergedCandidates(base: CommitHash, mergeBase: CommitHash, paths: [RepoPath]) -> GitCommand {
        GitCommand(.revList, [
            "--first-parent", "--max-count=\(mergedCandidateLimit)", "--end-of-options", base.value, "^" + mergeBase.value, "--",
        ] + paths.map(\.value))
    }

    /// Compares each candidate with `head` over the paths; each one that differs prints its hash, NUL, then its raw entries, each followed by its path.
    public static func candidateDiffs(_ candidates: [CommitHash], head: CommitHash, paths: [RepoPath]) -> GitCommand {
        GitCommand(
            .diffTree, ["--stdin", "-r", "-z", "--raw", "--no-renames", "--no-ext-diff", "--"] + paths.map(\.value),
            input: candidates.map { "\($0.value) \(head.value)\n" }.joined()
        )
    }

    /// Writes: fetches every remote, pruning remote branches deleted on their remote and following tags.
    public static let fetchAll = GitCommand(.fetch, ["--all"] + fetchOptions, writes: true, timeout: actionTimeout)

    /// Writes: fetches the checked-out branch's remote, or `origin`, as `fetchAll` fetches each remote.
    public static let fetchBranchRemote = GitCommand(.fetch, fetchOptions, writes: true, timeout: actionTimeout)

    /// Writes: fast-forwards the checked-out branch to its upstream, refusing to merge, autostash or overwrite local changes.
    public static let fastForward = GitCommand(
        .merge, ["--ff-only", "--no-autostash", "--no-stat", "--end-of-options", "@{upstream}"], config: ["-c", "submodule.recurse=false"],
        writes: true, timeout: actionTimeout
    )

    /// Writes: fetches what comparing a commit with a parent needs from a partial clone's promisor remote, without automatic maintenance.
    public static func downloadContents(_ hash: CommitHash, parent: Parent, emptyTree: String) -> GitCommand {
        GitCommand(
            .diffTree, changesArguments(hash, parent: parent, emptyTree: emptyTree), config: ["-c", "maintenance.auto=false"],
            writes: true, timeout: actionTimeout
        )
    }

    /// Writes: removes a linked worktree listed at `root`, deleting its folder with its git-ignored files; git refuses a dirty or locked one.
    public static func removeWorktree(_ root: String) -> GitCommand {
        GitCommand(.worktree, ["remove", "--end-of-options", root], writes: true, timeout: actionTimeout)
    }

    /// Writes: deletes a local branch, merged or not, with its reflog and config; git refuses one checked out in any worktree.
    public static func deleteBranch(_ name: RefName) -> GitCommand {
        precondition(name.value.hasPrefix("refs/heads/"), "only local branches are deleted")
        return GitCommand(.branch, ["-D", "--end-of-options", String(name.value.dropFirst("refs/heads/".count))], writes: true, timeout: actionTimeout)
    }

    /// Writes: switches to a local branch and runs the post-checkout hook; git refuses to overwrite local changes or untracked files.
    public static func switchTo(_ branch: RefName) -> GitCommand {
        GitCommand(.switch, switchOptions + ["--end-of-options", localName(branch)], writes: true, timeout: actionTimeout)
    }

    /// Writes: creates a local branch tracking a remote branch and switches to it, as `switchTo` switches.
    public static func createTracking(local: RefName, remote: RefName) -> GitCommand {
        GitCommand(
            .switch, switchOptions + ["--create=" + localName(local), "--track", "--end-of-options", remote.value], writes: true, timeout: actionTimeout
        )
    }

    /// Writes: creates a branch at a commit, without an upstream, and switches to it, as `switchTo` switches.
    public static func createAndSwitch(_ branch: RefName, start: CommitHash) -> GitCommand {
        GitCommand(
            .switch, switchOptions + ["--create=" + localName(branch), "--no-track", "--end-of-options", start.value], writes: true, timeout: actionTimeout
        )
    }

    /// Writes: creates a branch at a commit, without an upstream or switching to it.
    public static func createBranch(_ branch: RefName, start: CommitHash) -> GitCommand {
        GitCommand(.branch, ["--no-track", "--end-of-options", localName(branch), start.value], writes: true, timeout: actionTimeout)
    }

    /// Writes: stashes the local changes and untracked files with a message, leaving the working tree without them.
    public static func stashPush(message: String) -> GitCommand {
        // stash removes the untracked files it saved with a `git clean` limited to `:/`, a pathspec literal pathspecs match no file with
        GitCommand(
            .stash, ["push", "--include-untracked", "--quiet", "--message=" + message], writes: true, timeout: actionTimeout, literalPathspecs: false
        )
    }

    /// Writes: stashes one path's local changes, untracked ones included, with a message, leaving the path without them.
    public static func stashPush(message: String, path: RepoPath) -> GitCommand {
        GitCommand(.stash, ["push", "--include-untracked", "--quiet", "--message=" + message, "--", path.value], writes: true, timeout: actionTimeout)
    }

    /// Writes: makes the index and working files at a path, or `.` for the whole tree, as a commit has them, removing tracked files it lacks.
    public static func restore(from commit: CommitHash, path: RepoPath?) -> GitCommand {
        GitCommand(.restore, restoreArguments(commit, path: path), writes: true, timeout: actionTimeout)
    }

    /// Writes: `restore(from:path:)` through a temporary index in place of the repository's, without hooks.
    public static func restore(from commit: CommitHash, path: RepoPath?, index: String) -> GitCommand {
        GitCommand(
            .restore, restoreArguments(commit, path: path), config: hooksOff + ["-c", "core.splitIndex=false"], writes: true, timeout: actionTimeout,
            environment: ["GIT_INDEX_FILE": index]
        )
    }

    /// Writes: fills a temporary index with a commit's tree, without hooks.
    public static func readTree(_ commit: CommitHash, index: String) -> GitCommand {
        GitCommand(
            .readTree, ["--end-of-options", commit.value], config: hooksOff + ["-c", "core.splitIndex=false"], writes: true, timeout: actionTimeout,
            environment: ["GIT_INDEX_FILE": index]
        )
    }

    /// Writes: a commit's files as a zip at `file`, under one folder named `prefix`, through the commit's attributes and smudge filters.
    public static func archive(_ commit: CommitHash, prefix: String, to file: String) -> GitCommand {
        GitCommand(
            .archive, ["--format=zip", "--prefix=" + prefix + "/", "--output=" + file, "--end-of-options", commit.value], writes: true, timeout: actionTimeout
        )
    }

    /// Writes: prints a file at a commit through its filters, Git LFS's included, as a checkout writes it; may fetch a partial clone's missing object.
    public static func filteredBlob(_ commit: CommitHash, path: RepoPath) -> GitCommand {
        GitCommand(.catFile, ["--filters", "--end-of-options", commit.value + ":" + path.value], writes: true, timeout: actionTimeout)
    }

    /// Writes: applies a stash by its commit, restoring what was staged as staged, and keeps the stash.
    public static func stashApply(_ stash: CommitHash) -> GitCommand {
        GitCommand(.stash, ["apply", "--index", "--quiet", "--end-of-options", stash.value], writes: true, timeout: actionTimeout)
    }

    /// Writes: drops a stash entry by the selector `stashEntries` gave it.
    public static func stashDrop(entry: StashEntry) -> GitCommand {
        GitCommand(.stash, ["drop", "--quiet", "--end-of-options", entry.name], writes: true, timeout: actionTimeout)
    }

    /// Lists the untracked files against a temporary index, as `statusSnapshot` lists them; reads only, but runs only while recording a version.
    public static func untrackedStatus(index: String) -> GitCommand {
        GitCommand(
            .status, ["--porcelain=v2", "-z", "--untracked-files=all", "--ignore-submodules=all", "--no-renames"], config: hooksOff,
            writes: true, timeout: actionTimeout, environment: ["GIT_INDEX_FILE": index]
        )
    }

    /// Writes: stages the whole working tree into a temporary index, as `git add --all` would, but for the paths left out; writes objects.
    public static func addAll(index: String, leavingOut paths: [RepoPath]) -> GitCommand {
        // the exclusions are pathspec magic, which literal pathspecs would read as file names
        GitCommand(
            .add, ["--all", "--", "."] + paths.map { ":(exclude,literal)" + $0.value },
            config: hooksOff + ["-c", "core.splitIndex=false", "-c", "advice.addEmbeddedRepo=false"],
            writes: true, timeout: actionTimeout, literalPathspecs: false, environment: ["GIT_INDEX_FILE": index]
        )
    }

    /// Writes: writes a temporary index as tree objects and prints the top tree's id on one line.
    public static func writeTree(index: String) -> GitCommand {
        GitCommand(.writeTree, [], config: hooksOff, writes: true, timeout: actionTimeout, environment: ["GIT_INDEX_FILE": index])
    }

    /// Lists each path whose entry differs between a base and a tree as its status letter, NUL, the path and NUL; runs only while recording a version.
    public static func treeChanges(from base: Parent, to tree: CommitHash, emptyTree: String) -> GitCommand {
        GitCommand(
            .diffTree, ["-r", "-z", "--name-status", "--no-renames", "--end-of-options", revision(of: base, emptyTree: emptyTree), tree.value],
            config: hooksOff, writes: true, timeout: actionTimeout
        )
    }

    /// Writes: commits a tree on a parent, or as a root commit, by Heres at a time, unsigned, and prints the commit's id on one line.
    public static func commitTree(_ tree: CommitHash, parent: CommitHash?, message: String, at date: Date) -> GitCommand {
        let time = "@\(Int(date.timeIntervalSince1970.rounded(.down))) +0000"
        return GitCommand(
            .commitTree, ["--no-gpg-sign", tree.value] + (parent.map { ["-p", $0.value] } ?? []) + ["-F", "-"], config: hooksOff + heresIdentity,
            input: message, writes: true, timeout: actionTimeout, environment: ["GIT_AUTHOR_DATE": time, "GIT_COMMITTER_DATE": time]
        )
    }

    /// Writes: creates a ref at a commit; git refuses a ref that exists.
    public static func createRef(_ ref: RefName, at commit: CommitHash) -> GitCommand {
        GitCommand(.updateRef, ["--end-of-options", ref.value, commit.value, ""], config: hooksOff, writes: true, timeout: actionTimeout)
    }

    /// Lists every Heres version as its ref, commit and committer time, NUL-separated, one per line; reads only, but runs only while deleting versions.
    public static let versionTimes = GitCommand(
        .forEachRef, ["--format=%(refname)%00%(objectname)%00%(committerdate:unix)", KeptVersions.refPrefix], config: hooksOff,
        writes: true, timeout: actionTimeout
    )

    /// Writes: deletes refs in one transaction, each only while it still points at the commit given with it; git refuses the batch otherwise.
    public static func deleteRefs(_ refs: [(ref: RefName, hash: CommitHash)]) -> GitCommand {
        GitCommand(
            .updateRef, ["--stdin"], config: hooksOff, input: refs.map { "delete \($0.ref.value) \($0.hash.value)\n" }.joined(),
            writes: true, timeout: actionTimeout
        )
    }

    /// Writes: creates a folder's history in the runner's git dir, naming the folder as its `core.worktree`; writes nothing in the folder.
    public static func initHistory(folder: URL) -> GitCommand {
        GitCommand(.`init`, ["--quiet"], writes: true, timeout: actionTimeout, environment: ["GIT_WORK_TREE": folder.path])
    }

    /// Writes: creates a repository in the command's directory, its HEAD on an unborn branch.
    public static func initRepository(branch: String) -> GitCommand {
        GitCommand(.`init`, ["--quiet", "--initial-branch=" + branch], writes: true, timeout: actionTimeout)
    }

    /// Writes: fetches every ref under `refs/heres/` from a folder's history, allowing only local transport, without tags or maintenance.
    public static func fetchVersions(from history: URL) -> GitCommand {
        GitCommand(
            .fetch, ["--quiet", "--no-tags", "--no-write-fetch-head", "--no-auto-maintenance", "--end-of-options", history.path, "refs/heres/*:refs/heres/*"],
            config: hooksOff, writes: true, timeout: actionTimeout, environment: ["GIT_ALLOW_PROTOCOL": "file"]
        )
    }

    /// Writes: detaches HEAD at a commit, without a reflog entry; runs only in a folder's history.
    public static func moveHead(to commit: CommitHash) -> GitCommand {
        GitCommand(
            .updateRef, ["--no-deref", "--end-of-options", "HEAD", commit.value], config: hooksOff + ["-c", "core.logAllRefUpdates=false"],
            writes: true, timeout: actionTimeout
        )
    }

    /// Writes: packs and prunes the objects no ref reaches, at once, when git's automatic thresholds are passed; runs only in a folder's history.
    public static let collectGarbage = GitCommand(
        .gc, ["--auto", "--quiet"], config: hooksOff + ["-c", "gc.pruneExpire=now", "-c", "gc.autoDetach=false"], writes: true, timeout: actionTimeout
    )

    /// Returns the empty tree's id for an object format, or nil for an unknown format.
    public static func emptyTree(objectFormat: String) -> String? {
        switch objectFormat {
        case "sha1": "4b825dc642cb6eb9a060e54bf8d69288fbee4904"
        case "sha256": "6ef19b41225c5369f1c104d45d8d85efa9b057b53b14b4b9b939dd74decc5321"
        default: nil
        }
    }

    private static func localName(_ branch: RefName) -> String {
        precondition(branch.value.hasPrefix("refs/heads/"), "only local branches are switched to or created")
        return String(branch.value.dropFirst("refs/heads/".count))
    }

    // `.` from the top level is the whole tree: literal pathspecs match no file with `:/`
    private static func restoreArguments(_ commit: CommitHash, path: RepoPath?) -> [String] {
        ["--source=" + commit.value, "--staged", "--worktree", "--no-recurse-submodules", "--", path?.value ?? "."]
    }

    private static func changesArguments(_ hash: CommitHash, parent: Parent, emptyTree: String) -> [String] {
        [
            "-r", "-z", "-M", "-C", "--raw", "--numstat", "--no-ext-diff", "--no-textconv",
            "--end-of-options", revision(of: parent, emptyTree: emptyTree), hash.value,
        ]
    }

    private static func contextOption(_ context: DiffContext) -> String {
        switch context {
        case .hunks: "-U3"
        case .wholeFile: "-U\(wholeFileContext)"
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
