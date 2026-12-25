import Foundation
import Testing
import GitCore
import RepoBuilder

@Suite(Scenario.Scope()) struct CleanupCandidatesTests {
    @Test func branchesMergedByAncestryOrBySquashWithoutWorktreesAreListedWithHowTheyAreMerged() async throws {
        let scenario = try Scenario.require()

        let candidates = try await scenario.client.cleanupCandidates()

        let branches = candidates.branches.filter { ["refs/heads/ancestry", "refs/heads/squashed"].contains($0.name) }
        #expect(branches == [
            CleanupBranch(name: "refs/heads/ancestry", tip: scenario.ancestry, reason: .merged(.ancestor), worktree: nil),
            CleanupBranch(name: "refs/heads/squashed", tip: scenario.squashed, reason: .merged(.content(scenario.squashCommit)), worktree: nil),
        ])
    }

    @Test func aMergedWorktreeWhoseUpstreamIsGoneIsListedAsMergedAndItsBranchTakesItsMergedStateAndNamesIt() async throws {
        let scenario = try Scenario.require()

        let candidates = try await scenario.client.cleanupCandidates()

        let worktree = try #require(candidates.worktrees.first { folder($0.path) == "done" })
        #expect(worktree == CleanupWorktree(
            path: worktree.path, branch: "refs/heads/done", head: scenario.done, reason: .merged(.content(scenario.doneSquash))
        ))
        #expect(candidates.branches.first { $0.name == "refs/heads/done" } == CleanupBranch(
            name: "refs/heads/done", tip: scenario.done, reason: .merged(.content(scenario.doneSquash)), worktree: worktree.path
        ))
    }

    @Test func aMergedBranchCheckedOutInADirtyOrLockedWorktreeIsLeftOutWithItsWorktree() async throws {
        let scenario = try Scenario.require()

        let candidates = try await scenario.client.cleanupCandidates()

        #expect(!candidates.worktrees.contains { ["dirty", "kept-locked"].contains(folder($0.path)) })
        #expect(!candidates.branches.contains { ["refs/heads/dirty", "refs/heads/kept-locked"].contains($0.name) })
    }

    @Test func aCleanUnmergedWorktreeWhoseUpstreamIsGoneIsListedWithItsCommitsMissingFromTheBaseAndItsBranchTakesItsReason() async throws {
        let scenario = try Scenario.require()

        let candidates = try await scenario.client.cleanupCandidates()

        let worktree = try #require(candidates.worktrees.first { folder($0.path) == "parked" })
        #expect(worktree == CleanupWorktree(
            path: worktree.path, branch: "refs/heads/parked", head: scenario.parked, reason: .upstreamGone(upstream: "refs/remotes/origin/parked", unmerged: 1)
        ))
        #expect(candidates.branches.first { $0.name == "refs/heads/parked" } == CleanupBranch(
            name: "refs/heads/parked", tip: scenario.parked, reason: .upstreamGone(upstream: "refs/remotes/origin/parked", unmerged: 1), worktree: worktree.path
        ))
    }

    @Test func anUnmergedWorktreeWhoseUpstreamIsGoneIsLeftOutWithItsBranchWhenDirtyOrLocked() async throws {
        let scenario = try Scenario.require()

        let candidates = try await scenario.client.cleanupCandidates()

        #expect(!candidates.worktrees.contains { ["parked-dirty", "parked-locked"].contains(folder($0.path)) })
        #expect(!candidates.branches.contains { ["refs/heads/parked-dirty", "refs/heads/parked-locked"].contains($0.name) })
    }

    @Test func mainMasterAndABranchTrackingTheBaseAreLeftOut() async throws {
        let scenario = try Scenario.require()

        let candidates = try await scenario.client.cleanupCandidates()

        #expect(!candidates.branches.contains { ["refs/heads/main", "refs/heads/master", "refs/heads/tracks-base"].contains($0.name) })
    }

    @Test func anUnmergedBranchWhoseUpstreamIsGoneIsListedWithItsCommitsMissingFromTheBase() async throws {
        let scenario = try Scenario.require()

        let candidates = try await scenario.client.cleanupCandidates()

        #expect(candidates.branches.first { $0.name == "refs/heads/gone-unmerged" } == CleanupBranch(
            name: "refs/heads/gone-unmerged", tip: scenario.goneUnmerged,
            reason: .upstreamGone(upstream: "refs/remotes/origin/gone-unmerged", unmerged: 2), worktree: nil
        ))
    }

    @Test func aMergedBranchWhoseUpstreamIsGoneCountsAsMerged() async throws {
        let scenario = try Scenario.require()

        let candidates = try await scenario.client.cleanupCandidates()

        #expect(candidates.branches.first { $0.name == "refs/heads/gone-merged" }?.reason == .merged(.ancestor))
    }

    @Test func anUnmergedBranchWithALiveUpstreamOrWithoutOneIsLeftOut() async throws {
        let scenario = try Scenario.require()

        let candidates = try await scenario.client.cleanupCandidates()

        #expect(!candidates.branches.contains { ["refs/heads/live", "refs/heads/local"].contains($0.name) })
    }

    @Test func aWorktreeWhoseFolderIsGoneIsListedUnlessLocked() async throws {
        let scenario = try Scenario.require()

        let candidates = try await scenario.client.cleanupCandidates()

        #expect(candidates.worktrees.filter { $0.reason == .folderMissing }.map { folder($0.path) } == ["stale"])
    }

    @Test func theCandidatesAreTheListedWorktreesAndBranchesInOrderAgainstTheBase() async throws {
        let scenario = try Scenario.require()

        let candidates = try await scenario.client.cleanupCandidates()

        #expect(candidates.base == WorktreeBase(ref: "refs/remotes/origin/main", name: "origin/main", commit: scenario.base))
        #expect(candidates.worktrees.map { folder($0.path) } == ["done", "parked", "stale"])
        #expect(candidates.branches.map(\.name) == [
            "refs/heads/ancestry", "refs/heads/done", "refs/heads/gone-merged", "refs/heads/gone-unmerged", "refs/heads/parked", "refs/heads/squashed",
        ])
        #expect(candidates.unchecked == 0)
    }

    @Test func readingTheCandidatesLeavesTheRefsAndTheWorktreeListAsTheyWere() async throws {
        let scenario = try Scenario.require()
        let refs = await BridgeReply.run(.refs, on: scenario.client), worktrees = try await scenario.client.worktrees()

        _ = try await scenario.client.cleanupCandidates()

        #expect(await BridgeReply.run(.refs, on: scenario.client) == refs)
        #expect(try await scenario.client.worktrees() == worktrees)
    }

    @Test func theJSONHoldsEachWorktreeAndBranchWithItsReason() async throws {
        let scenario = try Scenario.require()
        let candidates = try await scenario.client.cleanupCandidates()
        let done = try #require(candidates.worktrees.first { folder($0.path) == "done" }).path
        let parked = try #require(candidates.worktrees.first { folder($0.path) == "parked" }).path
        let stale = try #require(candidates.worktrees.first { folder($0.path) == "stale" })

        #expect(candidates.json == .object([
            "base": .object([
                "ref": .string("refs/remotes/origin/main"), "name": .string("origin/main"), "commit": .string(scenario.base.value),
            ]),
            "worktrees": .array([
                .object([
                    "path": .string(done), "branch": .string("refs/heads/done"), "head": .string(scenario.done.value), "reason": .string("merged"),
                    "merged": .object(["by": .string("content"), "commit": .string(scenario.doneSquash.value)]), "upstream": .null, "unmerged": .null,
                ]),
                .object([
                    "path": .string(parked), "branch": .string("refs/heads/parked"), "head": .string(scenario.parked.value), "reason": .string("upstreamGone"),
                    "merged": .null, "upstream": .string("refs/remotes/origin/parked"), "unmerged": .number(1),
                ]),
                .object([
                    "path": .string(stale.path), "branch": .null, "head": .string(try #require(stale.head).value), "reason": .string("folderMissing"),
                    "merged": .null, "upstream": .null, "unmerged": .null,
                ]),
            ]),
            "branches": .array([
                branchJSON("ancestry", tip: scenario.ancestry, merged: .object(["by": .string("ancestry")])),
                branchJSON(
                    "done", tip: scenario.done, merged: .object(["by": .string("content"), "commit": .string(scenario.doneSquash.value)]), worktree: done
                ),
                branchJSON("gone-merged", tip: scenario.goneMerged, merged: .object(["by": .string("ancestry")])),
                .object([
                    "name": .string("refs/heads/gone-unmerged"), "tip": .string(scenario.goneUnmerged.value), "reason": .string("upstreamGone"),
                    "merged": .null, "upstream": .string("refs/remotes/origin/gone-unmerged"), "unmerged": .number(2), "worktree": .null,
                ]),
                .object([
                    "name": .string("refs/heads/parked"), "tip": .string(scenario.parked.value), "reason": .string("upstreamGone"),
                    "merged": .null, "upstream": .string("refs/remotes/origin/parked"), "unmerged": .number(1), "worktree": .string(parked),
                ]),
                branchJSON("squashed", tip: scenario.squashed, merged: .object(["by": .string("content"), "commit": .string(scenario.squashCommit.value)])),
            ]),
            "unchecked": .number(0),
        ]))
    }

    @Test func theBridgeRepliesWithTheCandidates() async throws {
        let scenario = try Scenario.require()

        let reply = await BridgeReply.cleanupCandidates(on: scenario.client)

        #expect(reply == .success(["candidates": try await scenario.client.cleanupCandidates().json]))
    }
}

