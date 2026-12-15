import Foundation
import Testing
import GitCore
import RepoBuilder

@Suite struct WorktreeOverviewTests {
    @Test func theBaseIsTheBranchOriginHEADPointsAt() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        let trunk = try repo.commit("Initial commit")
        try repo.write("b.txt", "b\n")
        try repo.commit("Main work")
        try repo.updateRef("refs/remotes/origin/trunk", to: trunk)
        try repo.symbolicRef("refs/remotes/origin/HEAD", to: "refs/remotes/origin/trunk")
        let client = try await open(repo)

        let overview = try await client.worktreeOverview(full: false)

        #expect(overview.base == WorktreeBase(ref: "refs/remotes/origin/trunk", name: "origin/trunk", commit: try CommitHash(trunk)))
    }

    @Test func aDanglingOriginHEADFallsBackToMain() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        let main = try repo.commit("Initial commit")
        try repo.symbolicRef("refs/remotes/origin/HEAD", to: "refs/remotes/origin/gone")
        let client = try await open(repo)

        let overview = try await client.worktreeOverview(full: false)

        #expect(overview.base == WorktreeBase(ref: "refs/heads/main", name: "main", commit: try CommitHash(main)))
    }

    @Test func masterIsTheBaseWithoutMainAndABranchUnderMainsNameIsNotMain() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        let master = try repo.commit("Initial commit")
        try repo.branch("master")
        try repo.checkout("master")
        try repo.deleteBranch("main")
        try repo.branch("main/feature")
        try repo.checkout("main/feature")
        try repo.write("b.txt", "b\n")
        try repo.commit("Feature work")
        try repo.checkout("master")
        let client = try await open(repo)

        let overview = try await client.worktreeOverview(full: false)

        #expect(overview.base == WorktreeBase(ref: "refs/heads/master", name: "master", commit: try CommitHash(master)))
    }

    @Test func withoutOriginHEADMainOrMasterThereIsNoBaseOrComparison() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        try repo.branch("trunk")
        try repo.checkout("trunk")
        try repo.deleteBranch("main")
        let client = try await open(repo)

        let overview = try await client.worktreeOverview(full: true)

        #expect(overview.base == nil)
        #expect(overview.entries.map(\.comparison) == [nil])
    }

    @Test func aRepositoryWithoutCommitsListsItsUnbornWorktreeWithItsFileActivity() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.touch("a.txt", at: date(1_650_000_000))
        let client = try await open(repo)

        let overview = try await client.worktreeOverview(full: true)

        #expect(overview.entries.map { [$0.uncommitted, $0.lastActivity] } == [[1, 1_650_000_000]])
    }

    @Test func theFirstEntryIsTheMainWorktree() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        _ = try repo.addWorktree(branch: "side")
        let client = try await open(repo)

        let overview = try await client.worktreeOverview(full: false)

        #expect(overview.entries.map { [folder($0), "\($0.isMain)"] } == [["repo", "true"], ["side", "false"]])
    }

    @Test func aBareMainEntryIsLeftOutAndNoEntryIsMain() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        let side = try repo.addWorktree(branch: "side")
        try repo.config("core.bare", "true")
        let client = try await GitClient.open(side, runner: makeRunner(home: repo.directory))

        let overview = try await client.worktreeOverview(full: false)

        #expect(overview.entries.map { [folder($0), "\($0.isMain)"] } == [["side", "false"]])
    }

    @Test func aPrunableEntryHasNoReadsAndOnlyItsHint() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        let folder = try repo.addWorktree(branch: "stale")
        try repo.config("branch.stale.description", "Stale work.")
        try configureOrigin(repo, upstreamOf: "stale")
        try FileManager.default.removeItem(at: folder)
        let client = try await open(repo)
        let overview = try await client.worktreeOverview(full: true)
        let stale = try #require(overview.entries.last)

        #expect(stale == WorktreeEntry(
            worktree: stale.worktree, isMain: false, uncommitted: nil, description: nil, upstreamGone: false, lastActivity: nil, comparison: nil,
            overlaps: [], hints: [WorktreeHint(kind: .prune, command: "git -C '\(client.repo.commonDir)' worktree prune")], error: nil
        ))
    }

    @Test func aWorktreeWhoseReadsFailGetsGitsMessageWhileTheOthersKeepTheirFields() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try repo.config("branch.side.description", "Side work.")
        try side.chmod(".git", 0)
        defer { try? side.chmod(".git", 0o644) }
        try repo.write("b.txt", "b\n")
        let client = try await open(repo)

        let overview = try await client.worktreeOverview(full: true)

        let (main, failed) = (try #require(overview.entries.first), try #require(overview.entries.last))
        #expect(failed.error?.contains("/side/.git': Permission denied") == true)
        #expect([failed.uncommitted, failed.lastActivity] == [nil, nil])
        #expect(failed.description == nil && failed.comparison == nil)
        #expect(main.uncommitted == 1 && main.comparison != nil && main.error == nil)
    }

    @Test func aDescriptionKeepsItsNewlines() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        try repo.config("branch.main.description", "Line one.\nLine two.\n")
        let client = try await open(repo)

        let overview = try await client.worktreeOverview(full: true)

        #expect(overview.entries.map(\.description) == ["Line one.\nLine two.\n"])
    }

    @Test func aBranchNameWithDotsGetsItsOwnDescription() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        _ = try repo.addWorktree(branch: "feat")
        _ = try repo.addWorktree(branch: "feat.v2")
        try repo.config("branch.feat.v2.description", "The second take.")
        let client = try await open(repo)

        let overview = try await client.worktreeOverview(full: true)

        #expect(overview.entries.map { [folder($0), $0.description] } == [["repo", nil], ["feat", nil], ["feat.v2", "The second take."]])
    }

    @Test func aBranchWhoseUpstreamRefIsMissingHasItsUpstreamGone() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        _ = try repo.addWorktree(branch: "gone")
        _ = try repo.addWorktree(branch: "kept")
        try configureOrigin(repo, upstreamOf: "gone")
        try configureOrigin(repo, upstreamOf: "kept")
        try repo.updateRef("refs/remotes/origin/kept", to: "HEAD")
        let client = try await open(repo)

        let overview = try await client.worktreeOverview(full: true)

        #expect(overview.entries.map { "\(folder($0)) \($0.upstreamGone)" } == ["repo false", "gone true", "kept false"])
    }

    @Test func lastActivityIsTheHeadsCommitTimeOrANewerModification() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        let newer = repo.builder(forWorktree: try repo.addWorktree(branch: "newer"))
        try newer.write("a.txt", "newer\n")
        try newer.touch("a.txt", at: date(1_800_000_000))
        let older = repo.builder(forWorktree: try repo.addWorktree(branch: "older"))
        try older.write("b.txt", "older\n")
        try older.touch("b.txt", at: date(1_600_000_000))
        let client = try await open(repo)

        let overview = try await client.worktreeOverview(full: true)

        #expect(overview.entries.map { "\(folder($0)) \($0.lastActivity ?? 0)" } == ["repo 1700000060", "newer 1800000000", "older 1700000060"])
    }

    @Test func theActivityOfACleanWorktreeIsItsHeadsCommitTime() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        try repo.touch("a.txt", at: date(1_800_000_000))
        let client = try await open(repo)

        #expect(try await client.activity() == 1_700_000_060)
    }

    @Test func aFileModifiedAfterTheCommitGivesItsTime() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        try repo.write("a.txt", "changed\n")
        try repo.touch("a.txt", at: date(1_800_000_000))
        let client = try await open(repo)

        #expect(try await client.activity() == 1_800_000_000)
    }

    @Test func anUntrackedFileCountsAsActivity() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        try repo.write("new.txt", "new\n")
        try repo.touch("new.txt", at: date(1_800_000_000))
        let client = try await open(repo)

        #expect(try await client.activity() == 1_800_000_000)
    }

    @Test func aLinkedWorktreeGivesItsOwnActivity() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        try repo.write("a.txt", "main\n")
        try repo.touch("a.txt", at: date(1_900_000_000))
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try side.write("b.txt", "side\n")
        try side.touch("b.txt", at: date(1_800_000_000))

        #expect(try await open(side).activity() == 1_800_000_000)
        #expect(try await open(repo).activity() == 1_900_000_000)
    }

    @Test func anUnbornBranchWithoutFilesHasNoActivity() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        let client = try await open(repo)

        #expect(try await client.activity() == nil)
    }

    @Test func theActivityIsTheOverviewsLastActivityForTheSameWorktree() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try side.write("a.txt", "side\n")
        try side.touch("a.txt", at: date(1_750_000_000))
        let client = try await open(side)

        let overview = try await client.worktreeOverview(full: true)

        let entry = try #require(overview.entries.first { folder($0) == "side" })
        #expect(try await client.activity() == entry.lastActivity)
        #expect(entry.lastActivity == 1_750_000_000)
    }

    @Test func worktreesChangingTheSamePathsOverlapOnThemInListOrder() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        for name in ["x", "y", "z"] { try repo.write("\(name).txt", "\(name)\n") }
        try repo.commit("Initial commit")
        let a = repo.builder(forWorktree: try repo.addWorktree(branch: "a"))
        try a.write("y.txt", "a\n")
        try a.write("x.txt", "a\n")
        try a.commit("Work on a")
        let b = repo.builder(forWorktree: try repo.addWorktree(branch: "b"))
        try b.write("z.txt", "b\n")
        try b.commit("Work on b")
        try b.write("x.txt", "b\n")
        try b.write("y.txt", "b\n")
        let c = repo.builder(forWorktree: try repo.addWorktree(branch: "c"))
        try c.write("x.txt", "c\n")
        try c.commit("Work on c")
        let client = try await open(repo)
        let parent = URL(fileURLWithPath: client.repo.root).deletingLastPathComponent()
        let path = { (name: String) in parent.appendingPathComponent(name).path }

        let overview = try await client.worktreeOverview(full: true)

        #expect(overview.entries.map(\.overlaps) == [
            [],
            [WorktreeOverlap(path: path("b"), paths: ["x.txt", "y.txt"]), WorktreeOverlap(path: path("c"), paths: ["x.txt"])],
            [WorktreeOverlap(path: path("a"), paths: ["x.txt", "y.txt"]), WorktreeOverlap(path: path("c"), paths: ["x.txt"])],
            [WorktreeOverlap(path: path("a"), paths: ["x.txt"]), WorktreeOverlap(path: path("b"), paths: ["x.txt"])],
        ])
    }

    @Test func aMergedWorktreeIsLeftOutOfOverlaps() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        let merged = repo.builder(forWorktree: try repo.addWorktree(branch: "merged"))
        try merged.write("a.txt", "merged\n")
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try side.write("a.txt", "side\n")
        try side.commit("Side work")
        let client = try await open(repo)

        let overview = try await client.worktreeOverview(full: true)

        #expect(overview.entries.map(\.overlaps) == [[], [], []])
    }

    @Test func aWorktreeWithoutAMergeBaseIsLeftOutOfOverlaps() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        try repo.checkoutOrphan("orphan")
        try repo.write("a.txt", "orphan\n")
        try repo.commit("Orphan root")
        try repo.checkout("main")
        _ = try repo.addWorktree(checkingOut: "orphan", folder: "orphan")
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try side.write("a.txt", "side\n")
        try side.commit("Side work")
        let client = try await open(repo)

        let overview = try await client.worktreeOverview(full: true)

        #expect(overview.entries.map(\.overlaps) == [[], [], []])
    }

    @Test func eachHintShowsOnlyWhenItsConditionsHold() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        _ = try repo.addWorktree(branch: "done")
        try repo.builder(forWorktree: try repo.addWorktree(branch: "dirty")).write("b.txt", "b\n")
        try repo.lockWorktree(try repo.addWorktree(branch: "held"), reason: nil)
        let busy = try repo.addWorktree(branch: "busy")
        try repo.builder(forWorktree: busy).write("c.txt", "c\n")
        try repo.builder(forWorktree: busy).commit("Busy work")
        try repo.lockWorktree(busy, reason: "agent running")
        try FileManager.default.removeItem(at: try repo.addWorktree(branch: "gone"))
        let kept = try repo.addWorktree(branch: "kept")
        try repo.lockWorktree(kept, reason: "on a disk")
        try FileManager.default.removeItem(at: kept)
        let client = try await open(repo)

        let overview = try await client.worktreeOverview(full: true)

        #expect(overview.entries.map { "\(folder($0)): " + $0.hints.map(\.kind.rawValue).joined(separator: " ") } == [
            "repo: ", "busy: ", "dirty: ", "done: remove", "gone: prune", "held: unlock", "kept: unlock",
        ])
    }

    @Test func hintsQuoteTheirPathsForTheShell() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        try repo.branch("done")
        _ = try repo.addWorktree(checkingOut: "done", folder: "it's done")
        let client = try await open(repo)
        let parent = URL(fileURLWithPath: client.repo.root).deletingLastPathComponent().path

        let overview = try await client.worktreeOverview(full: true)

        #expect(overview.entries.last?.hints == [
            WorktreeHint(kind: .remove, command: "git -C '\(client.repo.commonDir)' worktree remove '\(parent)/it'\\''s done'"),
        ])
    }

    @Test func eachHintRunInAShellRemovesUnlocksOrPrunesAsPrinted() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        try repo.branch("done")
        _ = try repo.addWorktree(checkingOut: "done", folder: "it's done")
        try repo.lockWorktree(try repo.addWorktree(branch: "held"), reason: "agent running")
        try FileManager.default.removeItem(at: try repo.addWorktree(branch: "gone"))
        let client = try await open(repo)
        let hints = try await client.worktreeOverview(full: true).entries.flatMap(\.hints)

        for hint in hints { try runInShell(hint.command, home: repo.directory) }

        let after = try await client.worktrees()
        #expect(hints.map(\.kind) == [.prune, .unlock, .remove])
        #expect(after.map { "\(URL(fileURLWithPath: $0.root).lastPathComponent) \($0.locked ?? "unlocked")" } == ["repo unlocked", "held unlocked"])
    }

    @Test func theWorkBaseIsTheMergeBaseOfTheBaseAndHEAD() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        let fork = try repo.commit("Initial commit")
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try side.write("b.txt", "b\n")
        try side.commit("Side work")
        try repo.write("c.txt", "c\n")
        try repo.commit("Main work")
        let client = try await GitClient.open(side.root, runner: makeRunner(home: repo.directory))

        #expect(try await client.workBase() == CommitHash(fork))
    }

    @Test func theWorkBaseNeedsABase() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        try repo.branch("trunk")
        try repo.checkout("trunk")
        try repo.deleteBranch("main")
        let client = try await open(repo)

        await #expect(throws: GitError.failed(exitCode: 0, stderr: "No base branch: origin/HEAD, main and master don't exist.")) {
            try await client.workBase()
        }
    }

    @Test func theWorkBaseNeedsACommitAtHEAD() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("Initial commit")
        try repo.checkoutOrphan("fresh")
        let client = try await open(repo)

        await #expect(throws: GitError.failed(exitCode: 0, stderr: "HEAD has no commits yet.")) { try await client.workBase() }
    }

    @Test func theWorkBaseNeedsAMergeBase() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        let main = try repo.commit("Initial commit")
        try repo.updateRef("refs/remotes/origin/main", to: main)
        try repo.symbolicRef("refs/remotes/origin/HEAD", to: "refs/remotes/origin/main")
        try repo.checkoutOrphan("orphan")
        try repo.commit("Orphan root")
        let client = try await open(repo)

        await #expect(throws: GitError.failed(exitCode: 0, stderr: "origin/main and HEAD have no merge base.")) { try await client.workBase() }
    }

    @Test func theJSONOfAFullReadHoldsEveryField() async throws {
        let shapes = try EveryShape()
        defer { try? shapes.repo.remove() }
        let client = try await open(shapes.repo)
        let (common, path) = (client.repo.commonDir, shapes.paths(client))

        let json = try await client.worktreeOverview(full: true).json

        #expect(json == overview(base: shapes.squash, commonDir: common, [
            entry(
                path: path("repo"), main: true, branch: "refs/heads/main", head: shapes.squash, uncommitted: 0, lastActivity: 1_700_000_180,
                comparison: comparison(ahead: 0, behind: 0, mergeBase: shapes.squash, files: 0, paths: [], merged: .object(["by": .string("ancestry")]))
            ),
            entry(
                path: path("other"), head: shapes.other, uncommitted: 0, lastActivity: 1_700_000_300,
                comparison: comparison(ahead: 1, behind: 0, mergeBase: shapes.squash, files: 1, paths: ["a.txt"], merged: .null),
                overlaps: [overlap(path: path("side"), paths: ["a.txt"])]
            ),
            entry(
                path: path("shipped"), branch: "refs/heads/shipped", head: shapes.shipped, uncommitted: 0, upstreamGone: true, lastActivity: 1_700_000_120,
                comparison: comparison(
                    ahead: 1, behind: 1, mergeBase: shapes.initial, files: 1, paths: ["b.txt"],
                    merged: .object(["by": .string("content"), "commit": .string(shapes.squash)])
                ),
                hints: [hint(kind: "remove", command: "git -C '\(common)' worktree remove '\(path("shipped"))'")]
            ),
            entry(
                path: path("side"), branch: "refs/heads/side", head: shapes.side, locked: "agent running", uncommitted: 1,
                description: "Side work.\nSecond line.", lastActivity: 1_800_000_000,
                comparison: comparison(ahead: 1, behind: 0, mergeBase: shapes.squash, files: 2, paths: ["a.txt", "c.txt"], merged: .null),
                overlaps: [overlap(path: path("other"), paths: ["a.txt"])]
            ),
            entry(path: path("stale"), head: shapes.squash, prunable: true, hints: [hint(kind: "prune", command: "git -C '\(common)' worktree prune")]),
        ]))
    }

    @Test func theJSONWithoutFullHasTheListAndTheUncommittedCounts() async throws {
        let shapes = try EveryShape()
        defer { try? shapes.repo.remove() }
        let client = try await open(shapes.repo)
        let path = shapes.paths(client)

        let json = try await client.worktreeOverview(full: false).json

        #expect(json == overview(base: shapes.squash, commonDir: client.repo.commonDir, [
            entry(path: path("repo"), main: true, branch: "refs/heads/main", head: shapes.squash, uncommitted: 0),
            entry(path: path("other"), head: shapes.other, uncommitted: 0),
            entry(path: path("shipped"), branch: "refs/heads/shipped", head: shapes.shipped, uncommitted: 0),
            entry(path: path("side"), branch: "refs/heads/side", head: shapes.side, locked: "agent running", uncommitted: 1),
            entry(path: path("stale"), head: shapes.squash, prunable: true),
        ]))
    }
}

