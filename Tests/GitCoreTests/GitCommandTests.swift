import Foundation
import Testing
import GitCore

private let global = [
    "--no-pager", "--literal-pathspecs", "-c", "core.quotepath=off", "-c", "color.ui=never", "-c", "log.showSignature=false",
    "-c", "i18n.logOutputEncoding=UTF-8", "-c", "diff.noprefix=false", "-c", "diff.mnemonicPrefix=false",
    "-c", "diff.suppressBlankEmpty=false", "-c", "diff.interHunkContext=0", "-c", "core.fsmonitor=false",
]
private let logFormat = [
    "log", "--topo-order", "--max-count=50001", "-z",
    "--format=%H%x00%P%x00%aN%x00%aE%x00%at%x00%s%x00%(trailers:key=Co-authored-by,valueonly,unfold,separator=%x1f)",
]
private let sha1EmptyTree = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"
private let commitA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
private let commitB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
private let commitC = "cccccccccccccccccccccccccccccccccccccccc"
private let fetchOptions = ["--prune", "--no-auto-maintenance", "--no-write-fetch-head", "--recurse-submodules=no", "--no-progress"]
private let lfsOff = ["-c", "filter.lfs.process=", "-c", "filter.lfs.clean=", "-c", "filter.lfs.required=false"]
private let hooksOff = ["-c", "core.hooksPath=/dev/null"]
private let heresIdentity = [
    "-c", "author.name=Heres", "-c", "author.email=versions@heres.invalid", "-c", "committer.name=Heres", "-c", "committer.email=versions@heres.invalid",
    "-c", "i18n.commitEncoding=UTF-8",
]

private func readCommands() throws -> [GitCommand] {
    let hash = try CommitHash(commitA), other = try CommitHash(commitB)
    return [
        .isBareRepository, .repoInfo, .anyCommit, .refs, .head, .resolveCommit(try Revision("HEAD")), .mergeBases(hash, other),
        .log(.all(heads: []), headResolves: true), .log(.all(heads: [other]), headResolves: true), .log(.range(base: hash, head: nil), headResolves: true),
        .commit(hash), .changes(hash, parent: .emptyTree, emptyTree: sha1EmptyTree), .changedPaths(base: hash, head: .emptyTree, emptyTree: sha1EmptyTree),
        .fileDiff(commit: hash, parent: .emptyTree, path: try RepoPath("a.txt"), oldPath: nil, emptyTree: sha1EmptyTree),
        .blobCheck([hash]), .blobContents([hash]), .upstreams, .remotes, .aheadBehind(try RefName("refs/remotes/origin/main")), .uncommittedStatus,
        .worktrees, .agentPatterns, .userEmail, .commitCounts(head: hash, base: other),
        .mergedCandidates(base: other, mergeBase: hash, paths: [try RepoPath("a.txt")]), .candidateDiffs([other], head: hash, paths: [try RepoPath("a.txt")]),
        .baseRefs, .branchDescriptions, .upstreamTracks([try RefName("refs/heads/a")]), .headTimes([hash]),
        .branchTips, .mergedBranches(into: hash), .unmergedCount(tip: hash, base: other),
        .tracks(nil), .tracks(try RefName("refs/heads/a")), .headBranch, .leftBehindCount, .stashEntries,
        .fileDiff(commit: hash, parent: .emptyTree, path: try RepoPath("a.txt"), oldPath: nil, context: .wholeFile, emptyTree: sha1EmptyTree),
        .treeEntry(hash, path: try RepoPath("a.txt")), .blob(other), .treeEntries(hash, paths: [try RepoPath("a.txt")]),
        .mentions(at: hash, root: nil, names: ["a.css"]), .mentions(at: nil, root: try RepoPath("docs"), names: ["a.css"]),
        .unignoredFiles([try RepoPath("a.txt")]), .ignoredPaths, .treePaths(hash), .treePaths(hash, path: try RepoPath("a.txt")),
        .treePaths(hash, paths: [try RepoPath("app"), try RepoPath("pages")]), .tree(of: hash),
        .statusSnapshot(path: nil), .statusSnapshot(path: try RepoPath("a.txt")), .newestVersion(of: RepoKey(root: "/work/a")), .versions,
        .defaultBranch, .workingBlobs([try RepoPath("a.txt")]), .uncommittedStatus(of: try RepoPath("a.txt")),
        .commitReplies(code: try ReviewCode("1f3a"), since: 0, headResolves: true),
    ] + (try uncommittedDiffCommands())
}

private func uncommittedDiffCommands() throws -> [GitCommand] {
    [
        .uncommittedChanges(base: .emptyTree, emptyTree: sha1EmptyTree),
        .uncommittedFileDiff(base: .emptyTree, path: try RepoPath("a.txt"), oldPath: nil, emptyTree: sha1EmptyTree),
        .uncommittedFileDiff(base: .emptyTree, path: try RepoPath("a.txt"), oldPath: nil, context: .wholeFile, emptyTree: sha1EmptyTree),
        .untrackedFileDiff(path: try RepoPath("a.txt")), .untrackedFileDiff(path: try RepoPath("a.txt"), from: "/tmp/base", context: .hunks),
    ]
}

private func actionCommands() throws -> [GitCommand] {
    [
        .fetchAll, .fetchBranchRemote, .fastForward, .downloadContents(try CommitHash(commitA), parent: .emptyTree, emptyTree: sha1EmptyTree),
        .removeWorktree("/work/a"), .deleteBranch(try RefName("refs/heads/a")), .switchTo(try RefName("refs/heads/a")),
        .createTracking(local: try RefName("refs/heads/a"), remote: try RefName("refs/remotes/origin/a")),
        .createAndSwitch(try RefName("refs/heads/a"), start: try CommitHash(commitA)),
        .createBranch(try RefName("refs/heads/a"), start: try CommitHash(commitA)),
        .stashPush(message: "m"), .stashApply(try CommitHash(commitA)), .stashDrop(entry: try stashEntry()),
        .restore(from: try CommitHash(commitA), path: nil), .restore(from: try CommitHash(commitA), path: try RepoPath("a.txt")),
        .stashPush(message: "m", path: try RepoPath("a.txt")), .archive(try CommitHash(commitA), prefix: "a", to: "/out/a.zip"),
        .filteredBlob(try CommitHash(commitA), path: try RepoPath("a.txt")),
    ] + (try recordingCommands()) + (try historyCommands()) + (try keptGetBackCommands())
}

private func keptGetBackCommands() throws -> [GitCommand] {
    [.readTree(try CommitHash(commitA), index: "/tmp/index"), .restore(from: try CommitHash(commitA), path: nil, index: "/tmp/index")]
}

private func historyCommands() throws -> [GitCommand] {
    [
        .initHistory(folder: URL(fileURLWithPath: "/work/a")), .initRepository(branch: "main"),
        .fetchVersions(from: URL(fileURLWithPath: "/versions/a.git")), .moveHead(to: try CommitHash(commitA)), .collectGarbage,
    ]
}