@Suite struct CleanupCandidatesWithoutTheSharedRepoTests {
    @Test func withoutABaseOnlyWorktreesWhoseFolderOrUpstreamIsGoneAndBranchesWhoseUpstreamIsGoneAreListed() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        try repo.branch("trunk")
        try repo.checkout("trunk")
        try repo.deleteBranch("main")
        try repo.branch("merged")
        let parked = try addParkedWorktree(repo, "parked")
        try FileManager.default.removeItem(at: try repo.addWorktree(detachedAt: "HEAD", folder: "stale"))
        let gone = try commitOnBranch(repo, "gone", file: "g.txt", from: "trunk")
        try repo.config("remote.origin.url", "/nowhere/origin.git")
        try repo.config("remote.origin.fetch", "+refs/heads/*:refs/remotes/origin/*")
        try configureGoneUpstream(repo, of: "gone")
        let client = try await open(repo)

        let candidates = try await client.cleanupCandidates()

        let parkedPath = try #require(candidates.worktrees.first { folder($0.path) == "parked" }).path
        #expect(candidates.base == nil)
        #expect(candidates.worktrees.map { folder($0.path) } == ["parked", "stale"])
        #expect(candidates.worktrees.map(\.reason) == [.upstreamGone(upstream: "refs/remotes/origin/parked", unmerged: nil), .folderMissing])
        #expect(candidates.branches == [
            CleanupBranch(name: "refs/heads/gone", tip: gone, reason: .upstreamGone(upstream: "refs/remotes/origin/gone", unmerged: nil), worktree: nil),
            CleanupBranch(
                name: "refs/heads/parked", tip: parked.tip, reason: .upstreamGone(upstream: "refs/remotes/origin/parked", unmerged: nil), worktree: parkedPath
            ),
        ])
    }

    @Test func theBasesOwnLocalBranchIsLeftOut() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        let trunk = try repo.commit("Initial commit")
        try repo.branch("trunk")
        try repo.branch("feature")
        try repo.updateRef("refs/remotes/origin/trunk", to: trunk)
        try repo.symbolicRef("refs/remotes/origin/HEAD", to: "refs/remotes/origin/trunk")
        let client = try await open(repo)

        let candidates = try await client.cleanupCandidates()

        #expect(candidates.branches.map(\.name) == ["refs/heads/feature"])
    }

    @Test func pastAHundredUnmergedBranchesTheNewestAreCheckedByContentAndTheRestCounted() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        // committed in this order, so oldest is the oldest tip and newest the newest
        try commitOnBranch(repo, "oldest", file: "old.txt")
        let middle = try commitOnBranch(repo, "middle-000", file: "middle.txt")
        for index in 1...98 { try repo.branch(String(format: "middle-%03d", index), at: middle.value) }
        let newest = try commitOnBranch(repo, "newest", file: "new.txt")
        try repo.squashMerge("oldest", message: "Squash oldest")
        let squash = try CommitHash(try repo.squashMerge("newest", message: "Squash newest"))
        let client = try await open(repo)

        let candidates = try await client.cleanupCandidates()

        #expect(candidates.branches == [CleanupBranch(name: "refs/heads/newest", tip: newest, reason: .merged(.content(squash)), worktree: nil)])
        #expect(candidates.unchecked == 1)
    }
}

