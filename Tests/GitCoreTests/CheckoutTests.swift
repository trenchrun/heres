import Foundation
import Testing
import GitCore
import RepoBuilder

private let lines = "1\n2\n3\n4\n5\n6\n7\n8\n9\n"
private let featureLines = "1 feature\n2\n3\n4\n5\n6\n7\n8\n9\n"

@Suite struct CheckoutTests {
    @Test func aCleanSwitchChecksOutTheBranch() async throws {
        let repo = try repoWithFeature()
        defer { try? repo.remove() }
        let client = try await open(repo)

        let (result, asked) = try await switchBranch(client, try request(repo, to: local(repo, "feature")))

        #expect(result == SwitchResult(branch: try RefName("refs/heads/feature")))
        #expect(asked.isEmpty)
        #expect(try repo.checkedOutBranch() == "refs/heads/feature")
        #expect(try read(repo, "b.txt") == featureLines)
        #expect(try repo.stashList().isEmpty)
    }

    @Test func aChangeToAFileBothBranchesShareComesAlongWithoutAQuestion() async throws {
        let repo = try repoWithFeature()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a local\n")
        let client = try await open(repo)

        let (result, asked) = try await switchBranch(client, try request(repo, to: local(repo, "feature")))

        #expect(result == SwitchResult(branch: try RefName("refs/heads/feature")))
        #expect(asked.isEmpty)
        #expect(try repo.checkedOutBranch() == "refs/heads/feature")
        #expect(try read(repo, "a.txt") == "a local\n")
        #expect(try repo.stashList().isEmpty)
    }

    @Test func decliningBringChangesLeavesEverythingAsItWas() async throws {
        let repo = try repoWithFeature()
        defer { try? repo.remove() }
        try repo.write("b.txt", "1\n2\n3\n4\n5\n6\n7\n8\n9 local\n")
        let client = try await open(repo)

        let (result, asked) = try await switchBranch(client, try request(repo, to: local(repo, "feature")), answering: false)

        #expect(result == nil)
        guard case .bringChanges(let gitMessage) = try #require(asked.first) else { Issue.record("expected Bring Changes, got \(asked)"); return }
        #expect(asked.count == 1 && gitMessage.contains("would be overwritten"))
        #expect(try repo.checkedOutBranch() == "refs/heads/main")
        #expect(try read(repo, "b.txt") == "1\n2\n3\n4\n5\n6\n7\n8\n9 local\n")
        #expect(try repo.stashList().isEmpty)
    }

    @Test func bringChangesRestoresANonConflictingChangeWithItsStagedPartAndUntrackedFile() async throws {
        let repo = try repoWithFeature()
        defer { try? repo.remove() }
        try repo.write("b.txt", "1\n2\n3\n4\n5\n6\n7\n8\n9 local\n")
        try repo.write("a.txt", "a staged\n")
        try repo.stage("a.txt")
        let staged = try repo.revParse(":a.txt")
        try repo.write("new.txt", "new\n")
        let client = try await open(repo)

        let (result, _) = try await switchBranch(client, try request(repo, to: local(repo, "feature")))

        #expect(result == SwitchResult(branch: try RefName("refs/heads/feature"), stash: .restored))
        #expect(try repo.checkedOutBranch() == "refs/heads/feature")
        #expect(try read(repo, "b.txt") == "1 feature\n2\n3\n4\n5\n6\n7\n8\n9 local\n")
        #expect(try repo.revParse(":a.txt") == staged)
        #expect(try read(repo, "new.txt") == "new\n")
        #expect(throws: RepoBuilderError.self) { try repo.revParse(":new.txt") }
        #expect(try repo.stashList().isEmpty)
    }

    @Test func bringChangesOnAConflictingChangeLeavesConflictMarkersAndKeepsTheStash() async throws {
        let repo = try repoWithFeature()
        defer { try? repo.remove() }
        try repo.write("b.txt", "1 local\n2\n3\n4\n5\n6\n7\n8\n9\n")
        let client = try await open(repo)

        let (result, _) = try await switchBranch(client, try request(repo, to: local(repo, "feature")))

        guard case .kept(let name, _) = try #require(result?.stash) else { Issue.record("expected a kept stash, got \(String(describing: result))"); return }
        #expect(name == "stash@{0}")
        #expect(try repo.checkedOutBranch() == "refs/heads/feature")
        #expect(try read(repo, "b.txt").contains("<<<<<<<"))
        #expect(try repo.stashList() == ["On main: Heres: main → feature"])
    }