private struct EveryShape {
    let repo: RepoBuilder
    let initial: String, shipped: String, squash: String, side: String, other: String

    init() throws {
        repo = try RepoBuilder()
        try repo.write("a.txt", "a\n")
        try repo.write("b.txt", "b\n")
        initial = try repo.commit("Initial commit")
        let shippedTree = repo.builder(forWorktree: try repo.addWorktree(branch: "shipped"))
        try shippedTree.write("b.txt", "shipped\n")
        shipped = try shippedTree.commit("Ship")
        squash = try repo.squashMerge("shipped", message: "Ship (#1)")
        try repo.updateRef("refs/remotes/origin/main", to: "HEAD")
        try repo.symbolicRef("refs/remotes/origin/HEAD", to: "refs/remotes/origin/main")
        try configureOrigin(repo, upstreamOf: "shipped")

        let sideFolder = try repo.addWorktree(branch: "side")
        let sideTree = repo.builder(forWorktree: sideFolder)
        try sideTree.write("a.txt", "side\n")
        side = try sideTree.commit("Side work")
        try sideTree.write("c.txt", "c\n")
        try sideTree.touch("c.txt", at: date(1_800_000_000))
        try repo.lockWorktree(sideFolder, reason: "agent running")
        try repo.config("branch.side.description", "Side work.\nSecond line.")

        let otherTree = repo.builder(forWorktree: try repo.addWorktree(detachedAt: "HEAD", folder: "other"))
        try otherTree.write("a.txt", "other\n")
        other = try otherTree.commit("Other work")
        try FileManager.default.removeItem(at: try repo.addWorktree(detachedAt: "HEAD", folder: "stale"))
    }

