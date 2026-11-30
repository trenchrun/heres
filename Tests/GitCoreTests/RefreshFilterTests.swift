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

    @Test(arguments: ["/work/repo/HEAD", "/work/repo/src/refs/heads/main", "/work/repo/.git-old/HEAD", "/work/repo/.git"])
    func ignoresPathsOutsideBothDirs(path: String) {
        #expect(!RefreshFilter.shouldRefresh(eventPath: path, gitDirs: Self.gitDirs))
    }
}
