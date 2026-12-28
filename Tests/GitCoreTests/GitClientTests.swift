import Foundation
import Testing
import GitCore
import RepoBuilder

@Suite(SharedRepo.Scope()) struct GitClientTests {
    @Test func opensASubfolderAtItsTopLevel() async throws {
        let shared = try SharedRepo.require()

        let client = try await GitClient.open(shared.root.appendingPathComponent("src"), runner: makeRunner(home: shared.home))

        #expect(canonical(client.repo.root) == canonical(shared.root.path))
        #expect(client.repo.name == "repo")
    }

    @Test func openReadsTheGitDirsObjectFormatAndCommits() async throws {
        let shared = try SharedRepo.require()

        let repo = try await GitClient.open(shared.root, runner: makeRunner(home: shared.home)).repo

        #expect(canonical(repo.gitDir) == canonical(shared.root.appendingPathComponent(".git").path))
        #expect(repo.commonDir == repo.gitDir)
        #expect(repo.objectFormat == "sha1")
        #expect(!repo.isShallow)
        #expect(repo.hasCommits)
    }

    @Test func anEmptyRepoHasNoCommits() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }

        let repo = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory)).repo

        #expect(!repo.hasCommits)
    }

    @Test func aPlainFolderIsNotARepository() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        let folder = builder.directory.appendingPathComponent("plain")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)

        await #expect(throws: GitError.notARepository(path: folder.path)) {
            try await GitClient.open(folder, runner: makeRunner(home: builder.directory))
        }
    }

    @Test func aMissingFolderIsNotARepository() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        let missing = builder.directory.appendingPathComponent("missing")

        await #expect(throws: GitError.notARepository(path: missing.path)) {
            try await GitClient.open(missing, runner: makeRunner(home: builder.directory))
        }
    }

    @Test func aFolderInsideTheGitDirIsNotARepository() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        let folder = builder.root.appendingPathComponent(".git/plan-runs")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)

        await #expect(throws: GitError.notARepository(path: folder.path)) {
            try await GitClient.open(folder, runner: makeRunner(home: builder.directory))
        }
    }

    @Test func aBareRepositoryIsRejected() async throws {
        let builder = try RepoBuilder(bare: true)
        defer { try? builder.remove() }

        await #expect(throws: GitError.bareRepository(path: builder.root.path)) {
            try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))
        }
    }

    @Test func aLinkedWorktreeOpensAtItsOwnTopLevelWithTheMainCheckoutsCommonDir() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("README.md", "# Demo\n")
        try builder.commit("Initial commit")
        let linked = try builder.addWorktree(branch: "side")

        let repo = try await GitClient.open(linked, runner: makeRunner(home: builder.directory)).repo

        #expect(canonical(repo.root) == canonical(linked.path))
        #expect(canonical(repo.commonDir) == canonical(builder.root.appendingPathComponent(".git").path))
    }

    @Test func refsListBranchesAndTagsWithHEAD() async throws {
        let shared = try SharedRepo.require()

        let outputs = try await shared.client.run(.refs).outputs

        #expect(outputs["forEachRef"]?.contains("\u{0}refs/heads/feature\u{0}") == true)
        #expect(outputs["forEachRef"]?.contains("\u{0}refs/tags/v1.0\u{0}") == true)
        #expect(outputs["head"] == shared.binary.value + "\n")
    }

    @Test func refsOfAnEmptyRepoHaveNoHEAD() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        var outputs = try await client.run(.refs).outputs
        let worktrees = outputs.removeValue(forKey: "worktrees") ?? ""

        #expect(outputs == ["forEachRef": "", "head": "", "upstreams": "", "remotes": "", "agentPatterns": "", "userEmail": ""])
        #expect(worktreeRecords(worktrees) == [
            ["worktree " + canonicalFolder(builder.root.path), "HEAD " + String(repeating: "0", count: 40), "branch refs/heads/main"],
        ])
    }

    @Test func refsListTheMainWorktreeFirstThenEachLinkedOneWithItsHeadLockAndPrunability() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("README.md", "# Demo\n")
        let initial = try builder.commit("Initial commit")
        try builder.branch("side")
        try builder.write("README.md", "# Demo\n\nMore.\n")
        let head = try builder.commit("Edit readme")
        let side = try builder.addWorktree(checkingOut: "side", folder: "side")
        let detached = try builder.addWorktree(detachedAt: initial, folder: "detached")
        let locked = try builder.addWorktree(detachedAt: "HEAD", folder: "locked")
        try builder.lockWorktree(locked, reason: "on a USB disk")
        let gone = try builder.addWorktree(detachedAt: "HEAD", folder: "gone")
        try FileManager.default.removeItem(at: gone)
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let records = worktreeRecords(try await client.run(.refs).outputs["worktrees"] ?? "")

        #expect(records.first == ["worktree " + canonicalFolder(builder.root.path), "HEAD " + head, "branch refs/heads/main"])
        #expect(Set(records.dropFirst()) == [
            ["worktree " + canonicalFolder(side.path), "HEAD " + initial, "branch refs/heads/side"],
            ["worktree " + canonicalFolder(detached.path), "HEAD " + initial, "detached"],
            ["worktree " + canonicalFolder(locked.path), "HEAD " + head, "detached", "locked on a USB disk"],
            ["worktree " + canonicalFolder(gone.path), "HEAD " + head, "detached", "prunable gitdir file points to non-existent location"],
        ])
    }

    @Test func worktreesListTheMainOneFirstThenTheLinkedOnesByPathWithOnlyTheGoneOnePrunable() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("README.md", "# Demo\n")
        let initial = try builder.commit("Initial commit")
        try builder.branch("side")
        let side = try builder.addWorktree(checkingOut: "side", folder: "side")
        let detached = try builder.addWorktree(detachedAt: initial, folder: "detached")
        let locked = try builder.addWorktree(detachedAt: "HEAD", folder: "locked")
        try builder.lockWorktree(locked, reason: "on a USB disk")
        let gone = try builder.addWorktree(detachedAt: "HEAD", folder: "gone")
        try FileManager.default.removeItem(at: gone)
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let worktrees = try await client.worktrees().map { Worktree(root: canonicalFolder($0.root), isBare: $0.isBare, isPrunable: $0.isPrunable) }

        #expect(worktrees == [
            Worktree(root: canonicalFolder(builder.root.path)), Worktree(root: canonicalFolder(detached.path)),
            Worktree(root: canonicalFolder(gone.path), isPrunable: true), Worktree(root: canonicalFolder(locked.path)),
            Worktree(root: canonicalFolder(side.path)),
        ])
    }

    @Test func refsHoldEachHeresAgentValueFollowedByNUL() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.addConfig("heres.agent", "*@agents.example.com")
        try builder.addConfig("heres.agent", "Corp Bot*")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await client.run(.refs).outputs

        #expect(outputs["agentPatterns"] == "*@agents.example.com\u{0}Corp Bot*\u{0}")
    }

    @Test func refsHoldTheRepositorysUserEmailFollowedByNUL() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.config("user.email", "you@example.com")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await client.run(.refs).outputs

        #expect(outputs["userEmail"] == "you@example.com\u{0}")
    }

    @Test func refsLeaveTheGitDirAndAPrunableWorktreeUnchanged() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("README.md", "# Demo\n")
        try builder.commit("Initial commit")
        try FileManager.default.removeItem(at: try builder.addWorktree(detachedAt: "HEAD", folder: "gone"))
        try builder.addConfig("heres.agent", "bot@example.com")
        let gitDir = builder.root.appendingPathComponent(".git")
        let before = try snapshot(gitDir)
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        _ = try await client.run(.refs)

        #expect(try snapshot(gitDir) == before)
        #expect(FileManager.default.fileExists(atPath: gitDir.appendingPathComponent("worktrees/gone/gitdir").path))
    }

    @Test func logOfAllHoldsTheMergeAndTheCommitCap() async throws {
        let shared = try SharedRepo.require()

        let response = try await shared.client.run(.log(.all(heads: [])))

        #expect(response.outputs["log"]?.contains(shared.merge.value + "\u{0}") == true)
        #expect(response.limit == 50_000)
    }

    @Test func logOfAllHoldsTheCommitsOnlyTheHeadsReach() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("README.md", "# Demo\n")
        let initial = try builder.commit("Initial commit")
        try builder.checkout(initial)
        try builder.write("agent.txt", "work\n")
        let detachedWork = try builder.commit("Detached work")
        try builder.checkout("main")
        _ = try builder.addWorktree(detachedAt: detachedWork, folder: "agent")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let withHeads = try await client.run(.log(.all(heads: [CommitHash(detachedWork)]))).outputs["log"] ?? ""
        let withoutHeads = try await client.run(.log(.all(heads: []))).outputs["log"] ?? ""

        #expect(logHashes(withHeads) == [detachedWork, initial])
        #expect(logHashes(withoutHeads) == [initial])
    }

    @Test func logHoldsEachCommitsCoAuthorsInTrailerOrderWithFoldedValuesUnfolded() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        let pair = try builder.commit(
            "Pair on parsing\n\nBody.\n\nCo-authored-by: Claude Sonnet 5 <noreply@anthropic.com>\nco-authored-by: Ada <ada@example.com>",
            allowEmpty: true
        )
        let folded = try builder.commit("Fold a trailer\n\nCo-authored-by: Claude\n  Sonnet 5 <noreply@anthropic.com>", allowEmpty: true)
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let coauthors = logCoauthors(try await client.run(.log(.head)).outputs["log"] ?? "")

        #expect(coauthors == [
            folded: "Claude Sonnet 5 <noreply@anthropic.com>",
            pair: "Claude Sonnet 5 <noreply@anthropic.com>\u{1F}Ada <ada@example.com>",
        ])
    }

    @Test func logHoldsNoCoAuthorsOutsideTheTrailerBlock() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        let followed = try builder.commit("Not a trailer\n\nCo-authored-by: Ada <ada@example.com>\n\nMore text after it.", allowEmpty: true)
        let subject = try builder.commit("Co-authored-by: Ada <ada@example.com>", allowEmpty: true)
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let coauthors = logCoauthors(try await client.run(.log(.head)).outputs["log"] ?? "")

        #expect(coauthors == [followed: "", subject: ""])
    }

    @Test func logOfARefHoldsOnlyItsHistory() async throws {
        let shared = try SharedRepo.require()

        let log = try await shared.client.run(.log(.ref(RefName("refs/heads/feature")))).outputs["log"] ?? ""

        #expect(log.contains(shared.feature.value))
        #expect(!log.contains(shared.merge.value))
    }

    @Test func logOfAnUnknownRefThrowsFailed() async throws {
        let shared = try SharedRepo.require()

        await #expect {
            try await shared.client.run(.log(.ref(RefName("refs/heads/missing"))))
        } throws: { error in
            guard case GitError.failed(exitCode: let code, stderr: _) = error else { return false }
            return code != 0
        }
    }

    @Test func logOfAnUnbornHEADIsEmpty() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let response = try await client.run(.log(.head))

        #expect(response.outputs == ["log": ""])
    }

    @Test func logOfARangeHoldsTheCommitsTheHeadHasAndTheBaseHasnt() async throws {
        let shared = try SharedRepo.require()

        let log = try await shared.client.run(.log(.range(base: shared.initial, head: shared.merge))).outputs["log"] ?? ""

        #expect(logHashes(log).sorted() == [shared.feature, shared.edit, shared.merge].map(\.value).sorted())
    }

    @Test func logOfARangeToAnUnbornHEADIsEmpty() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("a.txt", "one\n")
        let base = try CommitHash(builder.commit("Initial commit"))
        try builder.checkoutOrphan("other")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let response = try await client.run(.log(.range(base: base, head: nil)))

        #expect(response.outputs == ["log": ""])
    }

    @Test func commitShowsTheFullMessage() async throws {
        let shared = try SharedRepo.require()

        let show = try await shared.client.run(.commit(shared.merge)).outputs["show"] ?? ""

        #expect(show.hasPrefix(shared.merge.value + "\u{0}"))
        #expect(show.contains("Merge feature\n\nBrings in the feature.\n"))
    }

    @Test func changesHoldTheRenamedPath() async throws {
        let shared = try SharedRepo.require()

        let diffTree = try await shared.client.run(.changes(shared.rename, .commit(shared.merge))).outputs["diffTree"] ?? ""

        #expect(diffTree.contains("\u{0}src/util.txt\u{0}src/helpers.txt\u{0}"))
    }

    @Test func changesOfTheRootCommitCompareTheEmptyTree() async throws {
        let shared = try SharedRepo.require()

        let diffTree = try await shared.client.run(.changes(shared.initial, .emptyTree)).outputs["diffTree"] ?? ""

        #expect(diffTree.contains("\u{0}README.md\u{0}"))
    }

    @Test func fileDiffOfATextFileIsAPatch() async throws {
        let shared = try SharedRepo.require()

        let diff = try await shared.client.run(
            .fileDiff(commit: shared.rename, parent: .commit(shared.merge), path: RepoPath("src/helpers.txt"), oldPath: RepoPath("src/util.txt"), context: .hunks)
        ).outputs["diff"] ?? ""

        #expect(diff.contains("+++ b/src/helpers.txt\n"))
        #expect(!diff.contains("Binary files"))
    }

    @Test func resolveCommitGivesTheFullHashOfACommitRevision() async throws {
        let shared = try SharedRepo.require()

        #expect(try await shared.client.resolveCommit(Revision("HEAD")) == shared.binary)
        #expect(try await shared.client.resolveCommit(Revision("HEAD~1")) == shared.rename)
        #expect(try await shared.client.resolveCommit(Revision(String(shared.feature.value.prefix(7)))) == shared.feature)
    }

    @Test func resolveCommitPeelsAnAnnotatedTag() async throws {
        let shared = try SharedRepo.require()

        #expect(try await shared.client.resolveCommit(Revision("v1.0")) == shared.merge)
    }

    @Test(arguments: ["missing", "HEAD^{tree}", "HEAD:README.md"])
    func resolveCommitGivesNilForARevisionNamingNoCommit(raw: String) async throws {
        let shared = try SharedRepo.require()

        #expect(try await shared.client.resolveCommit(Revision(raw)) == nil)
    }

    @Test func mergeBasesOfABranchAndTheBranchItForkedFromAreTheForkPoint() async throws {
        let shared = try SharedRepo.require()

        #expect(try await shared.client.mergeBases(shared.feature, shared.edit) == [shared.initial])
    }

    @Test func mergeBasesOfACrissCrossMergeAreBothForksNewestFirst() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("README.md", "# Demo\n")
        try builder.commit("Initial commit")
        try builder.branch("x")
        try builder.branch("y")
        try builder.checkout("x")
        try builder.write("x.txt", "x\n")
        let x = try builder.commit("Work on x")
        try builder.checkout("y")
        try builder.write("y.txt", "y\n")
        let y = try builder.commit("Work on y")
        try builder.checkout("x")
        let xMerge = try builder.merge(["y"], message: "Merge y into x")
        try builder.checkout("y")
        let yMerge = try builder.merge([x], message: "Merge x into y")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        // `git merge-base x y`, without --all, prints "Work on y"
        #expect(try await client.mergeBases(CommitHash(xMerge), CommitHash(yMerge)) == [CommitHash(y), CommitHash(x)])
    }

    @Test func mergeBasesOfUnrelatedHistoriesAreNone() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("a.txt", "one\n")
        let main = try CommitHash(builder.commit("Initial commit"))
        try builder.checkoutOrphan("other")
        try builder.write("b.txt", "two\n")
        let other = try CommitHash(builder.commit("Unrelated root"))
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        #expect(try await client.mergeBases(main, other) == [])
    }

    @Test func blobsReportEachBlobAndTheContentOfSmallOnes() async throws {
        let shared = try SharedRepo.require()

        let outputs = try await shared.client.run(.blobs([shared.logoBlob, shared.readmeBlob])).outputs

        #expect(outputs["check"] == "\(shared.logoBlob.value) blob 6\n\(shared.readmeBlob.value) blob 14\n")
        #expect(outputs["small"] == "\(shared.logoBlob.value) blob 6\n\u{FFFD}PNG\u{0}\u{3}\n\(shared.readmeBlob.value) blob 14\n# Demo\n\nMore.\n\n")
    }

    @Test func blobsAcceptMoreIdsThanOneCommandsInput() async throws {
        let shared = try SharedRepo.require()

        let check = try await shared.client.run(.blobs(Array(repeating: shared.readmeBlob, count: 500))).outputs["check"] ?? ""

        #expect(check.split(separator: "\n").count == 500)
    }

    @Test func uncommittedListsEachTrackedChangeOnceAndTheUntrackedFilesWithoutIgnoredOrTouchedOnes() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        for (path, text) in [
            ("edited.txt", "one\n"), ("both.txt", "two\n"), ("moved.txt", "three\n"), ("deleted.txt", "four\n"), ("removed.txt", "five\n"),
            ("run.sh", "echo six\n"), ("touched.txt", "seven\n"),
        ] {
            try builder.write(path, text)
        }
        try builder.commit("Initial commit")
        try builder.write("edited.txt", "one\nmore\n")
        try builder.write("both.txt", "two\nstaged\n")
        try builder.stage("both.txt")
        try builder.write("both.txt", "two\nstaged\nunstaged\n")
        try builder.stageMove("moved.txt", to: "src/moved.txt")
        try builder.delete("deleted.txt")
        try builder.stageDeletion("removed.txt")
        try builder.chmod("run.sh", 0o755)
        try builder.write("notes/todo.txt", "eight\n")
        try builder.write(".git/info/exclude", "*.log\n")
        try builder.write("debug.log", "nine\n")
        try builder.touch("touched.txt")
        try builder.initRepository(in: "nested")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await client.run(.uncommitted(base: nil)).outputs
        let status = outputs["status"] ?? ""

        #expect(rawEntries(outputs["diffIndex"] ?? "").sorted() == [
            "D deleted.txt", "D removed.txt", "M both.txt", "M edited.txt", "M run.sh", "M touched.txt", "R100 moved.txt src/moved.txt",
        ])
        #expect(status.contains("? notes/todo.txt\u{0}") && status.contains("? nested/\u{0}"))
        #expect(!status.contains("debug.log") && !status.contains("touched.txt"))
    }

    @Test func uncommittedAgainstABaseComparesTheWorkTreeWithItAndListsThePathsHEADChangedSinceIt() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        for (path, text) in [
            ("edited.txt", "one\n"), ("deleted.txt", "two\n"), ("reverted.txt", "three\n"), ("touched.txt", "four\n"), ("local.txt", "five\n"),
        ] {
            try builder.write(path, text)
        }
        let base = try CommitHash(builder.commit("Base"))
        try builder.write("edited.txt", "one\nmore\n")
        try builder.write("added.txt", "six\n")
        try builder.delete("deleted.txt")
        try builder.write("reverted.txt", "three\nchanged\n")
        try builder.commit("Edit, add and delete")
        try builder.write("reverted.txt", "three\n")
        try builder.touch("touched.txt")
        try builder.write("local.txt", "five\nlocal\n")
        try builder.write("notes/todo.txt", "seven\n")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await client.run(.uncommitted(base: base)).outputs
        let withoutBase = try await client.run(.uncommitted(base: nil)).outputs

        #expect(rawEntries(outputs["diffIndex"] ?? "").sorted() == [
            "A added.txt", "D deleted.txt", "M edited.txt", "M local.txt", "M reverted.txt", "M touched.txt",
        ])
        #expect(outputs["treeDiff"] == "added.txt\u{0}deleted.txt\u{0}edited.txt\u{0}reverted.txt\u{0}")
        #expect(outputs["head"] == withoutBase["head"] && outputs["status"] == withoutBase["status"])
    }

    @Test func theUncommittedRequestsLeaveTheIndexUntouched() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("edited.txt", "one\n")
        try builder.write("touched.txt", "two\n")
        let head = try CommitHash(builder.commit("Initial commit"))
        try builder.write("edited.txt", "one\nmore\n")
        try builder.write("notes/todo.txt", "three\n")
        try builder.touch("touched.txt")
        let index = builder.root.appendingPathComponent(".git/index")
        let before = try fileState(index)
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        _ = try await client.run(.uncommitted(base: nil))
        _ = try await client.run(.uncommitted(base: head))
        for path in ["edited.txt", "touched.txt"] {
            _ = try await client.run(.uncommittedDiff(parent: .commit(head), path: RepoPath(path), oldPath: nil, context: .hunks))
        }
        _ = try await client.run(.untrackedDiff(RepoPath("notes/todo.txt")))

        #expect(try fileState(index) == before)
        #expect(!FileManager.default.fileExists(atPath: index.path + ".lock"))
    }

    @Test func uncommittedAgainstAVersionPairsEachUntrackedFileItKeptWithTheBlobTheFileWouldBeKeptAs() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("a.txt", "a\n")
        try builder.commit("Initial commit")
        try builder.write("same.txt", "same\n")
        try builder.write("edited.txt", "one\ntwo\n")
        try builder.write("gone.txt", "gone\n")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))
        let version = try #require(try await keep(client, builder))
        try builder.write("edited.txt", "one\n2\n")
        try builder.delete("gone.txt")
        try builder.write("new.txt", "new\n")
        let index = builder.root.appendingPathComponent(".git/index")
        let (indexBefore, objectsBefore) = (try fileState(index), try objectFiles(builder))

        let outputs = try await client.run(.uncommitted(base: version.hash)).outputs
        let withoutBase = try await client.run(.uncommitted(base: nil)).outputs

        #expect(try fileState(index) == indexBefore)
        #expect(try objectFiles(builder) == objectsBefore)
        let next = try #require(try await keep(client, builder))
        let (kept, working) = (try builder.revParse("\(version.hash.value):edited.txt"), try builder.revParse("\(next.hash.value):edited.txt"))
        let same = try builder.revParse("\(version.hash.value):same.txt")
        #expect(outputs["keptUntracked"] == "\(kept)\u{0}\(working)\u{0}edited.txt\u{0}\(same)\u{0}\(same)\u{0}same.txt\u{0}")
        #expect(withoutBase["keptUntracked"] == nil)
    }

    @Test func uncommittedAgainstAVersionKeepsGitLFSsFilterSoAnUnchangedLFSFileKeptUntrackedPairsWithItsOwnBlob() async throws {
        let (builder, _) = try lfsRepo()
        defer { try? builder.remove() }
        try builder.write("c.bin", "new\n")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))
        let version = try #require(try await keep(client, builder))

        let kept = try await client.run(.uncommitted(base: version.hash)).outputs["keptUntracked"]

        let blob = try builder.revParse("\(version.hash.value):c.bin")
        #expect(kept == "\(blob)\u{0}\(blob)\u{0}c.bin\u{0}")
    }

    @Test func uncommittedAgainstAVersionLeavesOutAnUntrackedFileWhereTheVersionKeptAnotherKindOfEntry() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("a.txt", "a\n")
        try builder.commit("Initial commit")
        try builder.symlink("link.txt", to: "a.txt")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))
        let version = try #require(try await keep(client, builder))
        try builder.delete("link.txt")
        try builder.write("link.txt", "a\n")

        let outputs = try await client.run(.uncommitted(base: version.hash)).outputs

        #expect(outputs["keptUntracked"] == "")
    }

    @Test func uncommittedDiffOfAnUntrackedFileAVersionKeptComparesItWithTheVersionsBlob() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("a.txt", "a\n")
        try builder.commit("Initial commit")
        try builder.write("notes/chapter.md", fiftyLines(changing: nil))
        try builder.write("run.sh", "echo one\n")
        try builder.chmod("run.sh", 0o755)
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))
        let version = try #require(try await keep(client, builder))
        try builder.write("notes/chapter.md", fiftyLines(changing: 25))
        try builder.write("run.sh", "echo two\n")
        let index = builder.root.appendingPathComponent(".git/index")
        let (indexBefore, objectsBefore) = (try fileState(index), try objectFiles(builder))
        let diff = { (path: String, context: DiffContext) in
            try await client.run(.uncommittedDiff(parent: .commit(version.hash), path: RepoPath(path), oldPath: nil, context: context)).outputs["diff"] ?? ""
        }

        let hunks = try await diff("notes/chapter.md", .hunks), whole = try await diff("notes/chapter.md", .wholeFile)
        let script = try await diff("run.sh", .hunks)

        let kept = try builder.revParse("\(version.hash.value):notes/chapter.md").prefix(7)
        #expect(hunks.hasPrefix("diff --git a/notes/chapter.md b/notes/chapter.md\nindex \(kept).."))
        #expect(hunks.contains("\n--- a/notes/chapter.md\n+++ b/notes/chapter.md\n@@ -22,7 +22,7 @@ Line 21\n"))
        #expect(hunkBodies(whole) == ["@@ -1,50 +1,50 @@\n" + wholeFilePatch(changing: 25)])
        #expect(!script.contains("mode") && script.hasSuffix("--- a/run.sh\n+++ b/run.sh\n@@ -1 +1 @@\n-echo one\n+echo two\n"))
        #expect(try fileState(index) == indexBefore)
        #expect(try objectFiles(builder) == objectsBefore)
    }

    @Test func uncommittedDiffOfAnUntrackedFileAVersionKeptNamesItQuotedWhenGitQuotesItsName() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("a.txt", "a\n")
        try builder.commit("Initial commit")
        try builder.write("my\tnotes.txt", "one\n")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))
        let version = try #require(try await keep(client, builder))
        try builder.write("my\tnotes.txt", "two\n")

        let diff = try await client.run(
            .uncommittedDiff(parent: .commit(version.hash), path: RepoPath("my\tnotes.txt"), oldPath: nil, context: .hunks)
        ).outputs["diff"] ?? ""

        #expect(diff.hasPrefix("diff --git \"a/my\\tnotes.txt\" \"b/my\\tnotes.txt\"\n"))
        #expect(diff.hasSuffix("--- \"a/my\\tnotes.txt\"\n+++ \"b/my\\tnotes.txt\"\n@@ -1 +1 @@\n-one\n+two\n"))
    }

    @Test func uncommittedDiffOfAFileThatIsTrackedOrAbsentFromTheVersionIsUnchanged() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("a.txt", "a\n")
        try builder.commit("Initial commit")
        try builder.write("notes.txt", "notes\n")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))
        let version = try #require(try await keep(client, builder))
        try builder.delete("notes.txt")
        try builder.write("a.txt", "a\nb\n")
        try builder.write("new.txt", "new\n")
        let diff = { (path: String) in
            try await client.run(.uncommittedDiff(parent: .commit(version.hash), path: RepoPath(path), oldPath: nil, context: .hunks)).outputs["diff"] ?? ""
        }

        let (deleted, edited, added) = (try await diff("notes.txt"), try await diff("a.txt"), try await diff("new.txt"))

        #expect(deleted.contains("deleted file mode 100644\n") && deleted.hasSuffix("+++ /dev/null\n@@ -1 +0,0 @@\n-notes\n"))
        #expect(edited.hasSuffix("@@ -1 +1,2 @@\n a\n+b\n"))
        #expect(added == "")
    }

    @Test func uncommittedOfAnUnbornHEADComparesTheEmptyTree() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("staged.txt", "one\n")
        try builder.stage("staged.txt")
        try builder.write("untracked.txt", "two\n")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await client.run(.uncommitted(base: nil)).outputs

        #expect(outputs["head"] == "")
        #expect(rawEntries(outputs["diffIndex"] ?? "") == ["A staged.txt"])
        #expect(outputs["status"]?.contains("? untracked.txt\u{0}") == true)
    }

    @Test func aConflictedFileIsUnmergedInStatusAndItsDiffHoldsTheMarkers() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("story.txt", "base\n")
        let head = try CommitHash(builder.commit("Initial commit"))
        try builder.conflict("story.txt", ours: "ours\n", theirs: "theirs\n")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let status = try await client.run(.uncommitted(base: nil)).outputs["status"] ?? ""
        let diff = try await client.run(.uncommittedDiff(parent: .commit(head), path: RepoPath("story.txt"), oldPath: nil, context: .hunks)).outputs["diff"] ?? ""

        #expect(status.hasPrefix("u UU ") && status.hasSuffix(" story.txt\u{0}"))
        #expect(diff.contains("-base\n+<<<<<<< ours\n+ours\n+=======\n+theirs\n+>>>>>>> theirs\n"))
    }

    @Test func uncommittedDiffOfAStagedMoveWithAnEditIsOnePatchWithBothPaths() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("src/util.txt", "one\ntwo\nthree\nfour\nfive\n")
        let head = try CommitHash(builder.commit("Initial commit"))
        try builder.stageMove("src/util.txt", to: "src/helpers.txt")
        try builder.write("src/helpers.txt", "one\ntwo\n3\nfour\nfive\n")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let diff = try await client.run(
            .uncommittedDiff(parent: .commit(head), path: RepoPath("src/helpers.txt"), oldPath: RepoPath("src/util.txt"), context: .hunks)
        ).outputs["diff"] ?? ""

        #expect(diff.hasPrefix("diff --git a/src/util.txt b/src/helpers.txt\n") && diff.components(separatedBy: "diff --git ").count == 2)
        #expect(diff.contains("rename from src/util.txt\nrename to src/helpers.txt\n"))
    }

    @Test func workingHoldsTheSizeAndTheContentUpTo1024BytesAndOnlyTheSizePastThem() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        let full = String(repeating: "a", count: 1023) + "\n"
        try builder.write("small.txt", "hello\n")
        try builder.write("full.txt", full)
        try builder.write("large.txt", String(repeating: "b", count: 1024) + "\n")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let working = try await ["small.txt", "full.txt", "large.txt"].asyncMap { try await client.run(.untrackedDiff(RepoPath($0))).outputs["working"] }

        #expect(working == ["6\nhello\n", "1024\n" + full, "1025\n"])
    }

    @Test func workingIsEmptyForADeletedFile() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("gone.txt", "one\n")
        let head = try CommitHash(builder.commit("Initial commit"))
        try builder.delete("gone.txt")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await client.run(.uncommittedDiff(parent: .commit(head), path: RepoPath("gone.txt"), oldPath: nil, context: .hunks)).outputs

        #expect(outputs["diff"]?.contains("deleted file mode 100644\n") == true)
        #expect(outputs["working"] == "")
    }

    @Test func workingIsEmptyForASymlinkAndForAPathThroughASymlinkedFolder() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("real/file.txt", "inside\n")
        try builder.symlink("link.txt", to: "real/file.txt")
        try builder.symlink("linked", to: "real")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let working = try await ["link.txt", "linked/file.txt"].asyncMap { try await client.run(.untrackedDiff(RepoPath($0))).outputs["working"] }

        #expect(working == ["", ""])
    }

    @Test func contentAtACommitIsTheEntryAndTheFilesExactBytesInBase64() async throws {
        let (builder, commit) = try contentRepo()
        defer { try? builder.remove() }
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await client.run(.content(at: commit, path: RepoPath("images/cover.png"))).outputs

        #expect(outputs["entry"] == "100644 blob \(try builder.revParse("HEAD:images/cover.png")) 6\u{0}")
        #expect(outputs["content"] == Data(coverBytes).base64EncodedString())
    }

    @Test func contentAtACommitOfAPathItLacksIsEmpty() async throws {
        let (builder, commit) = try contentRepo()
        defer { try? builder.remove() }
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await client.run(.content(at: commit, path: RepoPath("images/missing.png"))).outputs

        #expect(outputs == ["entry": "", "content": ""])
    }

    @Test func contentAtACommitOfAFolderASymlinkOrASubmoduleIsItsEntryWithoutContent() async throws {
        let (builder, commit) = try contentRepo()
        defer { try? builder.remove() }
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await ["images", "link.png", "vendor"].asyncMap { try await client.run(.content(at: commit, path: RepoPath($0))).outputs }

        #expect(outputs.map { $0["entry"]?.split(separator: " ").prefix(2).joined(separator: " ") } == ["040000 tree", "120000 blob", "160000 commit"])
        #expect(outputs.map { $0["content"] } == ["", "", ""])
    }

    @Test func contentOverTheLimitIsTheEntryOrTheSizeWithoutContent() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("large.bin", bytes: Data(count: GitClient.contentLimit + 1))
        let commit = try CommitHash(builder.commit("Add a large file"))
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let committed = try await client.run(.content(at: commit, path: RepoPath("large.bin"))).outputs
        let working = try await client.run(.content(at: nil, path: RepoPath("large.bin"))).outputs

        #expect(committed == ["entry": "100644 blob \(try builder.revParse("HEAD:large.bin")) 10485761\u{0}", "content": ""])
        #expect(working == ["working": "10485761\n", "content": ""])
    }

    @Test func contentInTheWorkingTreeIsTheFilesSizeAndExactBytesInBase64() async throws {
        let (builder, _) = try contentRepo()
        defer { try? builder.remove() }
        try builder.write("images/cover.png", bytes: Data(coverBytes + [0x01]))
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await client.run(.content(at: nil, path: RepoPath("images/cover.png"))).outputs

        #expect(outputs == ["working": "7\n", "content": Data(coverBytes + [0x01]).base64EncodedString()])
    }

    @Test func contentInTheWorkingTreeOfASymlinkAPathThroughASymlinkedFolderOrAMissingFileIsEmpty() async throws {
        let (builder, _) = try contentRepo()
        defer { try? builder.remove() }
        try builder.symlink("linked", to: "images")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await ["link.png", "linked/cover.png", "images/missing.png"].asyncMap {
            try await client.run(.content(at: nil, path: RepoPath($0))).outputs
        }

        #expect(outputs == Array(repeating: ["working": "", "content": ""], count: 3))
    }

    @Test func fileContentAtACommitIsTheFilesExactBytesAbsentWithoutAnEntryAndNotRegularForASymlinkOrASubmodule() async throws {
        let (builder, commit) = try contentRepo()
        defer { try? builder.remove() }
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let contents = try await ["images/cover.png", "images/missing.png", "link.png", "vendor"].asyncMap {
            try await client.fileContent(at: commit, path: RepoPath($0))
        }

        #expect(contents == [.present(Data(coverBytes)), .absent, .notRegular, .notRegular])
    }

    @Test func fileContentInTheWorkingTreeIsTheFilesExactBytesAndAbsentForASymlinkAPathThroughOneOrAMissingFile() async throws {
        let (builder, _) = try contentRepo()
        defer { try? builder.remove() }
        try builder.write("images/cover.png", bytes: Data(coverBytes + [0x01]))
        try builder.symlink("linked", to: "images")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let contents = try await ["images/cover.png", "link.png", "linked/cover.png", "images/missing.png"].asyncMap {
            try await client.fileContent(at: nil, path: RepoPath($0))
        }

        #expect(contents == [.present(Data(coverBytes + [0x01])), .absent, .absent, .absent])
    }

    @Test func fileContentOverTheLimitIsTooLargeWithItsSizeAtACommitAndInTheWorkingTree() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("large.bin", bytes: Data(count: GitClient.contentLimit + 1))
        let commit = try CommitHash(builder.commit("Add a large file"))
        try builder.write("large.bin", bytes: Data(count: GitClient.contentLimit + 2))
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let committed = try await client.fileContent(at: commit, path: RepoPath("large.bin"))
        let working = try await client.fileContent(at: nil, path: RepoPath("large.bin"))

        #expect(committed == .tooLarge(size: GitClient.contentLimit + 1))
        #expect(working == .tooLarge(size: GitClient.contentLimit + 2))
    }

    @Test func fileContentAtTheLimitIsPresent() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("full.bin", bytes: Data(repeating: 7, count: GitClient.contentLimit))
        let commit = try CommitHash(builder.commit("Add a full file"))
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let committed = try await client.fileContent(at: commit, path: RepoPath("full.bin"))
        let working = try await client.fileContent(at: nil, path: RepoPath("full.bin"))

        #expect(committed == .present(Data(repeating: 7, count: GitClient.contentLimit)))
        #expect(working == committed)
    }

    @Test func copyFileWritesTheExactBytesOfAFileAtACommitAndOfTheWorkingFileLeavingTheIndexUntouched() async throws {
        let builder = try RepoBuilder(), copies = try CopyFolder()
        defer { try? builder.remove(); copies.remove() }
        let path = try RepoPath("médias/été 夏.psd"), bytes = Data([0x38, 0x00, 0x0D, 0x0A, 0xFF, 0x00])
        try builder.write(path.value, bytes: bytes)
        let commit = try CommitHash(builder.commit("Add the artwork"))
        try builder.write(path.value, bytes: bytes + [0x00, 0x01])
        let index = builder.root.appendingPathComponent(".git/index")
        let before = try fileState(index)
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let committed = try await client.copyFile(at: commit, path: path, limit: 100, to: copies.file("committed"))
        let working = try await client.copyFile(at: nil, path: path, limit: 100, to: copies.file("working"))

        #expect(committed == .copied(size: 6) && working == .copied(size: 8))
        #expect(try Data(contentsOf: copies.file("committed")) == bytes)
        #expect(try Data(contentsOf: copies.file("working")) == bytes + [0x00, 0x01])
        #expect(try fileState(index) == before)
        #expect(!FileManager.default.fileExists(atPath: index.path + ".lock"))
    }

    @Test func copyFileOfAMissingPathASymlinkOrASubmoduleGivesItsStateAndWritesNothing() async throws {
        let (builder, commit) = try contentRepo(), copies = try CopyFolder()
        defer { try? builder.remove(); copies.remove() }
        try builder.symlink("linked", to: "images")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let committed = try await ["images/missing.png", "link.png", "vendor"].asyncMap {
            try await client.copyFile(at: commit, path: RepoPath($0), limit: 100, to: copies.file("copy"))
        }
        let working = try await ["images/missing.png", "link.png", "linked/cover.png", "vendor"].asyncMap {
            try await client.copyFile(at: nil, path: RepoPath($0), limit: 100, to: copies.file("copy"))
        }

        #expect(committed == [.absent, .notRegular, .notRegular])
        #expect(working == [.absent, .absent, .absent, .absent])
        #expect(try copies.names() == [])
    }

    @Test func copyFileOverTheLimitIsTooLargeWithItsSizeAndWritesNothingAndAtTheLimitIsCopied() async throws {
        let (builder, commit) = try contentRepo(), copies = try CopyFolder()
        defer { try? builder.remove(); copies.remove() }
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))
        let path = try RepoPath("images/cover.png")

        for version in [commit, nil] {
            #expect(try await client.copyFile(at: version, path: path, limit: 5, to: copies.file("copy")) == .tooLarge(size: 6))
        }
        #expect(try copies.names() == [])
        for (name, version) in [("committed", commit), ("working", nil)] {
            #expect(try await client.copyFile(at: version, path: path, limit: 6, to: copies.file(name)) == .copied(size: 6))
        }
    }

    @Test func aLockedWorkingFilesCopyCanBeDeletedAndTheFileStaysLocked() async throws {
        let (builder, _) = try contentRepo(), copies = try CopyFolder()
        let file = builder.root.appendingPathComponent("images/cover.png").path
        defer {
            try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: file)
            try? builder.remove()
            copies.remove()
        }
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: file)

        let copied = try await client.copyFile(at: nil, path: RepoPath("images/cover.png"), limit: 100, to: copies.file("copy"))

        #expect(copied == .copied(size: 6))
        #expect(throws: Never.self) { try FileManager.default.removeItem(at: copies.file("copy")) }
        #expect(try FileManager.default.attributesOfItem(atPath: file)[.immutable] as? Bool == true)
    }

    @Test func copyFileThatCantBeWrittenFailsNamingTheFile() async throws {
        let (builder, commit) = try contentRepo(), copies = try CopyFolder()
        defer { try? builder.remove(); copies.remove() }
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))
        let file = copies.file("missing/copy")

        for version in [commit, nil] {
            await #expect { try await client.copyFile(at: version, path: RepoPath("images/cover.png"), limit: 100, to: file) } throws: {
                guard case .failed(_, let message)? = $0 as? GitError else { return false }
                return message.contains(file.path)
            }
        }
    }

    @Test func entriesAtACommitListThePathsThatExistInTreeOrderWithTheirModeTypeIdAndSize() async throws {
        let (builder, commit) = try siteRepo()
        defer { try? builder.remove() }
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))
        let paths = try ["link.html", "public/index.html", "index.html", "docs"].map(RepoPath.init)

        let outputs = try await client.run(.entries(at: commit, paths: paths)).outputs

        #expect(outputs == ["entries": [
            "040000 tree \(try builder.revParse("HEAD:docs")) -\tdocs", "100644 blob \(try builder.revParse("HEAD:index.html")) 42\tindex.html",
            "120000 blob \(try builder.revParse("HEAD:link.html")) 10\tlink.html",
        ].map { $0 + "\u{0}" }.joined()])
    }

    @Test func entriesAtACommitOfAFolderAndAFileInItListOnlyTheFile() async throws {
        let (builder, commit) = try siteRepo()
        defer { try? builder.remove() }
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await client.run(.entries(at: commit, paths: [try RepoPath("docs"), try RepoPath("docs/index.html")])).outputs

        #expect(outputs == ["entries": "100644 blob \(try builder.revParse("HEAD:docs/index.html")) 22\tdocs/index.html\u{0}"])
    }

    @Test func entriesInTheWorkingTreeListTheSizeOfEachRegularFileReachedThroughFolders() async throws {
        let (builder, _) = try siteRepo()
        defer { try? builder.remove() }
        try builder.symlink("linked", to: "docs")
        try builder.write("public/index.html", "<p>Public</p>\n")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))
        let paths = try ["link.html", "public/index.html", "linked/index.html", "index.html", "docs", "site/index.html"].map(RepoPath.init)

        let outputs = try await client.run(.entries(at: nil, paths: paths)).outputs

        #expect(outputs == ["working": "14\tpublic/index.html\u{0}42\tindex.html\u{0}"])
    }

    @Test func entriesInTheWorkingTreeLeaveOutIgnoredFiles() async throws {
        let (builder, _) = try siteRepo()
        defer { try? builder.remove() }
        try builder.write(".gitignore", "public/\n")
        try builder.write("public/index.html", "<p>Public</p>\n")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await client.run(.entries(at: nil, paths: try ["public/index.html", "index.html"].map(RepoPath.init))).outputs

        #expect(outputs == ["working": "42\tindex.html\u{0}"])
    }

    @Test func siteFilesListTheFilesUnderTheFoldersAtACommitWithoutAFolderItLacks() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        for path in ["app/page.tsx", "app/blog/[slug]/page.tsx", "app/über uns/page.tsx", "pages/index.js", "lib/db.ts", "app.ts"] {
            try builder.write(path, "x\n")
        }
        let commit = try CommitHash(builder.commit("Add the pages"))
        try builder.write("app/later/page.tsx", "x\n")
        try builder.commit("Add a later page")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await client.run(.siteFiles(at: commit, folders: try ["app", "src/app", "pages"].map(RepoPath.init))).outputs

        #expect(outputs == ["files": [
            "app/blog/[slug]/page.tsx", "app/page.tsx", "app/über uns/page.tsx", "pages/index.js",
        ].map { $0 + "\u{0}" }.joined()])
    }

    @Test func commitRepliesListTheCommitsHoldingTheReviewsLinesAnywhereInTheirMessagesNewestFirst() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.config("grep.patternType", "fixed")
        let messages = [
            "Among trailers\n\nHeres-Reply: 1f3a-1 One\nCo-Authored-By: A <a@example.com>\n",
            "Above a blank line\n\nHeres-Reply: 1f3a-2 Two\n\nCo-Authored-By: A <a@example.com>\n",
            "In lowercase, without a space\n\nheres-reply:1f3a-3 Three\n",
        ]
        let commits = try messages.map { try builder.commit($0, allowEmpty: true) }
        try builder.commit("Another review's code\n\nHeres-Reply: 2b4c-1 Other\n", allowEmpty: true)
        try builder.commit("Not at a line's start\n\nSee Heres-Reply: 1f3a-1 One\n", allowEmpty: true)
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await client.run(.commitReplies(code: ReviewCode("1f3a"), since: 0)).outputs

        #expect(outputs == ["log": [
            "\(commits[2])\u{0}1700000180\u{0}\(messages[2])\u{0}", "\(commits[1])\u{0}1700000120\u{0}\(messages[1])\u{0}",
            "\(commits[0])\u{0}1700000060\u{0}\(messages[0])\u{0}",
        ].joined()])
    }

    @Test func commitRepliesLeaveOutCommitsOlderThanTheTime() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.commit("Older\n\nHeres-Reply: 1f3a-1 One\n", allowEmpty: true)
        let newer = try builder.commit("Newer\n\nHeres-Reply: 1f3a-1 Two\n", allowEmpty: true)
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let log = try await client.run(.commitReplies(code: ReviewCode("1f3a"), since: 1_700_000_120)).outputs["log"]

        #expect(log.map(replyCommits) == [newer])
    }

    @Test func commitRepliesReadRemoteBranchesAndADetachedHEADButNotTagsOrHeresVersions() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.commit("Start", allowEmpty: true)
        var commits: [String] = []
        for (index, ref) in ["refs/remotes/origin/draft", "refs/tags/v1", "refs/heres/versions/7e3872bc71392013/x"].enumerated() {
            try builder.checkout("main")
            try builder.checkout("--detach")
            commits.append(try builder.commit("On \(ref)\n\nHeres-Reply: 1f3a-\(index + 1) Done\n", allowEmpty: true))
            try builder.updateRef(ref, to: "HEAD")
        }
        try builder.checkout("main")
        try builder.checkout("--detach")
        let detached = try builder.commit("Detached\n\nHeres-Reply: 1f3a-4 Done\n", allowEmpty: true)
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let log = try await client.run(.commitReplies(code: ReviewCode("1f3a"), since: 0)).outputs["log"]

        #expect(log.map(replyCommits) == [detached, commits[0]])
    }

    @Test func commitRepliesReadTheBranchesWhileHEADIsUnborn() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        let commit = try builder.commit("Start\n\nHeres-Reply: 1f3a-1 One\n", allowEmpty: true)
        try builder.checkoutOrphan("fresh")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let log = try await client.run(.commitReplies(code: ReviewCode("1f3a"), since: 0)).outputs["log"]

        #expect(log.map(replyCommits) == [commit])
    }

    @Test func commitRepliesOfARepoWithoutCommitsAreEmpty() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        #expect(try await client.run(.commitReplies(code: ReviewCode("1f3a"), since: 0)).outputs == ["log": ""])
    }

    @Test func commitsWithTheSameFilesFindTheSamePictures() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("index.html", "one\n")
        let first = try CommitHash(builder.commit("One"))
        let same = try CommitHash(builder.commit("The same files", allowEmpty: true))
        try builder.write("index.html", "two\n")
        let changed = try CommitHash(builder.commit("Two"))
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))
        let folder = builder.directory.appendingPathComponent("site-pictures", isDirectory: true), commonDir = client.repo.commonDir
        let picture = SitePicture(version: first, address: "/", takenAt: Date(timeIntervalSince1970: 5), cut: [])
        try SitePictures.keep(picture, images: [1280: Data([1]), 390: Data([2])], tree: try await client.tree(of: first), commonDir: commonDir, in: folder)

        #expect(try SitePictures.pictures(tree: try await client.tree(of: same), commonDir: commonDir, in: folder) == [picture])
        #expect(try SitePictures.pictures(tree: try await client.tree(of: changed), commonDir: commonDir, in: folder) == [])
    }

    @Test func theTreeOfAnUnknownCommitFails() async throws {
        let shared = try SharedRepo.require()
        let unknown = try CommitHash(String(repeating: "d", count: 40))

        await #expect(throws: GitError.self) { try await shared.client.tree(of: unknown) }
    }

    @Test func mentionsAtACommitListTheFilesNamingAnyNameAsCommitAndPath() async throws {
        let (builder, commit) = try siteRepo()
        defer { try? builder.remove() }
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await client.run(.mentions(at: commit, root: nil, names: ["styles.css", "logo.png"])).outputs

        #expect(outputs == ["files": "\(commit.value):docs/index.html\u{0}\(commit.value):index.html\u{0}"])
    }

    @Test func mentionsUnderAFolderListOnlyItsFiles() async throws {
        let (builder, commit) = try siteRepo()
        defer { try? builder.remove() }
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await client.run(.mentions(at: commit, root: try RepoPath("docs"), names: ["styles.css"])).outputs

        #expect(outputs == ["files": "\(commit.value):docs/index.html\u{0}"])
    }

    @Test func mentionsOfANameNoFileHoldsAreEmpty() async throws {
        let (builder, commit) = try siteRepo()
        defer { try? builder.remove() }
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await client.run(.mentions(at: commit, root: nil, names: ["missing.css"])).outputs

        #expect(outputs == ["files": ""])
    }

    @Test func mentionsInTheWorkingTreeSearchItsFilesAndUntrackedOnesAsPaths() async throws {
        let (builder, _) = try siteRepo()
        defer { try? builder.remove() }
        try builder.write("index.html", "<p>No styles</p>\n")
        try builder.write("draft.html", "<img src=\"logo.png\">\n")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await client.run(.mentions(at: nil, root: nil, names: ["styles.css", "logo.png"])).outputs

        #expect(outputs == ["files": "docs/index.html\u{0}draft.html\u{0}"])
    }

    @Test func mentionsIgnoreTheRepositorysLineNumberAndColumnSettings() async throws {
        let (builder, commit) = try siteRepo()
        defer { try? builder.remove() }
        try builder.config("grep.lineNumber", "true")
        try builder.config("grep.column", "true")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await client.run(.mentions(at: commit, root: try RepoPath("docs"), names: ["styles.css"])).outputs

        #expect(outputs == ["files": "\(commit.value):docs/index.html\u{0}"])
    }

    @Test func mentionsInTheWorkingTreeIgnoreTheRepositorysSubmoduleRecurseSetting() async throws {
        let (builder, _) = try siteRepo()
        defer { try? builder.remove() }
        try builder.config("submodule.recurse", "true")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let outputs = try await client.run(.mentions(at: nil, root: nil, names: ["styles.css"])).outputs

        #expect(outputs == ["files": "docs/index.html\u{0}index.html\u{0}"])
    }

    @Test func fileDiffWithWholeFileContextIsOneHunkHoldingEveryLine() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("chapter.md", fiftyLines(changing: nil))
        let parent = try CommitHash(builder.commit("Add the chapter"))
        try builder.write("chapter.md", fiftyLines(changing: 25))
        let commit = try CommitHash(builder.commit("Edit line 25"))
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let diff = try await client.run(
            .fileDiff(commit: commit, parent: .commit(parent), path: RepoPath("chapter.md"), oldPath: nil, context: .wholeFile)
        ).outputs["diff"] ?? ""

        #expect(hunkBodies(diff) == ["@@ -1,50 +1,50 @@\n" + wholeFilePatch(changing: 25)])
    }

    @Test func uncommittedDiffWithWholeFileContextIsOneHunkHoldingEveryLine() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("chapter.md", fiftyLines(changing: nil))
        let head = try CommitHash(builder.commit("Add the chapter"))
        try builder.write("chapter.md", fiftyLines(changing: 10))
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let diff = try await client.run(
            .uncommittedDiff(parent: .commit(head), path: RepoPath("chapter.md"), oldPath: nil, context: .wholeFile)
        ).outputs["diff"] ?? ""

        #expect(hunkBodies(diff) == ["@@ -1,50 +1,50 @@\n" + wholeFilePatch(changing: 10)])
    }

    @Test func untrackedDiffOfATextFileIsAnAddedPatch() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("notes/todo.txt", "hello\n")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let diff = try await client.run(.untrackedDiff(RepoPath("notes/todo.txt"))).outputs["diff"] ?? ""

        #expect(diff.contains("new file mode 100644\n") && diff.hasSuffix("--- /dev/null\n+++ b/notes/todo.txt\n@@ -0,0 +1 @@\n+hello\n"))
    }

    @Test func untrackedDiffOfAFileWithANULByteIsBinary() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("data.bin", bytes: Data([0x61, 0x00, 0x62]))
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let diff = try await client.run(.untrackedDiff(RepoPath("data.bin"))).outputs["diff"] ?? ""

        #expect(diff.contains("Binary files /dev/null and b/data.bin differ\n"))
    }

    @Test func untrackedDiffOfASymlinkHasTheSymlinkMode() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.symlink("link.txt", to: "target.txt")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))

        let diff = try await client.run(.untrackedDiff(RepoPath("link.txt"))).outputs["diff"] ?? ""

        #expect(diff.contains("new file mode 120000\n") && diff.contains("+target.txt\n"))
    }

    @Test func untrackedDiffOfAFileDeletedAfterItWasListedThrowsThatGitCouldntReadIt() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("notes/todo.txt", "hello\n")
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))
        let status = try await client.run(.uncommitted(base: nil)).outputs["status"] ?? ""
        try builder.delete("notes/todo.txt")

        await #expect(throws: GitError.failed(
            exitCode: 1, stderr: "Git couldn't read “notes/todo.txt” in the working tree; it may have been moved or deleted."
        )) {
            try await client.run(.untrackedDiff(RepoPath("notes/todo.txt")))
        }
        #expect(status == "? notes/todo.txt\u{0}")
    }

    @Test func statusKeepsGitLFSsFilterSoATouchedLFSFileIsLeftOut() async throws {
        let (builder, _) = try lfsRepo()
        defer { try? builder.remove() }
        try builder.touch("a.bin")

        let status = try await makeRunner(home: builder.directory).run(.uncommittedStatus, in: builder.root)

        #expect(!status.contains("a.bin"))
    }

    @Test func theUncommittedDiffsNeverRunGitLFSsFilter() async throws {
        let (builder, marker) = try lfsRepo()
        defer { try? builder.remove() }
        let before = try CommitHash(builder.revParse("HEAD"))
        try builder.write("a.bin", "hello\nagain\n")
        try builder.commit("Edit an LFS file")
        try FileManager.default.removeItem(at: marker)
        try builder.write("b.bin", "world\nagain\n")
        try builder.write("c.bin", "new\n")
        let outside = builder.directory.appendingPathComponent("base.bin")
        try Data("old\n".utf8).write(to: outside)
        let runner = try makeRunner(home: builder.directory), head = try CommitHash(builder.revParse("HEAD"))
        let commands: [GitCommand] = [
            .uncommittedChanges(base: .commit(head), emptyTree: sha1EmptyTree), .uncommittedChanges(base: .commit(before), emptyTree: sha1EmptyTree),
            .changedPaths(base: before, head: .commit(head), emptyTree: sha1EmptyTree),
            .uncommittedFileDiff(base: .commit(head), path: try RepoPath("b.bin"), oldPath: nil, emptyTree: sha1EmptyTree),
            .untrackedFileDiff(path: try RepoPath("c.bin")), .untrackedFileDiff(path: try RepoPath("c.bin"), from: outside.path, context: .hunks),
        ]

        for command in commands { _ = try await runner.run(command, in: builder.root) }

        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }
}