@Suite(Drafts.Scope()) struct CombinedDraftsTests {
    @Test func aBaseHoldsTheDraftsItMergedOrSquashedInTheOrderAsked() async throws {
        let drafts = try Drafts.require()

        let combined = try await drafts.client.combinedDrafts(
            bases: [drafts.main], tips: [drafts.squashed, drafts.unmerged, drafts.merged, drafts.unrelated, drafts.editedAfterSquash]
        )

        #expect(combined == [drafts.main: [drafts.squashed, drafts.merged]])
    }

    @Test func eachBaseListsItsOwnDrafts() async throws {
        let drafts = try Drafts.require()

        let combined = try await drafts.client.combinedDrafts(
            bases: [drafts.main, drafts.online],
            tips: [drafts.merged, drafts.squashed, drafts.unmerged, drafts.squashedOnline, drafts.unrelated, drafts.editedAfterSquash]
        )

        #expect(combined == [drafts.main: [drafts.merged, drafts.squashed], drafts.online: [drafts.merged, drafts.squashedOnline]])
    }

    @Test func aBaseThatHoldsNoneHasAnEmptyList() async throws {
        let drafts = try Drafts.require()

        #expect(try await drafts.client.combinedDrafts(bases: [drafts.online], tips: [drafts.unmerged]) == [drafts.online: []])
    }

    @Test func aTipTheRepositoryLacksFailsTheWholeRequest() async throws {
        let drafts = try Drafts.require()
        let missing = try CommitHash(String(repeating: "d", count: 40))

        await #expect(throws: GitError.self) { try await drafts.client.combinedDrafts(bases: [drafts.main], tips: [drafts.merged, missing]) }
    }

    @Test func theBridgeRepliesWithTheTipsByBase() async throws {
        let drafts = try Drafts.require()

        let reply = await BridgeReply.combinedDrafts(bases: [drafts.main, drafts.online], tips: [drafts.squashed, drafts.unmerged], on: drafts.client)

        #expect(reply == .success(["combined": .object([
            drafts.main.value: .array([.string(drafts.squashed.value)]), drafts.online.value: .array([]),
        ])]))
    }
}

