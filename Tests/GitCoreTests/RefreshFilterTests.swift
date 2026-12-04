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
    func aWorkTreeFileOrTheIndexIsAWorktreeChange(path: String) {
        #expect(RefreshFilter.isWorktreeChange(eventPath: path, root: "/work/repo", gitDirs: [Self.commonDir]))
    }

    @Test func aLinkedWorktreesIndexOutsideItsRootIsAWorktreeChange() {
        #expect(RefreshFilter.isWorktreeChange(eventPath: "\(Self.gitDir)/index", root: "/work/wt", gitDirs: Self.gitDirs))
    }

    @Test(arguments: [
        "/work/repo/.git/objects/ab/cdef", "/work/repo/.git/refs/heads/main", "/work/repo/.git/HEAD", "/work/repo/.git/index.lock",
        "/work/repo/.git", "/work/repo-old/a.txt", "/work/repo",
    ])
    func otherGitDirFilesAndPathsOutsideTheRootAreNotWorktreeChanges(path: String) {
        #expect(!RefreshFilter.isWorktreeChange(eventPath: path, root: "/work/repo", gitDirs: [Self.commonDir]))
    }
}