private struct SharedRepo: Sendable {
    @TaskLocal static var current: SharedRepo?

    let home: URL, root: URL
    let client: GitClient
    let initial: CommitHash, feature: CommitHash, edit: CommitHash, merge: CommitHash, rename: CommitHash, binary: CommitHash
    let logoBlob: CommitHash, readmeBlob: CommitHash

    static func require() throws -> SharedRepo {
        try #require(current, "GitClientTests needs the SharedRepo.Scope trait")
    }

    struct Scope: SuiteTrait, TestScoping {
        func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
            let builder = try RepoBuilder()
            defer { try? builder.remove() }
            let shared = try await SharedRepo.build(builder)
            try await SharedRepo.$current.withValue(shared) { try await function() }
        }
    }

    private static func build(_ repo: RepoBuilder) async throws -> SharedRepo {
        try repo.write("README.md", "# Demo\n")
        try repo.write("src/util.txt", "one\ntwo\nthree\nfour\nfive\n")
        try repo.write("assets/logo.png", bytes: Data([0x89, 0x50, 0x4e, 0x47, 0x00, 0x01]))
        let initial = try repo.commit("Initial commit")
        try repo.branch("feature")
        try repo.checkout("feature")
        try repo.write("docs/feature.md", "Feature\n")
        let feature = try repo.commit("Add feature")
        try repo.checkout("main")
        try repo.write("README.md", "# Demo\n\nMore.\n")
        let edit = try repo.commit("Edit readme")
        let merge = try repo.merge(["feature"], message: "Merge feature\n\nBrings in the feature.")
        try repo.tag("v1.0", message: "Release 1.0")
        try repo.move("src/util.txt", to: "src/helpers.txt")
        try repo.write("src/helpers.txt", "one\ntwo\n3\nfour\nfive\n")
        let rename = try repo.commit("Rename util")
        try repo.write("assets/logo.png", bytes: Data([0x89, 0x50, 0x4e, 0x47, 0x00, 0x03]))
        let binary = try repo.commit("Change logo")
        return SharedRepo(
            home: repo.directory, root: repo.root,
            client: try await GitClient.open(repo.root, runner: makeRunner(home: repo.directory)),
            initial: try CommitHash(initial), feature: try CommitHash(feature), edit: try CommitHash(edit), merge: try CommitHash(merge),
            rename: try CommitHash(rename), binary: try CommitHash(binary),
            logoBlob: try CommitHash(repo.revParse("HEAD:assets/logo.png")), readmeBlob: try CommitHash(repo.revParse("HEAD:README.md"))
        )
    }
}

