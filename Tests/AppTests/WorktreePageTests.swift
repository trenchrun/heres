import GitCore
import Testing
@testable import Heres

private let main = Worktree(root: "/tmp/heres-tests/repo")
private let side = Worktree(root: "/tmp/heres-tests/side")

@Suite @MainActor struct WorktreePageTests {
    @Test func aHiddenPageOfAListedLiveWorktreeIsKept() {
        #expect(WorktreePage.stale([RepoKey(root: side.root): 0], listed: [main, side]).isEmpty)
    }

    @Test func aHiddenPageWhoseWorktreeIsNotListedIsClosed() {
        #expect(WorktreePage.stale([RepoKey(root: side.root): 0], listed: [main]) == [RepoKey(root: side.root)])
    }

    @Test func aHiddenPageWhoseWorktreeIsPrunableIsClosed() {
        let gone = Worktree(root: side.root, isPrunable: true)
        #expect(WorktreePage.stale([RepoKey(root: side.root): 0], listed: [main, gone]) == [RepoKey(root: side.root)])
    }

    @Test func aHiddenPageWithUnsentCommentsIsKeptWhenItsWorktreeIsNotListed() {
        #expect(WorktreePage.stale([RepoKey(root: side.root): 2], listed: [main]).isEmpty)
    }
}