    func paths(_ client: GitClient) -> (String) -> String {
        let parent = URL(fileURLWithPath: client.repo.root).deletingLastPathComponent()
        return { $0 == "repo" ? client.repo.root : parent.appendingPathComponent($0).path }
    }
}

private func overview(base: String, commonDir: String, _ entries: [JSONValue]) -> JSONValue {
    .object([
        "base": .object(["ref": .string("refs/remotes/origin/main"), "name": .string("origin/main"), "commit": .string(base)]),
        "commonDir": .string(commonDir), "worktrees": .array(entries),
    ])
}

private func entry(
    path: String, main: Bool = false, branch: String? = nil, head: String, locked: String? = nil, prunable: Bool = false, uncommitted: Int? = nil,
    description: String? = nil, upstreamGone: Bool = false, lastActivity: Int? = nil, comparison: JSONValue = .null,
    overlaps: [JSONValue] = [], hints: [JSONValue] = []
) -> JSONValue {
    .object([
        "path": .string(path), "main": .bool(main), "branch": branch.map(JSONValue.string) ?? .null, "head": .string(head),
        "locked": locked.map(JSONValue.string) ?? .null, "prunable": .bool(prunable), "uncommitted": uncommitted.map { .number(Double($0)) } ?? .null,
        "description": description.map(JSONValue.string) ?? .null, "upstreamGone": .bool(upstreamGone),
        "lastActivity": lastActivity.map { .number(Double($0)) } ?? .null, "comparison": comparison,
        "overlaps": .array(overlaps), "hints": .array(hints), "error": .null,
    ])
}