    @Test func anUntrackedFileTheTargetTracksLeavesTheTrackedChangesRestoredAndKeepsTheStash() async throws {
        let repo = try repoWithFeature()
        defer { try? repo.remove() }
        try repo.checkout("feature")
        try repo.write("new.txt", "tracked\n")
        try repo.commit("Track new")
        try repo.checkout("main")
        try repo.write("new.txt", "untracked\n")
        try repo.write("a.txt", "a local\n")
        let client = try await open(repo)

        let (result, _) = try await switchBranch(client, try request(repo, to: local(repo, "feature")))

        guard case .kept(let name, _) = try #require(result?.stash) else { Issue.record("expected a kept stash, got \(String(describing: result))"); return }
        #expect(name == "stash@{0}")
        #expect(try repo.checkedOutBranch() == "refs/heads/feature")
        #expect(try read(repo, "a.txt") == "a local\n")
        #expect(try read(repo, "new.txt") == "tracked\n")
        #expect(try repo.stashList() == ["On main: Heres: main → feature"])
    }

    @Test func aStashAnotherWorktreeMakesMeanwhileIsntAppliedOrDropped() async throws {
        let repo = try repoWithFeature()
        defer { try? repo.remove() }
        let other = repo.builder(forWorktree: try repo.addWorktree(branch: "other"))
        try other.write("other.txt", "other\n")
        try installHook(in: repo, """
            unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
            cd '\(other.root.path)' && git stash push --include-untracked --quiet --message=foreign
            """)
        try repo.write("b.txt", "1\n2\n3\n4\n5\n6\n7\n8\n9 local\n")
        let client = try await open(repo)

        let (result, _) = try await switchBranch(client, try request(repo, to: local(repo, "feature")))

        #expect(result == SwitchResult(branch: try RefName("refs/heads/feature"), stash: .restored))
        #expect(try read(repo, "b.txt") == "1 feature\n2\n3\n4\n5\n6\n7\n8\n9 local\n")
        #expect(!FileManager.default.fileExists(atPath: repo.root.appendingPathComponent("other.txt").path))
        #expect(try repo.stashList() == ["On other: foreign"])
    }