private let sha1EmptyTree = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"

// a PNG signature's first bytes and bytes that aren't UTF-8
private let coverBytes: [UInt8] = [0x89, 0x50, 0x4e, 0x47, 0xff, 0xfe]

private func contentRepo() throws -> (RepoBuilder, commit: CommitHash) {
    let builder = try RepoBuilder()
    do {
        try builder.write("images/cover.png", bytes: Data(coverBytes))
        try builder.symlink("link.png", to: "images/cover.png")
        let vendor = builder.builder(forWorktree: builder.root.appendingPathComponent("vendor"))
        try builder.initRepository(in: "vendor")
        try vendor.write("lib.txt", "lib\n")
        try vendor.commit("Start the library")
        return (builder, try CommitHash(builder.commit("Add the cover")))
    } catch {
        try? builder.remove()
        throw error
    }
}

private struct CopyFolder {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("heres-copies-\(UUID().uuidString)", isDirectory: true)

    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false) }

    func file(_ name: String) -> URL { url.appendingPathComponent(name, isDirectory: false) }
    func names() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: url.path) }
    func remove() { try? FileManager.default.removeItem(at: url) }
}

private func siteRepo() throws -> (RepoBuilder, commit: CommitHash) {
    let builder = try RepoBuilder()
    do {
        try builder.write("index.html", "<link rel=\"stylesheet\" href=\"styles.css\">\n")
        try builder.write("docs/index.html", "<p>See styles.css</p>\n")
        try builder.write("styles.css", "body {}\n")
        try builder.symlink("link.html", to: "index.html")
        return (builder, try CommitHash(builder.commit("Add the site")))
    } catch {
        try? builder.remove()
        throw error
    }
}