private func comparison(ahead: Int, behind: Int, mergeBase: String, files: Int, paths: [String], merged: JSONValue) -> JSONValue {
    .object([
        "ahead": .number(Double(ahead)), "behind": .number(Double(behind)), "mergeBase": .string(mergeBase), "files": .number(Double(files)),
        "paths": .array(paths.map(JSONValue.string)), "merged": merged,
    ])
}

private func overlap(path: String, paths: [String]) -> JSONValue {
    .object(["path": .string(path), "paths": .array(paths.map(JSONValue.string))])
}

private func hint(kind: String, command: String) -> JSONValue {
    .object(["kind": .string(kind), "command": .string(command)])
}

private func configureOrigin(_ repo: RepoBuilder, upstreamOf branch: String) throws {
    try repo.config("remote.origin.url", "/nowhere/origin.git")
    try repo.config("remote.origin.fetch", "+refs/heads/*:refs/remotes/origin/*")
    try repo.config("branch.\(branch).remote", "origin")
    try repo.config("branch.\(branch).merge", "refs/heads/\(branch)")
}

private func runInShell(_ command: String, home: URL) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", command]
    process.currentDirectoryURL = home
    let git = try GitLocator.find().deletingLastPathComponent().path
    process.environment = ["HOME": home.path, "PATH": "\(git):/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null"]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0, "\(command) exited with \(process.terminationStatus)")
}

private func folder(_ entry: WorktreeEntry) -> String {
    URL(fileURLWithPath: entry.worktree.root).lastPathComponent
}

private func date(_ seconds: Int) -> Date {
    Date(timeIntervalSince1970: TimeInterval(seconds))
}

private func open(_ repo: RepoBuilder) async throws -> GitClient {
    try await GitClient.open(repo.root, runner: makeRunner(home: repo.directory))
}

private func makeRunner(home: URL) throws -> GitRunner {
    let environment = ProcessInfo.processInfo.environment.merging(["HOME": home.path, "XDG_CONFIG_HOME": home.path]) { $1 }
    return GitRunner(git: try GitLocator.find(), environment: environment)
}
