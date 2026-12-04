import Foundation
import Testing
import GitCore
import RepoBuilder

@Suite struct WorktreeStateTests {
    @Test func theLinkedWorktreesStagedUnstagedConflictedAndUntrackedPathsAreCountedButNotATouchedOne() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        for name in ["a", "b", "c", "d"] { try repo.write("\(name).txt", "\(name)\n") }
        try repo.commit("Initial commit")
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try side.write("a.txt", "staged\n")
        try side.stage("a.txt")
        try side.write("b.txt", "unstaged\n")
        try side.conflict("c.txt", ours: "ours\n", theirs: "theirs\n")
        try side.touch("d.txt")
        try side.write("e.txt", "untracked\n")
        try repo.write("a.txt", "main\n")
        let client = try await open(repo)

        let state = try await client.state(of: try await worktree(client, "side"), base: nil, full: false)

        #expect(state.uncommitted == 4)
    }

    @Test func withoutFullOnlyTheUncommittedCountIsRead() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        let initial = try repo.commit("Initial commit")
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try side.write("b.txt", "b\n")
        try side.commit("Side work")
        try side.write("c.txt", "c\n")
        let client = try await open(repo)

        let state = try await client.state(of: try await worktree(client, "side"), base: CommitHash(initial), full: false)

        #expect(state == WorktreeState(uncommitted: 1, modified: nil, comparison: nil))
    }

    @Test func aCleanWorktreeWithoutABaseHasNoModificationTimeOrComparison() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        _ = try repo.addWorktree(branch: "side")
        let client = try await open(repo)

        let state = try await client.state(of: try await worktree(client, "side"), base: nil, full: true)

        #expect(state == WorktreeState(uncommitted: 0, modified: nil, comparison: nil))
    }

    @Test func modifiedIsTheNewestModificationTimeAmongTheStatusPaths() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.write("b.txt", "b\n")
        try repo.write("untouched.txt", "untouched\n")
        try repo.commit("Initial commit")
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try side.write("a.txt", "staged\n")
        try side.stage("a.txt")
        try side.touch("a.txt", at: date(1_650_000_100))
        try side.write("b.txt", "unstaged\n")
        try side.touch("b.txt", at: date(1_650_000_300))
        try side.write("c.txt", "untracked\n")
        try side.touch("c.txt", at: date(1_650_000_200))
        let client = try await open(repo)

        let state = try await client.state(of: try await worktree(client, "side"), base: nil, full: true)

        #expect(state.modified == 1_650_000_300)
    }

    @Test func aDeletedPathAndAPathThroughASymlinkedFolderAreSkipped() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.write("b.txt", "b\n")
        try repo.write("docs/x.txt", "x\n")
        try repo.commit("Initial commit")
        let folder = try repo.addWorktree(branch: "side")
        let side = repo.builder(forWorktree: folder)
        try side.delete("a.txt")
        try side.write("b.txt", "edited\n")
        try side.touch("b.txt", at: date(1_650_000_000))
        let outside = repo.directory.appendingPathComponent("outside")
        try FileManager.default.moveItem(at: folder.appendingPathComponent("docs"), to: outside)
        try side.symlink("docs", to: outside.path)
        try side.touch("docs/x.txt", at: date(1_650_000_900))
        try repo.write(".git/info/exclude", "docs\n")
        let client = try await open(repo)

        let state = try await client.state(of: try await worktree(client, "side"), base: nil, full: true)

        #expect(state.uncommitted == 3)
        #expect(state.modified == 1_650_000_000)
    }

    @Test func aNestedRepositoryCountsByItsFoldersModificationTime() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try side.initRepository(in: "nested")
        try side.touch("nested", at: date(1_650_000_000))
        let client = try await open(repo)

        let state = try await client.state(of: try await worktree(client, "side"), base: nil, full: true)

        #expect(state.modified == 1_650_000_000)
    }

    @Test func onlyTheFirstThousandStatusPathsAreRead() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        let names = (0...1_000).map { String(format: "f%04d.txt", $0) }
        for name in names {
            try side.write(name, "\(name)\n")
            try side.touch(name, at: date(1_650_000_000))
        }
        try side.touch("f1000.txt", at: date(1_650_000_900))
        let client = try await open(repo)

        let state = try await client.state(of: try await worktree(client, "side"), base: nil, full: true)

        #expect(state.uncommitted == 1_001)
        #expect(state.modified == 1_650_000_000)
    }

    @Test func unrelatedHistoriesGiveTheCountsWithoutAMergeBaseOrFiles() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        try repo.checkoutOrphan("orphan")
        try repo.write("o.txt", "o\n")
        try repo.commit("Orphan root")
        try repo.checkout("main")
        try repo.write("b.txt", "b\n")
        let base = try repo.commit("Main work")
        let orphan = repo.builder(forWorktree: try repo.addWorktree(checkingOut: "orphan", folder: "orphan"))
        try orphan.write("untracked.txt", "u\n")
        let client = try await open(repo)

        let state = try await client.state(of: try await worktree(client, "orphan"), base: CommitHash(base), full: true)

        #expect(state.comparison == WorktreeComparison(ahead: 1, behind: 2, mergeBase: nil, files: 0, paths: [], merged: nil))
    }

    @Test func anUnbornHeadHasNoComparison() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        let initial = try repo.commit("Initial commit")
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try side.checkoutOrphan("fresh")
        let client = try await open(repo)
        let unborn = try await worktree(client, "side")

        let state = try await client.state(of: unborn, base: CommitHash(initial), full: true)

        #expect(unborn.head == nil)
        #expect(state.comparison == nil)
    }

    @Test func aBranchMergedIntoTheBaseIsMergedByAncestry() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try side.write("b.txt", "b\n")
        try side.commit("Side work")
        let base = try repo.merge(["side"], message: "Merge side")
        let client = try await open(repo)

        let state = try await client.state(of: try await worktree(client, "side"), base: CommitHash(base), full: true)

        #expect(state.comparison?.merged == .ancestor)
    }

    @Test func aSquashMergeIsFoundThoughLaterBaseCommitsChangeTheSamePaths() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.write("b.txt", "b\n")
        try repo.commit("Initial commit")
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try side.write("a.txt", "side\n")
        try side.commit("Edit a")
        try side.write("c.txt", "c\n")
        try side.commit("Add c")
        try repo.write("d.txt", "d\n")
        try repo.commit("Unrelated work")
        let squash = try repo.squashMerge("side", message: "Side work (#1)")
        try repo.write("a.txt", "later\n")
        try repo.commit("Edit a later")
        try repo.write("c.txt", "later\n")
        let base = try repo.commit("Edit c later")
        let client = try await open(repo)

        let state = try await client.state(of: try await worktree(client, "side"), base: CommitHash(base), full: true)

        #expect(state.comparison?.merged == .content(try CommitHash(squash)))
    }

    @Test func aSquashAfterAConcurrentBaseChangeToTheSameFileIsNotFound() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("f.txt", "1\n2\n3\n4\n5\n6\n7\n8\n9\n")
        try repo.commit("Initial commit")
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try side.write("f.txt", "one\n2\n3\n4\n5\n6\n7\n8\n9\n")
        try side.commit("Edit the first line")
        try repo.write("f.txt", "1\n2\n3\n4\n5\n6\n7\n8\nnine\n")
        try repo.commit("Edit the last line")
        let base = try repo.squashMerge("side", message: "Side work (#1)")
        let client = try await open(repo)

        let state = try await client.state(of: try await worktree(client, "side"), base: CommitHash(base), full: true)

        #expect(state.comparison?.ahead == 1)
        #expect(state.comparison?.merged == nil)
    }

    @Test func anUnmergedBranchIsNotMerged() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try side.write("a.txt", "side\n")
        try side.commit("Edit a")
        try repo.write("a.txt", "main\n")
        let base = try repo.commit("Edit a on main")
        let client = try await open(repo)

        let state = try await client.state(of: try await worktree(client, "side"), base: CommitHash(base), full: true)

        #expect(state.comparison?.merged == nil)
    }

    @Test(arguments: [(1_000, true), (1_001, false)])
    func theContentCheckRunsForAtMostAThousandChangedPaths(count: Int, found: Bool) async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        for index in 0..<count { try side.write("files/f\(index).txt", "\(index)\n") }
        try side.commit("Add files")
        let squash = try repo.squashMerge("side", message: "Side work (#1)")
        let client = try await open(repo)

        let state = try await client.state(of: try await worktree(client, "side"), base: CommitHash(squash), full: true)

        #expect(state.comparison?.merged == (found ? .content(try CommitHash(squash)) : nil))
    }

    @Test(arguments: [(59, true), (60, false)])
    func theContentCheckLooksAtTheSixtyNewestBaseCommitsTouchingTheBranchsPaths(newer: Int, found: Bool) async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try side.write("a.txt", "side\n")
        try side.commit("Edit a")
        let squash = try repo.squashMerge("side", message: "Side work (#1)")
        var base = squash
        for index in 0..<newer {
            try repo.write("a.txt", "main \(index)\n")
            base = try repo.commit("Edit a again")
        }
        let client = try await open(repo)

        let state = try await client.state(of: try await worktree(client, "side"), base: CommitHash(base), full: true)

        #expect(state.comparison?.merged == (found ? .content(try CommitHash(squash)) : nil))
    }

    @Test func readingEveryWorktreesStateLeavesTheCommonDirAndTheWorktreesGitDirsUnchanged() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.write("b.txt", "b\n")
        try repo.commit("Initial commit")
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try side.write("a.txt", "side\n")
        try side.commit("Edit a")
        try side.write("b.txt", "staged\n")
        try side.stage("b.txt")
        try side.touch("a.txt")
        try side.write("c.txt", "untracked\n")
        let base = try CommitHash(repo.squashMerge("side", message: "Side work (#1)"))
        try repo.touch("b.txt")
        let gitDir = repo.root.appendingPathComponent(".git")
        let before = try snapshot(gitDir)
        let client = try await open(repo)

        for listed in try await client.worktrees() { _ = try await client.state(of: listed, base: base, full: true) }

        #expect(try snapshot(gitDir) == before)
    }

    @Suite(ComparedRepo.Scope()) struct Comparison {
        @Test func aheadAndBehindCountTheCommitsOnlyHEADOrOnlyTheBaseHas() async throws {
            let comparison = try await ComparedRepo.comparison()

            #expect(comparison.ahead == 2)
            #expect(comparison.behind == 3)
        }

        @Test func theMergeBaseIsWhereTheBranchForked() async throws {
            let fork = try ComparedRepo.require().fork

            let comparison = try await ComparedRepo.comparison()

            #expect(comparison.mergeBase == fork)
        }

        @Test func theFilesCountARenameOnceWithTheCommittedUncommittedAndUntrackedChanges() async throws {
            #expect(try await ComparedRepo.comparison().files == 5)
        }

        @Test func thePathsHoldARenamesBothPathsAndTheUntrackedFileSortedButNotTheMainWorktreesChanges() async throws {
            let paths = try await ComparedRepo.comparison().paths

            #expect(paths == ["docs/more.md", "docs/side.md", "shared.txt", "src/helpers.txt", "src/util.txt", "todo.txt"])
        }

        @Test func aFileRevertedToTheMergeBasesContentIsLeftOut() async throws {
            #expect(try await !ComparedRepo.comparison().paths.contains("notes.txt"))
        }

        @Test func aTouchedButUnchangedFileIsLeftOut() async throws {
            #expect(try await !ComparedRepo.comparison().paths.contains("keep.txt"))
        }

        @Test func aBranchNoBaseCommitTouchesIsNotMerged() async throws {
            #expect(try await ComparedRepo.comparison().merged == nil)
        }
    }
}