private func recordingCommands() throws -> [GitCommand] {
    [
        .untrackedStatus(index: "/tmp/index"), .addAll(index: "/tmp/index", leavingOut: []), .writeTree(index: "/tmp/index"),
        .treeChanges(from: .emptyTree, to: try CommitHash(commitB), emptyTree: sha1EmptyTree),
        .commitTree(try CommitHash(commitB), parent: nil, message: "m", at: Date(timeIntervalSince1970: 0)),
        .createRef(KeptVersions.ref(of: RepoKey(root: "/work/a"), try CommitHash(commitA)), at: try CommitHash(commitA)),
        .versionTimes, .deleteRefs([(KeptVersions.ref(of: RepoKey(root: "/work/a"), try CommitHash(commitA)), try CommitHash(commitA))]),
    ]
}

private func stashEntry() throws -> StashEntry {
    try #require(try StashEntry.list(parsing: "stash@{3}\u{0}\(commitA)\u{0}On main: m\n").first)
}

@Suite struct GitCommandTests {
    @Test func openingChecksForABareRepository() {
        #expect(GitCommand.isBareRepository.arguments == global + ["rev-parse", "--is-bare-repository"])
    }

    @Test func openingReadsTheRepoLayout() {
        #expect(GitCommand.repoInfo.arguments == global + [
            "rev-parse", "--path-format=absolute", "--show-toplevel", "--git-dir", "--git-common-dir",
            "--is-shallow-repository", "--show-object-format",
        ])
    }

    @Test func openingLooksForAnyCommitLeavingOutHeresVersions() {
        #expect(GitCommand.anyCommit.arguments == global + ["rev-list", "-n", "1", "--exclude=refs/heres/*", "--all"])
    }

    @Test func refsListBranchesRemotesAndTags() {
        #expect(GitCommand.refs.arguments == global + [
            "for-each-ref", "--format=%(objectname)%00%(*objectname)%00%(refname)%00%(symref)%00%(HEAD)",
            "refs/heads", "refs/remotes", "refs/tags",
        ])
    }

    @Test func headVerifiesHEADAndAllowsExitOneForAnUnbornHEAD() {
        #expect(GitCommand.head.arguments == global + ["rev-parse", "-q", "--verify", "HEAD"])
        #expect(GitCommand.head.allowedExitCodes == [0, 1])
    }

    @Test func resolveCommitVerifiesTheRevisionPeeledToACommitAfterEndOfOptions() throws {
        let command = GitCommand.resolveCommit(try Revision("v1.0"))
        #expect(command.arguments == global + ["rev-parse", "-q", "--verify", "--end-of-options", "v1.0^{commit}"])
        #expect(command.allowedExitCodes == [0, 1])
    }

    @Test func mergeBasesListEveryMergeBaseAfterEndOfOptionsAndAllowExitOneForNone() throws {
        let command = GitCommand.mergeBases(try CommitHash(commitA), try CommitHash(commitB))
        #expect(command.arguments == global + ["merge-base", "--all", "--end-of-options", commitA, commitB])
        #expect(command.allowedExitCodes == [0, 1])
    }

    @Test func otherCommandsAllowOnlyExitZero() throws {
        let hash = try CommitHash(commitA)
        let commands: [GitCommand] = [
            .isBareRepository, .repoInfo, .anyCommit, .refs, .log(.all(heads: []), headResolves: true),
            .log(.range(base: hash, head: nil), headResolves: true), .commit(hash), .changes(hash, parent: .emptyTree, emptyTree: sha1EmptyTree),
            .changedPaths(base: hash, head: .emptyTree, emptyTree: sha1EmptyTree), .blobCheck([hash]), .blobContents([hash]), .upstreams, .remotes, .aheadBehind(try RefName("refs/remotes/origin/main")), .uncommittedStatus,
            .worktrees, .uncommittedChanges(base: .emptyTree, emptyTree: sha1EmptyTree),
            .uncommittedFileDiff(base: .emptyTree, path: try RepoPath("a.txt"), oldPath: nil, emptyTree: sha1EmptyTree),
            .commitCounts(head: hash, base: hash), .mergedCandidates(base: hash, mergeBase: hash, paths: [try RepoPath("a.txt")]),
            .candidateDiffs([hash], head: hash, paths: [try RepoPath("a.txt")]), .baseRefs, .upstreamTracks([try RefName("refs/heads/a")]), .headTimes([hash]),
            .branchTips, .mergedBranches(into: hash), .unmergedCount(tip: hash, base: hash),
            .tracks(nil), .headBranch, .leftBehindCount, .stashEntries, .workingBlobs([try RepoPath("a.txt")]),
            .commitReplies(code: try ReviewCode("1f3a"), since: 0, headResolves: true),
        ] + (try actionCommands())
        #expect(commands.allSatisfy { $0.allowedExitCodes == [0] })
    }

    @Test func worktreesListEveryWorktreeAsNULTerminatedLines() {
        #expect(GitCommand.worktrees.arguments == global + ["worktree", "list", "--porcelain", "-z"])
    }

    @Test func agentPatternsGetEveryHeresAgentValueAndAllowExitOneForAnUnsetKey() {
        #expect(GitCommand.agentPatterns.arguments == global + ["config", "-z", "--get-all", "heres.agent"])
        #expect(GitCommand.agentPatterns.allowedExitCodes == [0, 1])
    }

    @Test func userEmailGetsTheUserEmailAndAllowsExitOneForAnUnsetKey() {
        #expect(GitCommand.userEmail.arguments == global + ["config", "-z", "--get", "user.email"])
        #expect(GitCommand.userEmail.allowedExitCodes == [0, 1])
    }

    @Test func untrackedFileDiffAllowsExitOneForTheDifference() throws {
        #expect(GitCommand.untrackedFileDiff(path: try RepoPath("a.txt")).allowedExitCodes == [0, 1])
        #expect(GitCommand.untrackedFileDiff(path: try RepoPath("a.txt"), from: "/tmp/base", context: .hunks).allowedExitCodes == [0, 1])
    }

    @Test func upstreamsListEachLocalBranchWithItsUpstream() {
        #expect(GitCommand.upstreams.arguments == global + ["for-each-ref", "--format=%(refname)%00%(upstream)", "refs/heads"])
    }

    @Test func remotesListTheRemoteNames() {
        #expect(GitCommand.remotes.arguments == global + ["remote"])
    }

    @Test func aheadBehindCountsBothSidesOfHEADAndTheUpstreamAfterEndOfOptions() throws {
        let command = GitCommand.aheadBehind(try RefName("refs/remotes/origin/main"))
        #expect(command.arguments == global + ["rev-list", "--left-right", "--count", "--end-of-options", "HEAD...refs/remotes/origin/main", "--"])
    }

    @Test func commitCountsCountBothSidesOfTheHeadAndTheBaseAfterEndOfOptions() throws {
        let command = GitCommand.commitCounts(head: try CommitHash(commitA), base: try CommitHash(commitB))
        #expect(command.arguments == global + ["rev-list", "--left-right", "--count", "--end-of-options", "\(commitA)...\(commitB)", "--"])
    }

    @Test func mergedCandidatesListUpToSixtyFirstParentBaseCommitsSinceTheMergeBaseThatTouchThePaths() throws {
        let command = GitCommand.mergedCandidates(
            base: try CommitHash(commitB), mergeBase: try CommitHash(commitA), paths: [try RepoPath("src/a.txt"), try RepoPath("-p")]
        )
        #expect(command.arguments == global + [
            "rev-list", "--first-parent", "--max-count=60", "--end-of-options", commitB, "^" + commitA, "--", "src/a.txt", "-p",
        ])
    }

    @Test func candidateDiffsCompareEachCandidateWithTheHeadOverThePathsWithoutRenames() throws {
        let command = GitCommand.candidateDiffs(
            [try CommitHash(commitA), try CommitHash(commitB)], head: try CommitHash(commitC), paths: [try RepoPath("src/a.txt"), try RepoPath("-p")]
        )
        #expect(command.arguments == global + [
            "diff-tree", "--stdin", "-r", "-z", "--raw", "--no-renames", "--no-ext-diff", "--", "src/a.txt", "-p",
        ])
        #expect(command.input == "\(commitA) \(commitC)\n\(commitB) \(commitC)\n")
    }

    @Test func sixtyCandidatePairsOfSHA256HashesFitInGitsInput() throws {
        let hash = try CommitHash(String(repeating: "a", count: 64))
        let command = GitCommand.candidateDiffs(Array(repeating: hash, count: 60), head: hash, paths: [try RepoPath("a.txt")])
        #expect((command.input?.utf8.count ?? .max) <= GitRunner.inputLimit)
    }

    @Test func baseRefsListOriginsHEADMainAndMasterWithTheirSymrefsAndCommits() {
        #expect(GitCommand.baseRefs.arguments == global + [
            "for-each-ref", "--format=%(refname)%00%(symref)%00%(objectname)", "refs/remotes/origin/HEAD", "refs/heads/main", "refs/heads/master",
        ])
    }

    @Test func branchDescriptionsGetEveryDescriptionKeyAndAllowExitOneForNone() {
        #expect(GitCommand.branchDescriptions.arguments == global + ["config", "-z", "--get-regexp", "^branch\\..*\\.description$"])
        #expect(GitCommand.branchDescriptions.allowedExitCodes == [0, 1])
    }

    @Test func upstreamTracksListEachBranchWithItsUpstreamAndTrack() throws {
        let command = GitCommand.upstreamTracks([try RefName("refs/heads/a"), try RefName("refs/heads/b.c")])
        #expect(command.arguments == global + [
            "for-each-ref", "--format=%(refname)%00%(upstream)%00%(upstream:track,nobracket)", "refs/heads/a", "refs/heads/b.c",
        ])
    }

    @Test func headTimesLogEachHeadsCommitTimeWithoutWalkingAfterEndOfOptions() throws {
        let command = GitCommand.headTimes([try CommitHash(commitA), try CommitHash(commitB)])
        #expect(command.arguments == global + ["log", "--no-walk=unsorted", "--format=%H%x00%ct", "--end-of-options", commitA, commitB, "--"])
    }

    @Test func branchTipsListEachLocalBranchWithItsTipUpstreamTrackAndCommitterTime() {
        #expect(GitCommand.branchTips.arguments == global + [
            "for-each-ref", "--format=%(refname)%00%(objectname)%00%(upstream)%00%(upstream:track,nobracket)%00%(committerdate:unix)", "refs/heads",
        ])
    }

    @Test func mergedBranchesListTheLocalBranchesTheBaseReaches() throws {
        #expect(GitCommand.mergedBranches(into: try CommitHash(commitA)).arguments == global + [
            "for-each-ref", "--merged=\(commitA)", "--format=%(refname)", "refs/heads",
        ])
    }

    @Test func unmergedCountCountsTheTipsCommitsTheBaseLacksAfterEndOfOptions() throws {
        let command = GitCommand.unmergedCount(tip: try CommitHash(commitA), base: try CommitHash(commitB))
        #expect(command.arguments == global + ["rev-list", "--count", "--end-of-options", commitA, "^" + commitB, "--"])
    }

    @Test func fetchAllFetchesEveryRemoteWithPruningAndWithoutSideEffects() {
        #expect(GitCommand.fetchAll.arguments == global + ["fetch", "--all"] + fetchOptions)
    }

    @Test func fetchBranchRemoteFetchesWithoutNamingARemote() {
        #expect(GitCommand.fetchBranchRemote.arguments == global + ["fetch"] + fetchOptions)
    }

    @Test func fastForwardMergesOnlyTheUpstreamWithoutAutostashOrSubmodules() {
        #expect(GitCommand.fastForward.arguments == global + [
            "-c", "submodule.recurse=false", "merge", "--ff-only", "--no-autostash", "--no-stat", "--end-of-options", "@{upstream}",
        ])
    }

    @Test func downloadContentsRunsTheChangesDiffWithoutAutomaticMaintenance() throws {
        let command = GitCommand.downloadContents(try CommitHash(commitB), parent: .commit(try CommitHash(commitA)), emptyTree: sha1EmptyTree)
        #expect(command.arguments == global + [
            "-c", "maintenance.auto=false",
            "diff-tree", "-r", "-z", "-M", "-C", "--raw", "--numstat", "--no-ext-diff", "--no-textconv", "--end-of-options", commitA, commitB,
        ])
    }

    @Test func removeWorktreeRemovesTheFolderAfterEndOfOptionsWithoutForce() {
        #expect(GitCommand.removeWorktree("/work/-a").arguments == global + ["worktree", "remove", "--end-of-options", "/work/-a"])
    }

    @Test func deleteBranchDeletesTheShortNameAfterEndOfOptions() throws {
        #expect(GitCommand.deleteBranch(try RefName("refs/heads/feature/x")).arguments == global + ["branch", "-D", "--end-of-options", "feature/x"])
    }

    @Test func tracksListEachLocalBranchWithItsTrack() {
        #expect(GitCommand.tracks(nil).arguments == global + ["for-each-ref", "--format=%(refname)%00%(upstream:track,nobracket)", "refs/heads"])
    }

    @Test func tracksOfOneBranchListOnlyThatBranch() throws {
        #expect(GitCommand.tracks(try RefName("refs/heads/feature/x")).arguments == global + [
            "for-each-ref", "--format=%(refname)%00%(upstream:track,nobracket)", "refs/heads/feature/x",
        ])
    }

    @Test func headBranchPrintsHEADsSymbolicFullName() {
        #expect(GitCommand.headBranch.arguments == global + ["rev-parse", "--symbolic-full-name", "HEAD"])
    }

    @Test func leftBehindCountCountsHEADsCommitsThatNoBranchTagOrRemoteBranchHas() {
        #expect(GitCommand.leftBehindCount.arguments == global + ["rev-list", "--count", "HEAD", "--not", "--branches", "--tags", "--remotes", "--"])
    }

    @Test func stashEntriesListTheStashsReflogAndIgnoreAMissingStash() {
        #expect(GitCommand.stashEntries.arguments == global + ["log", "-g", "--ignore-missing", "--format=%gd%x00%H%x00%gs", "refs/stash", "--"])
    }

    @Test func switchToSwitchesToTheShortNameAfterEndOfOptionsWithoutGuessingProgressOrSubmodules() throws {
        #expect(GitCommand.switchTo(try RefName("refs/heads/-x")).arguments == global + [
            "switch", "--no-guess", "--quiet", "--no-progress", "--no-recurse-submodules", "--end-of-options", "-x",
        ])
    }

    @Test func createTrackingCreatesTheLocalNameAsAnOptionValueTrackingTheFullRemoteRefAfterEndOfOptions() throws {
        let command = GitCommand.createTracking(local: try RefName("refs/heads/-x"), remote: try RefName("refs/remotes/origin/-x"))
        #expect(command.arguments == global + [
            "switch", "--no-guess", "--quiet", "--no-progress", "--no-recurse-submodules", "--create=-x", "--track", "--end-of-options",
            "refs/remotes/origin/-x",
        ])
    }

    @Test func createAndSwitchCreatesTheNameAsAnOptionValueWithoutTrackingAtTheStartAfterEndOfOptions() throws {
        let command = GitCommand.createAndSwitch(try RefName("refs/heads/-x"), start: try CommitHash(commitA))
        #expect(command.arguments == global + [
            "switch", "--no-guess", "--quiet", "--no-progress", "--no-recurse-submodules", "--create=-x", "--no-track", "--end-of-options", commitA,
        ])
    }

    @Test func createBranchCreatesTheShortNameAtTheStartAfterEndOfOptionsWithoutTracking() throws {
        let command = GitCommand.createBranch(try RefName("refs/heads/-x"), start: try CommitHash(commitA))
        #expect(command.arguments == global + ["branch", "--no-track", "--end-of-options", "-x", commitA])
    }

    @Test func stashPushStashesUntrackedFilesWithTheMessageAsAnOptionValueWithoutLiteralPathspecs() {
        #expect(GitCommand.stashPush(message: "-q main → b").arguments == global.filter { $0 != "--literal-pathspecs" } + [
            "stash", "push", "--include-untracked", "--quiet", "--message=-q main → b",
        ])
    }

    @Test func stashPushOfAPathKeepsLiteralPathspecsAndPutsThePathAfterDoubleDash() throws {
        #expect(GitCommand.stashPush(message: "-q m", path: try RepoPath("-a.txt")).arguments == global + [
            "stash", "push", "--include-untracked", "--quiet", "--message=-q m", "--", "-a.txt",
        ])
    }

    @Test func restoreMakesTheIndexAndWorkingFilesOfAPathMatchTheCommitWithoutSubmodules() throws {
        #expect(GitCommand.restore(from: try CommitHash(commitA), path: try RepoPath("-a.txt")).arguments == global + [
            "restore", "--source=\(commitA)", "--staged", "--worktree", "--no-recurse-submodules", "--", "-a.txt",
        ])
    }

    @Test func restoreOfTheWholeTreeNamesTheTopLevelAsDot() throws {
        #expect(GitCommand.restore(from: try CommitHash(commitA), path: nil).arguments == global + [
            "restore", "--source=\(commitA)", "--staged", "--worktree", "--no-recurse-submodules", "--", ".",
        ])
    }

    @Test func restoreThroughATemporaryIndexRestoresAsWithTheIndexWithoutHooksOrASplitIndex() throws {
        let command = GitCommand.restore(from: try CommitHash(commitA), path: try RepoPath("-a.txt"), index: "/tmp/index")
        let restore: [String] = ["restore", "--source=\(commitA)", "--staged", "--worktree", "--no-recurse-submodules", "--", "-a.txt"]
        #expect(command.arguments == global + hooksOff + ["-c", "core.splitIndex=false"] + restore)
        #expect(command.environment == ["GIT_INDEX_FILE": "/tmp/index"])
    }

    @Test func readTreeFillsTheTemporaryIndexWithTheCommitsTreeAfterEndOfOptionsWithoutHooksOrASplitIndex() throws {
        let command = GitCommand.readTree(try CommitHash(commitA), index: "/tmp/index")
        #expect(command.arguments == global + hooksOff + ["-c", "core.splitIndex=false"] + ["read-tree", "--end-of-options", commitA])
        #expect(command.environment == ["GIT_INDEX_FILE": "/tmp/index"])
    }

    @Test func archiveWritesAZipUnderTheFolderToTheFileWithTheCommitAfterEndOfOptions() throws {
        #expect(GitCommand.archive(try CommitHash(commitA), prefix: "-site", to: "/out/-site.zip").arguments == global + [
            "archive", "--format=zip", "--prefix=-site/", "--output=/out/-site.zip", "--end-of-options", commitA,
        ])
    }

    @Test func filteredBlobPrintsThePathAtTheCommitThroughItsFiltersAfterEndOfOptions() throws {
        #expect(GitCommand.filteredBlob(try CommitHash(commitA), path: try RepoPath("-a.txt")).arguments == global + [
            "cat-file", "--filters", "--end-of-options", "\(commitA):-a.txt",
        ])
    }

    @Test func untrackedStatusListsEachUntrackedFileOnTheTemporaryIndexWithoutSubmodulesOrRenames() {
        let command = GitCommand.untrackedStatus(index: "/tmp/index")
        #expect(command.arguments == global + hooksOff + [
            "status", "--porcelain=v2", "-z", "--untracked-files=all", "--ignore-submodules=all", "--no-renames",
        ])
        #expect(command.environment == ["GIT_INDEX_FILE": "/tmp/index"])
    }

    @Test func addAllStagesTheWholeTreeIntoTheTemporaryIndexWithoutLiteralPathspecsLeavingOutEachPathLiterally() throws {
        let command = GitCommand.addAll(index: "/tmp/index", leavingOut: [try RepoPath("-big.bin"), try RepoPath("media/*.mov")])
        #expect(command.arguments == global.filter { $0 != "--literal-pathspecs" } + hooksOff + [
            "-c", "core.splitIndex=false", "-c", "advice.addEmbeddedRepo=false",
            "add", "--all", "--", ".", ":(exclude,literal)-big.bin", ":(exclude,literal)media/*.mov",
        ])
        #expect(command.environment == ["GIT_INDEX_FILE": "/tmp/index"])
    }

    @Test func writeTreeWritesTheTemporaryIndexAsATree() {
        let command = GitCommand.writeTree(index: "/tmp/index")
        #expect(command.arguments == global + hooksOff + ["write-tree"])
        #expect(command.environment == ["GIT_INDEX_FILE": "/tmp/index"])
    }

    @Test func treeChangesListEachPathsStatusBetweenTheBaseAndTheTreeWithoutRenamesAfterEndOfOptions() throws {
        let fromCommit = GitCommand.treeChanges(from: .commit(try CommitHash(commitA)), to: try CommitHash(commitB), emptyTree: sha1EmptyTree)
        let fromNothing = GitCommand.treeChanges(from: .emptyTree, to: try CommitHash(commitB), emptyTree: sha1EmptyTree)
        #expect(fromCommit.arguments == global + hooksOff + ["diff-tree", "-r", "-z", "--name-status", "--no-renames", "--end-of-options", commitA, commitB])
        #expect(fromNothing.arguments == global + hooksOff + [
            "diff-tree", "-r", "-z", "--name-status", "--no-renames", "--end-of-options", sha1EmptyTree, commitB,
        ])
    }

    @Test func commitTreeCommitsTheTreeOnTheParentAsHeresAtTheTimeWithTheMessageOnStdinUnsigned() throws {
        let time = Date(timeIntervalSince1970: 1_700_000_000.9)
        let command = GitCommand.commitTree(try CommitHash(commitB), parent: try CommitHash(commitA), message: "-m\n", at: time)
        #expect(command.arguments == global + hooksOff + heresIdentity + ["commit-tree", "--no-gpg-sign", commitB, "-p", commitA, "-F", "-"])
        #expect(command.input == "-m\n")
        #expect(command.environment == ["GIT_AUTHOR_DATE": "@1700000000 +0000", "GIT_COMMITTER_DATE": "@1700000000 +0000"])
    }

    @Test func commitTreeWithoutAParentCommitsARootCommit() throws {
        let command = GitCommand.commitTree(try CommitHash(commitB), parent: nil, message: "m", at: Date(timeIntervalSince1970: 0))
        #expect(command.arguments == global + hooksOff + heresIdentity + ["commit-tree", "--no-gpg-sign", commitB, "-F", "-"])
    }

    @Test func createRefCreatesTheVersionsRefOnlyWhenItDoesNotExistAfterEndOfOptions() throws {
        let ref = KeptVersions.ref(of: RepoKey(root: "/Users/me/Website"), try CommitHash(commitA))
        #expect(GitCommand.createRef(ref, at: try CommitHash(commitA)).arguments == global + hooksOff + [
            "update-ref", "--end-of-options", "refs/heres/versions/7e3872bc71392013/\(commitA)", commitA, "",
        ])
    }

    @Test func newestVersionListsTheFoldersVersionWithTheLatestCommitterDateWithItsParent() {
        #expect(GitCommand.newestVersion(of: RepoKey(root: "/Users/me/Website")).arguments == global + [
            "for-each-ref", "--count=1", "--sort=-committerdate", "--format=%(objectname)%00%(parent)", "refs/heres/versions/7e3872bc71392013/",
        ])
    }

    @Test func versionsListEveryHeresVersionNewestFirstWithItsParentTimeAndMessageEachEndingInNULAndANewline() {
        #expect(GitCommand.versions.arguments == global + [
            "for-each-ref", "--sort=-committerdate",
            "--format=%(refname)%00%(objectname)%00%(parent)%00%(committerdate:unix)%00%(contents)%00", "refs/heres/versions/",
        ])
    }

    @Test func versionTimesListEveryHeresVersionsRefCommitAndTime() {
        #expect(GitCommand.versionTimes.arguments == global + hooksOff + [
            "for-each-ref", "--format=%(refname)%00%(objectname)%00%(committerdate:unix)", "refs/heres/versions/",
        ])
    }

    @Test func deleteRefsDeletesEachRefOnStdinOnlyAtTheCommitItNames() throws {
        let first = KeptVersions.ref(of: RepoKey(root: "/Users/me/Website"), try CommitHash(commitA))
        let second = KeptVersions.ref(of: RepoKey(root: "/Users/me/Website"), try CommitHash(commitB))
        let command = GitCommand.deleteRefs([(first, try CommitHash(commitA)), (second, try CommitHash(commitC))])
        #expect(command.arguments == global + hooksOff + ["update-ref", "--stdin"])
        #expect(command.input == "delete \(first.value) \(commitA)\ndelete \(second.value) \(commitC)\n")
    }

    @Test func onlyTheRecordingCommandsTheHistorysInitAndFetchAndTheTemporaryIndexRestoreCarryTheirOwnEnvironment() throws {
        #expect(try readCommands().allSatisfy { $0.environment.isEmpty })
        #expect(try actionCommands().filter { !$0.environment.isEmpty }.map(\.subcommand) == [
            .status, .add, .writeTree, .commitTree, .`init`, .fetch, .readTree, .restore,
        ])
    }

    @Test func defaultBranchGetsTheUsersInitDefaultBranchAndAllowsExitOneForAnUnsetKey() {
        #expect(GitCommand.defaultBranch.arguments == global + ["config", "--get", "init.defaultBranch"])
        #expect(GitCommand.defaultBranch.allowedExitCodes == [0, 1])
    }

    @Test func initHistoryInitsTheRunnersGitDirWithTheFolderAsItsWorkTree() {
        let command = GitCommand.initHistory(folder: URL(fileURLWithPath: "/Users/me/Book"))
        #expect(command.arguments == global + ["init", "--quiet"])
        #expect(command.environment == ["GIT_WORK_TREE": "/Users/me/Book"])
    }

    @Test func initRepositoryInitsOnTheBranchAsAnOptionValue() {
        #expect(GitCommand.initRepository(branch: "-trunk").arguments == global + ["init", "--quiet", "--initial-branch=-trunk"])
    }

    @Test func fetchVersionsFetchesEveryHeresRefFromTheHistoryOverLocalTransportOnlyAfterEndOfOptions() {
        let command = GitCommand.fetchVersions(from: URL(fileURLWithPath: "/versions/a.git"))
        #expect(command.arguments == global + hooksOff + [
            "fetch", "--quiet", "--no-tags", "--no-write-fetch-head", "--no-auto-maintenance", "--end-of-options", "/versions/a.git",
            "refs/heres/*:refs/heres/*",
        ])
        #expect(command.environment == ["GIT_ALLOW_PROTOCOL": "file"])
    }

    @Test func moveHeadDetachesHEADAtTheCommitWithoutAReflogAfterEndOfOptions() throws {
        #expect(GitCommand.moveHead(to: try CommitHash(commitA)).arguments == global + hooksOff + [
            "-c", "core.logAllRefUpdates=false", "update-ref", "--no-deref", "--end-of-options", "HEAD", commitA,
        ])
    }

    @Test func collectGarbageRunsAutomaticGCInTheForegroundPruningAtOnce() {
        #expect(GitCommand.collectGarbage.arguments == global + hooksOff + [
            "-c", "gc.pruneExpire=now", "-c", "gc.autoDetach=false", "gc", "--auto", "--quiet",
        ])
    }

    @Test func theHistorysRefAndObjectCommandsRunWithoutHooks() throws {
        #expect(try historyCommands().filter { $0.subcommand != .`init` }.allSatisfy { $0.arguments.contains("core.hooksPath=/dev/null") })
    }

    @Test func everyRecordingCommandRunsWithoutHooks() throws {
        #expect(try recordingCommands().allSatisfy { $0.arguments.contains("core.hooksPath=/dev/null") })
    }

    @Test func ignoredPathsListIgnoredFoldersAsOneEntry() {
        #expect(GitCommand.ignoredPaths.arguments == global + ["ls-files", "-z", "--others", "--ignored", "--exclude-standard", "--directory"])
    }

    @Test func treePathsListTheCommitsFilesOrOnePathsAfterDoubleDash() throws {
        #expect(GitCommand.treePaths(try CommitHash(commitA)).arguments == global + ["ls-tree", "-r", "-z", "--name-only", "--end-of-options", commitA])
        #expect(GitCommand.treePaths(try CommitHash(commitA), path: try RepoPath("-a.txt")).arguments == global + [
            "ls-tree", "-r", "-z", "--name-only", "--end-of-options", commitA, "--", "-a.txt",
        ])
    }

    @Test func treePathsListTheFilesAtOrUnderSeveralPathsAfterDoubleDash() throws {
        let command = GitCommand.treePaths(try CommitHash(commitA), paths: [try RepoPath("app"), try RepoPath("-p")])
        #expect(command.arguments == global + ["ls-tree", "-r", "-z", "--name-only", "--end-of-options", commitA, "--", "app", "-p"])
    }

    @Test func treeVerifiesTheCommitPeeledToItsTreeAfterEndOfOptions() throws {
        let command = GitCommand.tree(of: try CommitHash(commitA))
        #expect(command.arguments == global + ["rev-parse", "--verify", "--end-of-options", "\(commitA)^{tree}"])
        #expect(command.allowedExitCodes == [0])
    }

    @Test func statusSnapshotListsTheWholeTreeOrOnePathWithUntrackedFilesAndWithoutSubmodules() throws {
        let options = ["status", "--porcelain=v2", "-z", "--untracked-files=all", "--ignore-submodules=all"]
        #expect(GitCommand.statusSnapshot(path: nil).arguments == global + options)
        #expect(GitCommand.statusSnapshot(path: try RepoPath("-a.txt")).arguments == global + options + ["--", "-a.txt"])
    }

    @Test func stashApplyAppliesTheHashWithItsIndexAfterEndOfOptions() throws {
        #expect(GitCommand.stashApply(try CommitHash(commitA)).arguments == global + ["stash", "apply", "--index", "--quiet", "--end-of-options", commitA])
    }

    @Test func stashDropDropsTheEntrysSelectorAfterEndOfOptions() throws {
        #expect(GitCommand.stashDrop(entry: try stashEntry()).arguments == global + ["stash", "drop", "--quiet", "--end-of-options", "stash@{3}"])
    }

    @Test func stashEntriesAreReadNewestFirst() throws {
        let entries = try StashEntry.list(
            parsing: "stash@{0}\u{0}\(commitB)\u{0}On main: Heres: main → b\nstash@{1}\u{0}\(commitA)\u{0}WIP on b: 1234567 x\n"
        )

        #expect(entries.map(\.name) == ["stash@{0}", "stash@{1}"])
        #expect(entries.map(\.hash.value) == [commitB, commitA])
        #expect(entries.map(\.subject) == ["On main: Heres: main → b", "WIP on b: 1234567 x"])
    }

    @Test(arguments: ["stash@{0}\u{0}\(commitA)\n", "stash@{x}\u{0}\(commitA)\u{0}m\n", "stash@{0}\u{0}aaaa\u{0}m\n", "stash@{0}\u{0}\(commitA)\u{0}m"])
    func malformedStashEntriesNameWhatWasExpected(output: String) {
        #expect { try StashEntry.list(parsing: output) } throws: { error in
            guard case GitError.failed(_, let stderr) = error else { return false }
            return stderr.hasPrefix("Unexpected output from git log -g: expected ")
        }
    }

    @Test func onlyTheActionCommandsWrite() throws {
        #expect(try actionCommands().allSatisfy { $0.writes })
        #expect(try readCommands().allSatisfy { !$0.writes })
    }

    @Test func onlyTheActionCommandsCarryTheActionTimeout() throws {
        #expect(GitCommand.actionTimeout == .seconds(300))
        #expect(try actionCommands().allSatisfy { $0.timeout == GitCommand.actionTimeout })
        #expect(try readCommands().allSatisfy { $0.timeout == nil })
    }

    @Test func logOfAllListsBranchesRemotesTagsAndAResolvingHEAD() {
        let command = GitCommand.log(.all(heads: []), headResolves: true)
        #expect(command.arguments == global + logFormat + ["--branches", "--remotes", "--tags", "HEAD", "--"])
    }

    @Test func logOfAllLeavesOutAnUnbornHEAD() {
        #expect(GitCommand.log(.all(heads: []), headResolves: false).arguments == global + logFormat + ["--branches", "--remotes", "--tags", "--"])
    }

    @Test func logOfAllPutsTheHeadsAfterHEADAndEndOfOptions() throws {
        let command = GitCommand.log(.all(heads: [try CommitHash(commitA), try CommitHash(commitB)]), headResolves: true)
        #expect(command.arguments == global + logFormat + ["--branches", "--remotes", "--tags", "HEAD", "--end-of-options", commitA, commitB, "--"])
    }

    @Test func logOfAllPutsTheHeadsAfterEndOfOptionsWithoutAnUnbornHEAD() throws {
        let command = GitCommand.log(.all(heads: [try CommitHash(commitA)]), headResolves: false)
        #expect(command.arguments == global + logFormat + ["--branches", "--remotes", "--tags", "--end-of-options", commitA, "--"])
    }

    @Test func logOfHeadListsHEAD() {
        #expect(GitCommand.log(.head, headResolves: true).arguments == global + logFormat + ["HEAD", "--"])
    }

    @Test func logOfARefPutsTheRefAfterEndOfOptions() throws {
        let ref = try RefName("refs/remotes/origin/main")
        let command = GitCommand.log(.ref(ref), headResolves: true)
        #expect(command.arguments == global + logFormat + ["--end-of-options", "refs/remotes/origin/main", "--"])
    }

    @Test func logOfARangeListsTheHeadWithoutTheBaseAfterEndOfOptions() throws {
        let command = GitCommand.log(.range(base: try CommitHash(commitA), head: try CommitHash(commitB)), headResolves: true)
        #expect(command.arguments == global + logFormat + ["--end-of-options", commitB, "^" + commitA, "--"])
    }

    @Test func logOfARangeWithoutAHeadListsHEADWithoutTheBase() throws {
        let command = GitCommand.log(.range(base: try CommitHash(commitA), head: nil), headResolves: true)
        #expect(command.arguments == global + logFormat + ["--end-of-options", "HEAD", "^" + commitA, "--"])
    }

    @Test func commitLogsOnlyThatCommitsHeaderAndFullMessage() throws {
        #expect(GitCommand.commit(try CommitHash(commitA)).arguments == global + [
            "log", "--no-walk", "--format=%H%x00%P%x00%aN%x00%aE%x00%at%x00%cN%x00%cE%x00%ct%x00%B", "--end-of-options", commitA, "--",
        ])
    }

    @Test(arguments: [(true, ["HEAD"]), (false, [])])
    func commitRepliesSearchTheMessagesOfTheBranchesAndAResolvingHEADSinceTheTimeForTheReviewsLines(headResolves: Bool, head: [String]) throws {
        let command = GitCommand.commitReplies(code: try ReviewCode("1f3a"), since: 1_700_000_000, headResolves: headResolves)
        #expect(command.arguments == global + [
            "log", "-z", "-E", "-i", "--since=@1700000000 +0000", "--grep=^heres-reply:[[:space:]]*1f3a-", "--format=%H%x00%ct%x00%B",
            "--branches", "--remotes",
        ] + head + ["--"])
    }

    @Test func changesCompareTheParentWithTheCommit() throws {
        let command = GitCommand.changes(try CommitHash(commitB), parent: .commit(try CommitHash(commitA)), emptyTree: sha1EmptyTree)
        #expect(command.arguments == global + [
            "diff-tree", "-r", "-z", "-M", "-C", "--raw", "--numstat", "--no-ext-diff", "--no-textconv", "--end-of-options", commitA, commitB,
        ])
    }

    @Test func changesOfARootCommitCompareTheEmptyTree() throws {
        let command = GitCommand.changes(try CommitHash(commitA), parent: .emptyTree, emptyTree: sha1EmptyTree)
        #expect(command.arguments.suffix(3) == ["--end-of-options", sha1EmptyTree, commitA])
    }

    @Test func changedPathsListTheNamesThatDifferBetweenTheBaseAndTheHeadWithoutRenames() throws {
        let command = GitCommand.changedPaths(base: try CommitHash(commitA), head: .commit(try CommitHash(commitB)), emptyTree: sha1EmptyTree)
        #expect(command.arguments == global + ["diff-tree", "-r", "-z", "--name-only", "--no-renames", "--end-of-options", commitA, commitB])
    }

    @Test func changedPathsOfAnUnbornHEADCompareTheBaseWithTheEmptyTree() throws {
        let command = GitCommand.changedPaths(base: try CommitHash(commitA), head: .emptyTree, emptyTree: sha1EmptyTree)
        #expect(command.arguments.suffix(3) == ["--end-of-options", commitA, sha1EmptyTree])
    }

    @Test func fileDiffOfARenamePassesBothPathsAfterTheSeparator() throws {
        let command = GitCommand.fileDiff(
            commit: try CommitHash(commitB), parent: .commit(try CommitHash(commitA)),
            path: try RepoPath("src/helpers.txt"), oldPath: try RepoPath("src/util.txt"), emptyTree: sha1EmptyTree
        )
        #expect(command.arguments == global + [
            "diff", "--no-color", "--no-ext-diff", "--no-textconv", "-M", "-C", "--histogram", "-U3", "--src-prefix=a/", "--dst-prefix=b/",
            "--end-of-options", commitA, commitB, "--", "src/util.txt", "src/helpers.txt",
        ])
    }

    @Test func fileDiffWithoutAnOldPathPassesOnePathAgainstTheEmptyTree() throws {
        let command = GitCommand.fileDiff(
            commit: try CommitHash(commitA), parent: .emptyTree, path: try RepoPath("README.md"), oldPath: nil, emptyTree: sha1EmptyTree
        )
        #expect(command.arguments.suffix(5) == ["--end-of-options", sha1EmptyTree, commitA, "--", "README.md"])
    }

    @Test func pathsBeginningWithADashStayOperandsAfterTheSeparator() throws {
        let command = GitCommand.fileDiff(
            commit: try CommitHash(commitA), parent: .emptyTree, path: try RepoPath("-p"), oldPath: try RepoPath("--output=x"),
            emptyTree: sha1EmptyTree
        )
        #expect(command.arguments.suffix(3) == ["--", "--output=x", "-p"])
    }

    @Test func fileDiffWithWholeFileContextTakesAMillionLinesOfContextInPlaceOfThree() throws {
        let command = GitCommand.fileDiff(
            commit: try CommitHash(commitB), parent: .commit(try CommitHash(commitA)), path: try RepoPath("a.md"), oldPath: nil, context: .wholeFile,
            emptyTree: sha1EmptyTree
        )
        #expect(command.arguments == global + [
            "diff", "--no-color", "--no-ext-diff", "--no-textconv", "-M", "-C", "--histogram", "-U1000000", "--src-prefix=a/", "--dst-prefix=b/",
            "--end-of-options", commitA, commitB, "--", "a.md",
        ])
    }

    @Test func treeEntryListsThePathsModeTypeIdAndSizeAtTheCommitAfterEndOfOptions() throws {
        #expect(GitCommand.treeEntry(try CommitHash(commitA), path: try RepoPath("-p")).arguments == global + [
            "ls-tree", "-z", "--format=%(objectmode) %(objecttype) %(objectname) %(objectsize)", "--end-of-options", commitA, "--", "-p",
        ])
    }

    @Test func treeEntriesListEachPathsModeTypeIdSizeAndPathAtTheCommitAfterEndOfOptions() throws {
        let command = GitCommand.treeEntries(try CommitHash(commitA), paths: [try RepoPath("about"), try RepoPath("-p/index.html")])
        #expect(command.arguments == global + [
            "ls-tree", "-z", "--format=%(objectmode) %(objecttype) %(objectname) %(objectsize)%x09%(path)", "--end-of-options", commitA, "--",
            "about", "-p/index.html",
        ])
        #expect(command.allowedExitCodes == [0])
    }

    @Test func mentionsAtACommitSearchTheFolderForTheFixedNamesAndAllowExitOneForNoMatch() throws {
        let command = GitCommand.mentions(at: try CommitHash(commitA), root: try RepoPath("docs"), names: ["styles.css", "-e"])
        #expect(command.arguments == global + [
            "grep", "-l", "-z", "-I", "-F", "--no-color", "--no-line-number", "--no-column", "--no-recurse-submodules",
            "-e", "styles.css", "-e", "-e", commitA, "--", "docs",
        ])
        #expect(command.allowedExitCodes == [0, 1])
    }

    @Test func mentionsInTheWorkingTreeSearchUntrackedFilesTooAndWithoutAFolderTheTopLevel() {
        let command = GitCommand.mentions(at: nil, root: nil, names: ["logo.png"])
        #expect(command.arguments == global + [
            "grep", "-l", "-z", "-I", "-F", "--no-color", "--no-line-number", "--no-column", "--no-recurse-submodules", "--untracked", "-e", "logo.png", "--",
        ])
        #expect(command.allowedExitCodes == [0, 1])
    }

    @Test func unignoredFilesListTheTrackedAndTheUntrackedNotIgnoredFilesAmongOrUnderThePaths() throws {
        let command = GitCommand.unignoredFiles([try RepoPath("index.html"), try RepoPath("-p/index.html")])
        #expect(command.arguments == global + ["ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", "index.html", "-p/index.html"])
        #expect(command.allowedExitCodes == [0])
    }

    @Test func blobPrintsTheBlobsBytes() throws {
        #expect(GitCommand.blob(try CommitHash(commitA)).arguments == global + ["cat-file", "blob", commitA])
    }

    @Test func blobCheckSendsTheIdsOnStdin() throws {
        let command = GitCommand.blobCheck([try CommitHash(commitA), try CommitHash(commitB)])
        #expect(command.arguments == global + ["cat-file", "--batch-check=%(objectname) %(objecttype) %(objectsize)"])
        #expect(command.input == "\(commitA)\n\(commitB)\n")
    }

    @Test func blobContentsSendsTheIdsOnStdin() throws {
        let command = GitCommand.blobContents([try CommitHash(commitA)])
        #expect(command.arguments == global + ["cat-file", "--batch"])
        #expect(command.input == "\(commitA)\n")
    }

    @Test func uncommittedStatusListsTrackedChangesAndEachUntrackedFileWithoutRenamesOrSubmoduleContents() {
        #expect(GitCommand.uncommittedStatus.arguments == global + [
            "status", "--porcelain=v2", "-z", "--untracked-files=all", "--ignore-submodules=dirty", "--no-renames",
        ])
    }

    @Test func uncommittedStatusOfAPathListsItsRecordsAsUncommittedStatusListsThemAfterDoubleDash() throws {
        #expect(GitCommand.uncommittedStatus(of: try RepoPath("-p")).arguments == GitCommand.uncommittedStatus.arguments + ["--", "-p"])
    }

    @Test func uncommittedChangesCompareTheBaseWithTheWorkTreeWithGitLFSsFilterOff() throws {
        let command = GitCommand.uncommittedChanges(base: .commit(try CommitHash(commitA)), emptyTree: sha1EmptyTree)
        #expect(command.arguments == global + lfsOff + [
            "diff-index", "-r", "-z", "-M", "-C", "--raw", "--numstat", "--no-ext-diff", "--no-textconv", "--ignore-submodules=dirty",
            "--end-of-options", commitA, "--",
        ])
    }

    @Test func uncommittedChangesOfAnUnbornHEADCompareTheEmptyTree() {
        let command = GitCommand.uncommittedChanges(base: .emptyTree, emptyTree: sha1EmptyTree)
        #expect(command.arguments.suffix(3) == ["--end-of-options", sha1EmptyTree, "--"])
    }

    @Test func uncommittedFileDiffOfAMovePassesBothPathsAfterTheSeparatorWithGitLFSsFilterOff() throws {
        let command = GitCommand.uncommittedFileDiff(
            base: .commit(try CommitHash(commitA)), path: try RepoPath("src/helpers.txt"), oldPath: try RepoPath("src/util.txt"),
            emptyTree: sha1EmptyTree
        )
        #expect(command.arguments == global + lfsOff + [
            "diff-index", "-p", "--no-color", "--no-ext-diff", "--no-textconv", "-M", "-C", "--histogram", "-U3", "--src-prefix=a/", "--dst-prefix=b/",
            "--ignore-submodules=dirty", "--end-of-options", commitA, "--", "src/util.txt", "src/helpers.txt",
        ])
    }

    @Test func uncommittedFileDiffWithWholeFileContextTakesAMillionLinesOfContextInPlaceOfThree() throws {
        let command = GitCommand.uncommittedFileDiff(
            base: .commit(try CommitHash(commitA)), path: try RepoPath("a.md"), oldPath: nil, context: .wholeFile, emptyTree: sha1EmptyTree
        )
        #expect(command.arguments == global + lfsOff + [
            "diff-index", "-p", "--no-color", "--no-ext-diff", "--no-textconv", "-M", "-C", "--histogram", "-U1000000", "--src-prefix=a/", "--dst-prefix=b/",
            "--ignore-submodules=dirty", "--end-of-options", commitA, "--", "a.md",
        ])
    }

    @Test func uncommittedFileDiffWithoutAnOldPathPassesOnePathAgainstTheEmptyTree() throws {
        let command = GitCommand.uncommittedFileDiff(base: .emptyTree, path: try RepoPath("-p"), oldPath: nil, emptyTree: sha1EmptyTree)
        #expect(command.arguments.suffix(4) == ["--end-of-options", sha1EmptyTree, "--", "-p"])
    }

    @Test func untrackedFileDiffComparesTheFileWithDevNullWithoutAnIndexWithGitLFSsFilterOff() throws {
        #expect(GitCommand.untrackedFileDiff(path: try RepoPath("-p")).arguments == global + lfsOff + [
            "diff", "--no-index", "--no-color", "--no-ext-diff", "--no-textconv", "--histogram", "-U3", "--src-prefix=a/", "--dst-prefix=b/",
            "--", "/dev/null", "-p",
        ])
    }

    @Test func untrackedFileDiffFromAFileComparesItWithTheUntrackedFileWithoutAnIndexWithGitLFSsFilterOff() throws {
        #expect(GitCommand.untrackedFileDiff(path: try RepoPath("-p"), from: "/tmp/base", context: .hunks).arguments == global + lfsOff + [
            "diff", "--no-index", "--no-color", "--no-ext-diff", "--no-textconv", "--histogram", "-U3", "--src-prefix=a/", "--dst-prefix=b/",
            "--", "/tmp/base", "-p",
        ])
    }

    @Test func untrackedFileDiffFromAFileWithWholeFileContextTakesAMillionLinesOfContext() throws {
        #expect(GitCommand.untrackedFileDiff(path: try RepoPath("a.md"), from: "/tmp/base", context: .wholeFile).arguments.contains("-U1000000"))
    }

    @Test func workingBlobsHashEachPathOnStdinCQuotedWithoutWritingThroughTheRepositorysFilters() throws {
        let command = GitCommand.workingBlobs([try RepoPath("a.txt"), try RepoPath("my \"notes\"\\\nb.txt\r")])
        #expect(command.arguments == global + ["hash-object", "--stdin-paths"])
        #expect(command.input == "\"a.txt\"\n\"my \\\"notes\\\"\\\\\\nb.txt\r\"\n")
        #expect(!command.arguments.contains("-w") && !command.arguments.contains("filter.lfs.clean="))
    }

    @Test func onlyTheUncommittedDiffsTurnGitLFSsFilterOff() throws {
        #expect(try uncommittedDiffCommands().allSatisfy { Array($0.arguments[global.count..<global.count + lfsOff.count]) == lfsOff })
        #expect(!GitCommand.uncommittedStatus.arguments.contains("filter.lfs.clean="))
    }

    @Test func emptyTreeDependsOnTheObjectFormat() {
        #expect(GitCommand.emptyTree(objectFormat: "sha1") == sha1EmptyTree)
        #expect(GitCommand.emptyTree(objectFormat: "sha256") == "6ef19b41225c5369f1c104d45d8d85efa9b057b53b14b4b9b939dd74decc5321")
        #expect(GitCommand.emptyTree(objectFormat: "md5") == nil)
    }
}