private struct Drafts: Sendable {
    @TaskLocal static var current: Drafts?

    let client: GitClient
    let main: CommitHash, online: CommitHash
    let merged: CommitHash, squashed: CommitHash, squashedOnline: CommitHash, unmerged: CommitHash, unrelated: CommitHash, editedAfterSquash: CommitHash

    static func require() throws -> Drafts {
        try #require(current, "CombinedDraftsTests needs the Drafts.Scope trait")
    }

    struct Scope: SuiteTrait, TestScoping {
        func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
            let repo = try RepoBuilder()
            defer { try? repo.remove() }
            let drafts = try await Drafts.build(repo)
            try await Drafts.$current.withValue(drafts) { try await function() }
        }
    }

    // main and online part after they both have the merged draft
    private static func build(_ repo: RepoBuilder) async throws -> Drafts {
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        let merged = try commitOnBranch(repo, "merged", file: "merged.txt")
        try repo.merge(["merged"], message: "Merge merged")
        try repo.branch("online")

        let squashed = try commitOnBranch(repo, "squashed", file: "squashed.txt")
        try repo.squashMerge("squashed", message: "Squash squashed")
        try commitOnBranch(repo, "edited", file: "edited.txt")
        try repo.squashMerge("edited", message: "Squash edited")
        try repo.checkout("edited")
        try repo.write("edited.txt", "edited again\n")
        let editedAfterSquash = try CommitHash(try repo.commit("Edit it again"))
        try repo.checkout("main")
        let unmerged = try commitOnBranch(repo, "unmerged", file: "unmerged.txt")
        try repo.write("later.txt", "later\n")
        let main = try CommitHash(try repo.commit("Later work"))

        try repo.checkout("online")
        let squashedOnline = try commitOnBranch(repo, "squashed-online", file: "online.txt", from: "online")
        let online = try CommitHash(try repo.squashMerge("squashed-online", message: "Squash squashed-online"))
        try repo.checkoutOrphan("unrelated")
        try repo.write("unrelated.txt", "unrelated\n")
        let unrelated = try CommitHash(try repo.commit("Unrelated work"))
        return Drafts(
            client: try await open(repo), main: main, online: online, merged: merged, squashed: squashed, squashedOnline: squashedOnline,
            unmerged: unmerged, unrelated: unrelated, editedAfterSquash: editedAfterSquash
        )
    }
}