private struct ComparedRepo: Sendable {
    @TaskLocal static var current: ComparedRepo?

    let client: GitClient
    let side: Worktree
    let base: CommitHash, fork: CommitHash

    static func require() throws -> ComparedRepo {
        try #require(current, "Comparison needs the ComparedRepo.Scope trait")
    }

    static func comparison() async throws -> WorktreeComparison {
        let shared = try require()
        return try #require(try await shared.client.state(of: shared.side, base: shared.base, full: true).comparison)
    }

    struct Scope: SuiteTrait, TestScoping {
        func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
            let repo = try RepoBuilder()
            defer { try? repo.remove() }
            let shared = try await ComparedRepo.build(repo)
            try await ComparedRepo.$current.withValue(shared) { try await function() }
        }
    }

    private static func build(_ repo: RepoBuilder) async throws -> ComparedRepo {
        try repo.write("README.md", "# Demo\n")
        try repo.write("src/util.txt", "one\ntwo\nthree\nfour\nfive\n")
        try repo.write("notes.txt", "first\n")
        try repo.write("keep.txt", "keep\n")
        try repo.write("shared.txt", "base\n")
        let fork = try repo.commit("Initial commit")
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try side.move("src/util.txt", to: "src/helpers.txt")
        try side.write("notes.txt", "first\nsecond\n")
        try side.write("docs/side.md", "Side\n")
        try side.commit("Side work")
        try side.write("docs/more.md", "More\n")
        try side.commit("More side work")
        try side.write("notes.txt", "first\n")
        try side.write("shared.txt", "side\n")
        try side.write("todo.txt", "todo\n")
        try side.touch("keep.txt")
        for index in 1...3 {
            try repo.write("main.txt", "\(index)\n")
            try repo.commit("Main work \(index)")
        }
        try repo.write("README.md", "# Main\n")
        try repo.write("main-only.txt", "main\n")
        let client = try await open(repo)
        return ComparedRepo(
            client: client, side: try await worktree(client, "side"), base: try CommitHash(repo.revParse("HEAD")), fork: try CommitHash(fork)
        )
    }
}

