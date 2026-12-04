import Testing
import GitCore

@Suite struct WorktreeTests {
    private static let head = "5d41402abc4b2a76b9719d911017c592ae0f2c1c"
    private static let other = "7d793037a0760186574b0282f2f435e7a1b2c3d4"

    private static func record(_ lines: String...) -> String {
        lines.map { $0 + "\u{0}" }.joined() + "\u{0}"
    }

    @Test func theMainWorktreeOnABranch() throws {
        let output = Self.record("worktree /work/repo", "HEAD \(Self.head)", "branch refs/heads/main")

        #expect(try Worktree.list(parsing: output) == [Worktree(root: "/work/repo", head: CommitHash(Self.head), branch: "refs/heads/main")])
    }

    @Test func aLinkedWorktreeOnABranchFollowsTheMainOne() throws {
        let output = Self.record("worktree /work/repo", "HEAD \(Self.head)", "branch refs/heads/main")
            + Self.record("worktree /work/side", "HEAD \(Self.other)", "branch refs/heads/side")

        #expect(try Worktree.list(parsing: output) == [
            Worktree(root: "/work/repo", head: CommitHash(Self.head), branch: "refs/heads/main"),
            Worktree(root: "/work/side", head: CommitHash(Self.other), branch: "refs/heads/side"),
        ])
    }

    @Test func aDetachedHeadHasNoBranch() throws {
        let output = Self.record("worktree /work/detached", "HEAD \(Self.head)", "detached")

        #expect(try Worktree.list(parsing: output) == [Worktree(root: "/work/detached", head: CommitHash(Self.head))])
    }

    @Test(arguments: [("locked", ""), ("locked on a USB disk", "on a USB disk")])
    func aLockedWorktreeKeepsItsReasonAndIsNeitherBareNorPrunable(line: String, reason: String) throws {
        let output = Self.record("worktree /work/locked", "HEAD \(Self.head)", "detached", line)

        #expect(try Worktree.list(parsing: output) == [Worktree(root: "/work/locked", head: CommitHash(Self.head), locked: reason)])
    }

    @Test(arguments: ["prunable", "prunable gitdir file points to non-existent location"])
    func aPrunableWorktree(prunable: String) throws {
        let output = Self.record("worktree /work/gone", "HEAD \(Self.head)", "detached", prunable)

        #expect(try Worktree.list(parsing: output) == [Worktree(root: "/work/gone", isPrunable: true, head: CommitHash(Self.head))])
    }

    @Test func aBareMainEntryHasNoHeadOrBranch() throws {
        let output = Self.record("worktree /work/project.git", "bare") + Self.record("worktree /work/side", "HEAD \(Self.head)", "branch refs/heads/side")

        #expect(try Worktree.list(parsing: output) == [
            Worktree(root: "/work/project.git", isBare: true), Worktree(root: "/work/side", head: CommitHash(Self.head), branch: "refs/heads/side"),
        ])
    }

    @Test(arguments: [40, 64])
    func anUnbornHeadReadsAsNil(digits: Int) throws {
        let output = Self.record("worktree /work/repo", "HEAD " + String(repeating: "0", count: digits), "branch refs/heads/main")

        #expect(try Worktree.list(parsing: output) == [Worktree(root: "/work/repo", branch: "refs/heads/main")])
    }

    @Test func aSHA256Head() throws {
        let head = String(repeating: "ab", count: 32)
        let output = Self.record("worktree /work/repo", "HEAD \(head)", "branch refs/heads/main")

        #expect(try Worktree.list(parsing: output).first?.head == CommitHash(head))
    }

    @Test func anUnknownAttributeIsIgnored() throws {
        let output = Self.record("worktree /work/repo", "HEAD \(Self.head)", "branch refs/heads/main", "relative")

        #expect(try Worktree.list(parsing: output) == [Worktree(root: "/work/repo", head: CommitHash(Self.head), branch: "refs/heads/main")])
    }

    @Test(arguments: ["HEAD 5d41402a", "HEAD 5D41402ABC4B2A76B9719D911017C592AE0F2C1C", "HEAD", "HEAD -"])
    func aMalformedHeadIsRejected(line: String) {
        let output = Self.record("worktree /work/repo", line, "branch refs/heads/main")
        let expected = GitError.failed(exitCode: 0, stderr: "Unexpected output from git worktree list: expected HEAD's hash of 40 or 64 hexadecimal digits")

        #expect(throws: expected) { try Worktree.list(parsing: output) }
    }

    @Test func emptyOutputIsNoWorktrees() throws {
        #expect(try Worktree.list(parsing: "") == [])
    }

    @Test func outputMissingItsLastEmptyLineIsRejected() {
        let output = "worktree /work/repo\u{0}HEAD \(Self.head)\u{0}branch refs/heads/main\u{0}"

        #expect(throws: GitError.failed(exitCode: 0, stderr: "Unexpected output from git worktree list: expected an empty line ending each record")) {
            try Worktree.list(parsing: output)
        }
    }

    @Test(arguments: ["HEAD \(head)", "worktree repo"])
    func aRecordNotStartingWithAnAbsoluteWorktreePathIsRejected(first: String) {
        let output = Self.record(first, "branch refs/heads/main")
        let expected = GitError.failed(
            exitCode: 0, stderr: "Unexpected output from git worktree list: expected each record to start with worktree and an absolute path"
        )

        #expect(throws: expected) { try Worktree.list(parsing: output) }
    }

    @Test func theRepositoryIsNamedAfterTheMainWorktreesFolder() {
        let worktrees = [Worktree(root: "/work/gitview"), Worktree(root: "/work/gitview/.claude/worktrees/a")]

        #expect(Worktree.repositoryName(worktrees, fallback: "a") == "gitview")
    }

    @Test(arguments: ["/work/project.git", "/work/project"])
    func aBareMainEntryIsNamedWithoutGitSuffix(root: String) {
        #expect(Worktree.repositoryName([Worktree(root: root, isBare: true)], fallback: "side") == "project")
    }

    @Test func aBareMainEntryNamedGitKeepsItsName() {
        #expect(Worktree.repositoryName([Worktree(root: "/work/.git", isBare: true)], fallback: "side") == ".git")
    }

    @Test func noWorktreesGiveTheFallback() {
        #expect(Worktree.repositoryName([], fallback: "repo") == "repo")
    }
}