private struct Scenario: Sendable {
    @TaskLocal static var current: Scenario?

    let client: GitClient
    let base: CommitHash, ancestry: CommitHash, squashed: CommitHash, squashCommit: CommitHash, done: CommitHash, doneSquash: CommitHash
    let goneMerged: CommitHash, goneUnmerged: CommitHash, parked: CommitHash

    static func require() throws -> Scenario {
        try #require(current, "CleanupCandidatesTests needs the Scenario.Scope trait")
    }

    struct Scope: SuiteTrait, TestScoping {
        func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
            let source = try RepoBuilder()
            defer { try? source.remove() }
            try source.write("a.txt", "a\n")
            try source.commit("Initial commit")
            let repo = try RepoBuilder(cloning: source)
            defer { try? repo.remove() }
            let scenario = try await Scenario.build(repo)
            try await Scenario.$current.withValue(scenario) { try await function() }
        }
    }

    // a clone whose origin/main is moved to main last, as a fetch after pushing the merges would
    private static func build(_ repo: RepoBuilder) async throws -> Scenario {
        let ancestry = try commitOnBranch(repo, "ancestry", file: "ancestry.txt")
        try repo.merge(["ancestry"], message: "Merge ancestry")
        let squashed = try commitOnBranch(repo, "squashed", file: "squashed.txt")
        let squashCommit = try repo.squashMerge("squashed", message: "Squash squashed")
        let goneMerged = try commitOnBranch(repo, "gone-merged", file: "gone-merged.txt")
        try repo.merge(["gone-merged"], message: "Merge gone-merged")
        try configureGoneUpstream(repo, of: "gone-merged")
        try repo.branch("master")
        try repo.branch("tracks-base")
        try repo.config("branch.tracks-base.remote", "origin")
        try repo.config("branch.tracks-base.merge", "refs/heads/main")

        let done = repo.builder(forWorktree: try repo.addWorktree(branch: "done"))
        try done.write("done.txt", "done\n")
        let doneTip = try done.commit("Done work")
        let doneSquash = try repo.squashMerge("done", message: "Squash done")
        try configureGoneUpstream(repo, of: "done")
        let dirty = repo.builder(forWorktree: try repo.addWorktree(branch: "dirty"))
        try dirty.write("new.txt", "new\n")
        try repo.lockWorktree(try repo.addWorktree(branch: "kept-locked"), reason: nil)
        let parked = try addParkedWorktree(repo, "parked")
        try repo.builder(forWorktree: try addParkedWorktree(repo, "parked-dirty").folder).write("untracked.txt", "untracked\n")
        try repo.lockWorktree(try addParkedWorktree(repo, "parked-locked").folder, reason: nil)
        try FileManager.default.removeItem(at: try repo.addWorktree(detachedAt: "HEAD", folder: "stale"))
        let staleLocked = try repo.addWorktree(detachedAt: "HEAD", folder: "stale-locked")
        try repo.lockWorktree(staleLocked, reason: nil)
        try FileManager.default.removeItem(at: staleLocked)

        try commitOnBranch(repo, "gone-unmerged", file: "gone-1.txt")
        try repo.checkout("gone-unmerged")
        try repo.write("gone-2.txt", "gone\n")
        let goneUnmergedTip = try repo.commit("More gone work")
        try repo.checkout("main")
        try configureGoneUpstream(repo, of: "gone-unmerged")
        let live = try commitOnBranch(repo, "live", file: "live.txt")
        try repo.updateRef("refs/remotes/origin/live", to: live.value)
        try repo.config("branch.live.remote", "origin")
        try repo.config("branch.live.merge", "refs/heads/live")
        try commitOnBranch(repo, "local", file: "local.txt")

        let base = try repo.revParse("main")
        try repo.updateRef("refs/remotes/origin/main", to: base)
        return Scenario(
            client: try await open(repo), base: try CommitHash(base), ancestry: ancestry, squashed: squashed, squashCommit: try CommitHash(squashCommit),
            done: try CommitHash(doneTip), doneSquash: try CommitHash(doneSquash), goneMerged: goneMerged, goneUnmerged: try CommitHash(goneUnmergedTip),
            parked: parked.tip
        )
    }
}