private func fiftyLines(changing changed: Int?) -> String {
    (1...50).map { (line: Int) in line == changed ? "Line \(line), edited\n" : "Line \(line)\n" }.joined()
}

private func wholeFilePatch(changing changed: Int) -> String {
    (1...50).map { $0 == changed ? "-Line \($0)\n+Line \($0), edited\n" : " Line \($0)\n" }.joined()
}

private func hunkBodies(_ diff: String) -> [String] {
    diff.components(separatedBy: "\n@@ ").dropFirst().map { "@@ " + $0 }
}

private func lfsRepo() throws -> (RepoBuilder, marker: URL) {
    let builder = try RepoBuilder()
    let marker = builder.directory.appendingPathComponent("filter-ran")
    try builder.config("filter.lfs.clean", "touch '\(marker.path)' && tr a-z A-Z")
    try builder.config("filter.lfs.required", "true")
    try builder.write(".gitattributes", "*.bin filter=lfs\n")
    try builder.write("a.bin", "hello\n")
    try builder.write("b.bin", "world\n")
    try builder.commit("Add LFS files")
    try FileManager.default.removeItem(at: marker)
    return (builder, marker)
}

private func logHashes(_ log: String) -> [String] {
    let fields = log.split(separator: "\u{0}", omittingEmptySubsequences: false).dropLast()
    return stride(from: fields.startIndex, to: fields.endIndex, by: 7).map { String(fields[$0]) }
}