    @Test func aBlockedSwitchWithNothingToStashThrowsGitsRefusal() async throws {
        let repo = try repoWithFeature()
        defer { try? repo.remove() }
        try repo.assumeUnchanged("b.txt")
        try repo.write("b.txt", "1\n2\n3\n4\n5\n6\n7\n8\n9 hidden\n")
        let client = try await open(repo)

        await #expect { try await switchBranch(client, try request(repo, to: local(repo, "feature"))) } throws: {
            gitFailure($0, contains: "would be overwritten")
        }
        #expect(try repo.checkedOutBranch() == "refs/heads/main")
        #expect(try read(repo, "b.txt") == "1\n2\n3\n4\n5\n6\n7\n8\n9 hidden\n")
        #expect(try repo.stashList().isEmpty)
    }

    @Test func aBranchCheckedOutInAnotherWorktreeThrowsGitsMessageAndStashesNothing() async throws {
        let repo = try repoWithFeature()
        defer { try? repo.remove() }
        _ = try repo.addWorktree(branch: "side")
        try repo.write("a.txt", "a local\n")
        let client = try await open(repo)

        await #expect { try await switchBranch(client, try request(repo, to: local(repo, "side"))) } throws: { gitFailure($0, contains: "side") }
        #expect(try repo.checkedOutBranch() == "refs/heads/main")
        #expect(try read(repo, "a.txt") == "a local\n")
        #expect(try repo.stashList().isEmpty)
    }

    @Test func aMergeInProgressThrowsGitsMessageAndStashesNothing() async throws {
        let repo = try repoWithFeature()
        defer { try? repo.remove() }
        try repo.branch("other")
        try repo.write("b.txt", "1 main\n2\n3\n4\n5\n6\n7\n8\n9\n")
        try repo.commit("Main work")
        _ = try? repo.merge(["feature"], message: "Merge feature")
        let merging = try repo.revParse("MERGE_HEAD")
        let client = try await open(repo)

        await #expect { try await switchBranch(client, try request(repo, to: local(repo, "other"))) } throws: { gitFailure($0, contains: "merg") }
        #expect(try repo.checkedOutBranch() == "refs/heads/main")
        #expect(try repo.revParse("MERGE_HEAD") == merging)
        #expect(try repo.stashList().isEmpty)
    }

    @Test func aFailingPostCheckoutHookGivesItsMessageAndTheSwitchStands() async throws {
        let repo = try repoWithFeature()
        defer { try? repo.remove() }
        try installHook(in: repo, "echo 'hook failed' >&2\nexit 3")
        let client = try await open(repo)

        let (result, _) = try await switchBranch(client, try request(repo, to: local(repo, "feature")))

        #expect(result?.branch == (try RefName("refs/heads/feature")))
        #expect(result?.hookError?.contains("hook failed") == true)
        #expect(try repo.checkedOutBranch() == "refs/heads/feature")
    }

    @Test func aRemoteBranchCreatesALocalBranchTrackingIt() async throws {
        try await withClone { _, clone, client in
            let (result, _) = try await switchBranch(client, try request(clone, to: remote(clone, "origin/old")))

            #expect(result == SwitchResult(branch: try RefName("refs/heads/old")))
            #expect(try clone.checkedOutBranch() == "refs/heads/old")
            #expect(try clone.configValue("branch.old.remote") == "origin")
            #expect(try clone.configValue("branch.old.merge") == "refs/heads/old")
        }
    }

    @Test func aRemoteBranchWhoseNameATakenLocalBranchHasIsRefused() async throws {
        try await withClone { _, clone, client in
            try clone.branch("old")

            await #expect(throws: failure("A local branch old already exists.")) {
                try await switchBranch(client, try request(clone, to: remote(clone, "origin/old")))
            }
            #expect(try clone.checkedOutBranch() == "refs/heads/main")
        }
    }

    @Test func aRemoteBranchResolvesByTheLongestRemoteThatPrefixesIt() async throws {
        try await withClone { source, clone, client in
            try clone.config("remote.team.url", source.root.path)
            try clone.config("remote.team/a.url", source.root.path)
            try clone.config("remote.team/a.fetch", "+refs/heads/*:refs/remotes/team/a/*")
            try clone.updateRef("refs/remotes/team/a/x", to: "HEAD")

            let (result, _) = try await switchBranch(client, try request(clone, to: remote(clone, "team/a/x")))

            #expect(result == SwitchResult(branch: try RefName("refs/heads/x")))
            #expect(try clone.configValue("branch.x.remote") == "team/a")
            #expect(try clone.configValue("branch.x.merge") == "refs/heads/x")
        }
    }

    @Test func aDetachedHEADWithCommitsOnlyItHoldsAsksToLeaveThemAndDecliningCancels() async throws {
        let repo = try detachedRepoWithTwoCommits()
        defer { try? repo.remove() }
        let head = try repo.revParse("HEAD")
        let client = try await open(repo)

        let (result, asked) = try await switchBranch(client, try request(repo, to: local(repo, "feature")), answering: false)

        #expect(result == nil)
        #expect(asked == [.leaveCommits(count: 2)])
        #expect(try repo.checkedOutBranch() == nil)
        #expect(try repo.revParse("HEAD") == head)
    }

    @Test func aNewBranchAtADetachedHEADsCommitDoesntAsk() async throws {
        let repo = try detachedRepoWithTwoCommits()
        defer { try? repo.remove() }
        let head = try repo.revParse("HEAD")
        let client = try await open(repo)

        let target = SwitchTarget.create(try RefName("refs/heads/rescue"), start: try CommitHash(head))
        let (result, asked) = try await switchBranch(client, try request(repo, to: target))

        #expect(result == SwitchResult(branch: try RefName("refs/heads/rescue")))
        #expect(asked.isEmpty)
        #expect(try repo.checkedOutBranch() == "refs/heads/rescue")
        #expect(try repo.revParse("rescue") == head)
    }

    @Test func switchAndPullFastForwardsTheTarget() async throws {
        try await withClone { source, clone, client in
            try clone.branch("side")
            try clone.checkout("side")
            try source.write("src/a.txt", "a2\n")
            let head = try source.commit("Source one")

            let (result, _) = try await switchBranch(client, try request(clone, to: local(clone, "main"), pull: true))

            #expect(result == SwitchResult(branch: try RefName("refs/heads/main")))
            #expect(try clone.checkedOutBranch() == "refs/heads/main")
            #expect(try clone.revParse("HEAD") == head)
        }
    }

    @Test func switchAndPullOnADivergedTargetGivesThePullErrorAndStaysSwitched() async throws {
        try await withClone { source, clone, client in
            try clone.branch("side")
            try clone.write("local.txt", "local\n")
            let localCommit = try clone.commit("Local")
            try clone.checkout("side")
            try source.write("src/a.txt", "a2\n")
            try source.commit("Source one")

            let (result, _) = try await switchBranch(client, try request(clone, to: local(clone, "main"), pull: true))

            #expect(result?.pullError?.contains("Not possible to fast-forward") == true)
            #expect(try clone.checkedOutBranch() == "refs/heads/main")
            #expect(try clone.revParse("HEAD") == localCommit)
        }
    }

    @Test func switchAndPullWithBringChangesPullsBeforeRestoring() async throws {
        try await withClone { source, clone, client in
            try identify(clone)
            try source.write("lines.txt", lines)
            try source.commit("Add lines")
            try await client.perform(.pull)
            try clone.branch("side")
            try clone.checkout("side")
            try clone.write("lines.txt", "1 side\n2\n3\n4\n5\n6\n7\n8\n9\n")
            try clone.commit("Side work")
            try clone.write("lines.txt", "1 side\n2\n3\n4\n5\n6\n7\n8\n9 local\n")
            try source.write("lines.txt", "1\n2\n3\n4\n5 remote\n6\n7\n8\n9\n")
            let head = try source.commit("Remote work")

            let (result, _) = try await switchBranch(client, try request(clone, to: local(clone, "main"), pull: true))

            #expect(result == SwitchResult(branch: try RefName("refs/heads/main"), stash: .restored))
            #expect(try clone.revParse("HEAD") == head)
            #expect(try read(clone, "lines.txt") == "1\n2\n3\n4\n5 remote\n6\n7\n8\n9 local\n")
            #expect(try clone.stashList().isEmpty)
        }
    }

    @Test func anAgentSessionIsAskedAboutAndDecliningCancelsBeforeAnyWrite() async throws {
        let repo = try repoWithFeature()
        defer { try? repo.remove() }
        try repo.write("b.txt", "1\n2\n3\n4\n5\n6\n7\n8\n9 local\n")
        let client = try await open(repo)

        let (result, asked) = try await switchBranch(client, try request(repo, to: local(repo, "feature"), agentSession: true), answering: false)

        #expect(result == nil)
        #expect(asked == [.agentSession])
        #expect(try repo.checkedOutBranch() == "refs/heads/main")
        #expect(try read(repo, "b.txt") == "1\n2\n3\n4\n5\n6\n7\n8\n9 local\n")
        #expect(try repo.stashList().isEmpty)
    }

    @Test func aMovedHEADIsRefusedBeforeAnyWrite() async throws {
        let repo = try repoWithFeature()
        defer { try? repo.remove() }
        let shown = try request(repo, to: local(repo, "feature"))
        try repo.write("a.txt", "a2\n")
        let moved = try repo.commit("Main work")
        let client = try await open(repo)

        await #expect(throws: failure("HEAD moved since the page read it.")) { try await switchBranch(client, shown) }
        #expect(try repo.checkedOutBranch() == "refs/heads/main")
        #expect(try repo.revParse("HEAD") == moved)
    }

    @Test func aMovedTipIsRefusedBeforeAnyWrite() async throws {
        let repo = try repoWithFeature()
        defer { try? repo.remove() }
        let shown = try request(repo, to: local(repo, "feature"))
        try repo.updateRef("refs/heads/feature", to: "main")
        let client = try await open(repo)

        await #expect(throws: failure("feature moved since the page read it.")) { try await switchBranch(client, shown) }
        #expect(try repo.checkedOutBranch() == "refs/heads/main")
    }

    @Test func createBranchCreatesTheBranchWithoutSwitchingOrTracking() async throws {
        let repo = try repoWithFeature()
        defer { try? repo.remove() }
        let start = try repo.revParse("feature")
        let client = try await open(repo)

        try await client.createBranch(try RefName("refs/heads/topic"), at: try CommitHash(start))

        #expect(try repo.revParse("topic") == start)
        #expect(try repo.checkedOutBranch() == "refs/heads/main")
        #expect(try repo.configValue("branch.topic.merge") == nil)
    }

    @Test func createBranchRefusesATakenName() async throws {
        let repo = try repoWithFeature()
        defer { try? repo.remove() }
        let client = try await open(repo)

        await #expect(throws: failure("A branch named feature already exists.")) {
            try await client.createBranch(try RefName("refs/heads/feature"), at: try CommitHash(repo.revParse("main")))
        }
    }

    @Test func aNewBranchAtAnotherStartBlockedByLocalChangesGoesThroughBringChanges() async throws {
        let repo = try repoWithFeature()
        defer { try? repo.remove() }
        try repo.write("b.txt", "1\n2\n3\n4\n5\n6\n7\n8\n9 local\n")
        let client = try await open(repo)

        let target = SwitchTarget.create(try RefName("refs/heads/topic"), start: try CommitHash(repo.revParse("feature")))
        let (result, asked) = try await switchBranch(client, try request(repo, to: target))

        #expect(result == SwitchResult(branch: try RefName("refs/heads/topic"), stash: .restored))
        #expect(asked.count == 1)
        #expect(try repo.checkedOutBranch() == "refs/heads/topic")
        #expect(try read(repo, "b.txt") == "1 feature\n2\n3\n4\n5\n6\n7\n8\n9 local\n")
        #expect(try repo.configValue("branch.topic.merge") == nil)
        #expect(try repo.stashList().isEmpty)
    }
}