private func branchJSON(_ name: String, tip: CommitHash, merged: JSONValue, worktree: String? = nil) -> JSONValue {
    .object([
        "name": .string("refs/heads/" + name), "tip": .string(tip.value), "reason": .string("merged"), "merged": merged, "upstream": .null,
        "unmerged": .null, "worktree": worktree.map(JSONValue.string) ?? .null,
    ])
}

@discardableResult
private func commitOnBranch(_ repo: RepoBuilder, _ branch: String, file: String, from start: String = "main") throws -> CommitHash {
    try repo.branch(branch)
    try repo.checkout(branch)
    try repo.write(file, file + "\n")
    let tip = try repo.commit("Work on \(branch)")
    try repo.checkout(start)
    return try CommitHash(tip)
}

// origin/<branch> is never created, so the upstream is gone
private func configureGoneUpstream(_ repo: RepoBuilder, of branch: String) throws {
    try repo.config("branch.\(branch).remote", "origin")
    try repo.config("branch.\(branch).merge", "refs/heads/\(branch)")
}

private func addParkedWorktree(_ repo: RepoBuilder, _ branch: String) throws -> (folder: URL, tip: CommitHash) {
    let folder = try repo.addWorktree(branch: branch)
    let worktree = repo.builder(forWorktree: folder)
    try worktree.write("\(branch).txt", "\(branch)\n")
    let tip = try CommitHash(try worktree.commit("Work on \(branch)"))
    try configureGoneUpstream(repo, of: branch)
    return (folder, tip)
}

private func folder(_ path: String) -> String {
    URL(fileURLWithPath: path).lastPathComponent
}

private func open(_ repo: RepoBuilder) async throws -> GitClient {
    try await GitClient.open(repo.root, runner: makeRunner(home: repo.directory))
}

private func makeRunner(home: URL) throws -> GitRunner {
    let environment = ProcessInfo.processInfo.environment.merging(["HOME": home.path, "XDG_CONFIG_HOME": home.path]) { $1 }
    return GitRunner(git: try GitLocator.find(), environment: environment)
}