private func replyCommits(_ log: String) -> [String] {
    let fields = log.split(separator: "\u{0}", omittingEmptySubsequences: false).dropLast()
    return stride(from: fields.startIndex, to: fields.endIndex, by: 3).map { String(fields[$0]) }
}

private func logCoauthors(_ log: String) -> [String: String] {
    let fields = log.split(separator: "\u{0}", omittingEmptySubsequences: false).dropLast()
    return Dictionary(uniqueKeysWithValues: stride(from: fields.startIndex, to: fields.endIndex, by: 7).map { (String(fields[$0]), String(fields[$0 + 6])) })
}

private func worktreeRecords(_ worktrees: String) -> [[String]] {
    worktrees.components(separatedBy: "\u{0}\u{0}").dropLast().map { record in
        record.split(separator: "\u{0}").map { $0.hasPrefix("worktree ") ? "worktree " + canonicalFolder(String($0.dropFirst(9))) : String($0) }
    }
}

private func canonicalFolder(_ path: String) -> String {
    let url = URL(fileURLWithPath: path)
    return url.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(url.lastPathComponent).path
}

private func rawEntries(_ diffIndex: String) -> [String] {
    var fields = diffIndex.split(separator: "\u{0}").map(String.init)[...]
    var entries: [String] = []
    while let field = fields.popFirst() {
        guard field.hasPrefix(":"), let status = field.split(separator: " ").last else { continue }
        let count = status.hasPrefix("R") || status.hasPrefix("C") ? 2 : 1
        entries.append(([String(status)] + fields.prefix(count)).joined(separator: " "))
        fields = fields.dropFirst(count)
    }
    return entries
}