private actor Answers {
    private let answer: Bool
    private(set) var asked: [SwitchQuestion] = []

    init(_ answer: Bool) {
        self.answer = answer
    }

    func ask(_ question: SwitchQuestion) -> Bool {
        asked.append(question)
        return answer
    }
}

private func switchBranch(
    _ client: GitClient, _ request: SwitchRequest, answering answer: Bool = true
) async throws -> (result: SwitchResult?, asked: [SwitchQuestion]) {
    let answers = Answers(answer)
    let result = try await client.switchBranch(request) { await answers.ask($0) }
    return (result, await answers.asked)
}

private func request(_ repo: RepoBuilder, to target: SwitchTarget, pull: Bool = false, agentSession: Bool = false) throws -> SwitchRequest {
    let head = ShownHead(branch: try repo.checkedOutBranch().map { try RefName($0) }, commit: try CommitHash(repo.revParse("HEAD")))
    return SwitchRequest(head: head, target: target, pull: pull, agentSession: agentSession)
}

private func local(_ repo: RepoBuilder, _ name: String) throws -> SwitchTarget {
    .branch(try RefName("refs/heads/" + name), tip: try CommitHash(repo.revParse("refs/heads/" + name)))
}

private func remote(_ repo: RepoBuilder, _ name: String) throws -> SwitchTarget {
    .remote(try RefName("refs/remotes/" + name), tip: try CommitHash(repo.revParse("refs/remotes/" + name)))
}

