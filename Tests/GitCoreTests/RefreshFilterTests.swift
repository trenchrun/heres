import Testing
import GitCore

@Suite struct RefreshFilterTests {
    private static let gitDir = "/work/repo/.git/worktrees/wt"
    private static let commonDir = "/work/repo/.git"
    private static let gitDirs = [gitDir, commonDir]

    @Test(arguments: [gitDir, commonDir], ["refs/heads/main", "refs/remotes/origin/main", "packed-refs", "HEAD", "FETCH_HEAD"])
    func refreshesForRefsAndHeadsInEitherDir(dir: String, relative: String) {
        #expect(RefreshFilter.shouldRefresh(eventPath: "\(dir)/\(relative)", gitDirs: Self.gitDirs))
    }

    @Test(arguments: [gitDir, commonDir], ["refs/heads/main.lock", "objects/ab/cdef", "logs/HEAD", "index", "lfs/objects/x"])
    func ignoresLocksAndOtherGitFiles(dir: String, relative: String) {
        #expect(!RefreshFilter.shouldRefresh(eventPath: "\(dir)/\(relative)", gitDirs: Self.gitDirs))
    }

    @Test(arguments: ["worktrees/wt/HEAD", "worktrees/wt/locked"])
    func refreshesForAnotherWorktreesHeadOrLock(relative: String) {
        #expect(RefreshFilter.shouldRefresh(eventPath: "\(Self.commonDir)/\(relative)", gitDirs: [Self.commonDir]))
    }

    @Test(arguments: ["worktrees/wt/HEAD.lock", "worktrees/wt/index", "worktrees/wt/logs/HEAD", "worktrees/wt/gitdir", "worktrees/a/b/HEAD"])
    func ignoresAnotherWorktreesOtherFiles(relative: String) {
        #expect(!RefreshFilter.shouldRefresh(eventPath: "\(Self.commonDir)/\(relative)", gitDirs: [Self.commonDir]))
    }

    @Test(arguments: ["/work/repo/HEAD", "/work/repo/src/refs/heads/main", "/work/repo/.git-old/HEAD", "/work/repo/.git"])
    func ignoresPathsOutsideBothDirs(path: String) {
        #expect(!RefreshFilter.shouldRefresh(eventPath: path, gitDirs: Self.gitDirs))
    }

    @Test(arguments: ["/work/repo/a.txt", "/work/repo/src/app/main.txt", "/work/repo/.github/ci.yml", "/work/repo/Cargo.lock", "/work/repo/.git/index"])
    func aWorkTreeFileOrTheIndexIsAWorkingTreeChange(path: String) {
        #expect(RefreshFilter.isWorkingTreeChange(eventPath: path, root: "/work/repo", gitDirs: [Self.commonDir]))
    }

    @Test func aLinkedWorktreesIndexOutsideItsRootIsAWorkingTreeChange() {
        #expect(RefreshFilter.isWorkingTreeChange(eventPath: "\(Self.gitDir)/index", root: "/work/wt", gitDirs: Self.gitDirs))
    }

    @Test(arguments: [
        "/work/repo/.git/objects/ab/cdef", "/work/repo/.git/refs/heads/main", "/work/repo/.git/HEAD", "/work/repo/.git/index.lock",
        "/work/repo/.git", "/work/repo-old/a.txt", "/work/repo",
    ])
    func otherGitDirFilesAndPathsOutsideTheRootAreNotWorkingTreeChanges(path: String) {
        #expect(!RefreshFilter.isWorkingTreeChange(eventPath: path, root: "/work/repo", gitDirs: [Self.commonDir]))
    }

    @Test(arguments: ["/work/repo/.claude/worktrees/a/x.txt", "/work/repo/.claude/worktrees/a"])
    func aNestedWorktreesFolderAndFilesAreNotWorkingTreeChanges(path: String) {
        #expect(!RefreshFilter.isWorkingTreeChange(eventPath: path, root: "/work/repo", gitDirs: [Self.commonDir], others: ["/work/repo/.claude/worktrees/a"]))
    }

    @Test(arguments: ["/work/repo/.claude/worktrees/ab/x.txt", "/work/repo/.git/index"])
    func aNestedWorktreeExcludesNeitherAFolderSharingItsNamesStartNorTheIndex(path: String) {
        #expect(RefreshFilter.isWorkingTreeChange(eventPath: path, root: "/work/repo", gitDirs: [Self.commonDir], others: ["/work/repo/.claude/worktrees/a"]))
    }

    @Test func theMainWorktreeAroundANestedOneLeavesItsFilesWorkingTreeChanges() {
        let root = "/work/repo/.claude/worktrees/a"

        #expect(RefreshFilter.isWorkingTreeChange(eventPath: root + "/x.txt", root: root, gitDirs: [Self.commonDir + "/worktrees/a"], others: ["/work/repo"]))
    }

    @Test func aSiblingWorktreeLeavesTheRootsFilesWorkingTreeChanges() {
        #expect(RefreshFilter.isWorkingTreeChange(eventPath: "/work/repo/a.txt", root: "/work/repo", gitDirs: [Self.commonDir], others: ["/work/side"]))
    }
}