private struct FileState: Equatable {
    let bytes: Data, modified: Date?
}

private func snapshot(_ directory: URL) throws -> [String: Date?] {
    let items = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])?.compactMap { $0 as? URL } ?? []
    var dates: [String: Date?] = [:]
    for item in [directory] + items { dates[item.path] = try item.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
    return dates
}

private func keep(_ client: GitClient, _ builder: RepoBuilder) async throws -> KeptVersion? {
    try await client.recordVersion(VersionRequest(trigger: .settled, agent: nil, at: Date(timeIntervalSince1970: 1_700_000_000), temporaryFolder: builder.directory))
}

private func objectFiles(_ builder: RepoBuilder) throws -> Set<String> {
    Set(try FileManager.default.subpathsOfDirectory(atPath: builder.root.appendingPathComponent(".git/objects").path))
}

private func fileState(_ url: URL) throws -> FileState {
    FileState(bytes: try Data(contentsOf: url), modified: try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
}

private extension Array {
    func asyncMap<T>(_ transform: (Element) async throws -> T) async rethrows -> [T] {
        var results: [T] = []
        for element in self { results.append(try await transform(element)) }
        return results
    }
}

private func makeRunner(home: URL) throws -> GitRunner {
    let environment = ProcessInfo.processInfo.environment.merging(["HOME": home.path, "XDG_CONFIG_HOME": home.path]) { $1 }
    return GitRunner(git: try GitLocator.find(), environment: environment)
}

private func canonical(_ path: String) -> String {
    URL(fileURLWithPath: path).resolvingSymlinksInPath().path
}