private struct Entry: Equatable {
    let bytes: Data?, modified: Date?
}

private func snapshot(_ directory: URL) throws -> [String: Entry] {
    let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
    let items = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: keys)?.compactMap { $0 as? URL } ?? []
    var entries: [String: Entry] = [:]
    for item in [directory] + items {
        let values = try item.resourceValues(forKeys: Set(keys))
        entries[item.path] = Entry(bytes: values.isRegularFile == true ? try Data(contentsOf: item) : nil, modified: values.contentModificationDate)
    }
    return entries
}

private func date(_ seconds: Int) -> Date {
    Date(timeIntervalSince1970: TimeInterval(seconds))
}

private func worktree(_ client: GitClient, _ folder: String) async throws -> Worktree {
    try #require(try await client.worktrees().first { URL(fileURLWithPath: $0.root).lastPathComponent == folder })
}

private func open(_ repo: RepoBuilder) async throws -> GitClient {
    try await GitClient.open(repo.root, runner: makeRunner(home: repo.directory))
}

private func makeRunner(home: URL) throws -> GitRunner {
    let environment = ProcessInfo.processInfo.environment.merging(["HOME": home.path, "XDG_CONFIG_HOME": home.path]) { $1 }
    return GitRunner(git: try GitLocator.find(), environment: environment)
}