private func repoWithFeature() throws -> RepoBuilder {
    let repo = try RepoBuilder()
    try identify(repo)
    try repo.write("a.txt", "a\n")
    try repo.write("b.txt", lines)
    try repo.commit("Initial commit")
    try repo.branch("feature")
    try repo.checkout("feature")
    try repo.write("b.txt", featureLines)
    try repo.commit("Feature work")
    try repo.checkout("main")
    return repo
}

private func detachedRepoWithTwoCommits() throws -> RepoBuilder {
    let repo = try repoWithFeature()
    try repo.checkout(repo.revParse("HEAD"))
    try repo.write("c.txt", "c\n")
    try repo.commit("Detached one")
    try repo.write("c.txt", "c2\n")
    try repo.commit("Detached two")
    return repo
}

// the client's git reads no global config, so the stash's commits need the repo's own identity
private func identify(_ repo: RepoBuilder) throws {
    try repo.config("user.name", "Test Stasher")
    try repo.config("user.email", "stasher@example.com")
}

private func installHook(in repo: RepoBuilder, _ body: String) throws {
    try repo.write(".git/hooks/post-checkout", "#!/bin/sh\n" + body + "\n")
    try repo.chmod(".git/hooks/post-checkout", 0o755)
}

private func read(_ repo: RepoBuilder, _ path: String) throws -> String {
    try String(contentsOf: repo.root.appendingPathComponent(path), encoding: .utf8)
}

private func failure(_ message: String) -> GitError {
    .failed(exitCode: 0, stderr: message)
}

private func gitFailure(_ error: any Error, contains text: String) -> Bool {
    guard case GitError.failed(exitCode: let code, stderr: let stderr) = error else { return false }
    return code != 0 && stderr.contains(text)
}

private func open(_ repo: RepoBuilder) async throws -> GitClient {
    try await GitClient.open(repo.root, runner: makeRunner(home: repo.directory))
}

private func makeRunner(home: URL) throws -> GitRunner {
    let environment = ProcessInfo.processInfo.environment.merging(["HOME": home.path, "XDG_CONFIG_HOME": home.path]) { $1 }
    return GitRunner(git: try GitLocator.find(), environment: environment)
}
