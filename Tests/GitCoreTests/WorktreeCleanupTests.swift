import Foundation
import Testing
import GitCore
import RepoBuilder

@Suite struct WorktreeCleanupTests {
    @Test func removingACleanLinkedWorktreeDeletesItsFolderWithItsIgnoredFilesAndKeepsItsBranch() async throws {
        let repo = try repoWithIgnoredEnv()
        defer { try? repo.remove() }
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try side.write(".env", "SECRET=1\n")
        let client = try await open(repo)

        try await client.removeWorktree(try await target(client, "side"))

        #expect(!FileManager.default.fileExists(atPath: side.root.path))
        #expect(try await listed(client, "side") == nil)
        #expect(try await client.resolveCommit(Revision("refs/heads/side")) != nil)
    }

    @Test func removingAWorktreeWhoseFolderIsGoneRemovesItsRecord() async throws {
        let repo = try committedRepo()
        defer { try? repo.remove() }
        let folder = try repo.addWorktree(branch: "side")
        try FileManager.default.removeItem(at: folder)
        let client = try await open(repo)

        try await client.removeWorktree(try await target(client, "side"))

        #expect(try await listed(client, "side") == nil)
    }

    @Test func anUnlistedPathIsRefused() async throws {
        let repo = try committedRepo()
        defer { try? repo.remove() }
        let client = try await open(repo)
        let path = repo.directory.appendingPathComponent("elsewhere").path

        await #expect(throws: failure("\(path) isn't a worktree of this repository anymore.")) {
            try await client.removeWorktree(WorktreeTarget(path: path, head: nil))
        }
    }

    @Test func theMainWorktreeIsRefused() async throws {
        let repo = try committedRepo()
        defer { try? repo.remove() }
        let side = try repo.addWorktree(branch: "side")
        let client = try await GitClient.open(side, runner: makeRunner(home: repo.directory))
        let main = try #require(try await client.worktrees().first)

        await #expect(throws: failure("The main worktree can't be removed.")) {
            try await client.removeWorktree(WorktreeTarget(path: main.root, head: main.head))
        }
        #expect(FileManager.default.fileExists(atPath: repo.root.appendingPathComponent("a.txt").path))
    }

    @Test func theClientsOwnWorktreeIsRefused() async throws {
        let repo = try committedRepo()
        defer { try? repo.remove() }
        let side = try repo.addWorktree(branch: "side")
        let client = try await GitClient.open(side, runner: makeRunner(home: repo.directory))

        await #expect(throws: failure("The worktree this page shows can't be removed from it.")) {
            try await client.removeWorktree(try await target(client, "side"))
        }
        #expect(try await listed(client, "side") != nil)
    }

    @Test(arguments: [(nil, "side is locked."), ("on a USB drive", "side is locked: on a USB drive.")] as [(String?, String)])
    func aLockedWorktreeIsRefused(reason: String?, message: String) async throws {
        let repo = try committedRepo()
        defer { try? repo.remove() }
        let side = try repo.addWorktree(branch: "side")
        try repo.lockWorktree(side, reason: reason)
        let client = try await open(repo)

        await #expect(throws: failure(message)) { try await client.removeWorktree(try await target(client, "side")) }
        #expect(FileManager.default.fileExists(atPath: side.path))
    }

    @Test func aWorktreeWhoseHEADMovedIsRefused() async throws {
        let repo = try committedRepo()
        defer { try? repo.remove() }
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        let client = try await open(repo)
        let shown = try await target(client, "side")
        try side.write("b.txt", "b\n")
        try side.commit("Side work")

        await #expect(throws: failure("side's HEAD moved since the list was read.")) { try await client.removeWorktree(shown) }
        #expect(FileManager.default.fileExists(atPath: side.root.path))
    }

    @Test func gitsRefusalOfAWorktreeWithAnUntrackedFileReachesTheErrorAndKeepsTheFolder() async throws {
        let repo = try committedRepo()
        defer { try? repo.remove() }
        let side = repo.builder(forWorktree: try repo.addWorktree(branch: "side"))
        try side.write("new.txt", "new\n")
        let client = try await open(repo)

        let error = await #expect(throws: GitError.self) { try await client.removeWorktree(try await target(client, "side")) }

        guard case .failed(_, let stderr) = error else { Issue.record("expected git's failure, got \(String(describing: error))"); return }
        #expect(stderr.contains("untracked"))
        #expect(FileManager.default.fileExists(atPath: side.root.appendingPathComponent("new.txt").path))
    }

    @Test func aLinkedWorktreesClientRemovesAnotherLinkedWorktree() async throws {
        let repo = try committedRepo()
        defer { try? repo.remove() }
        let first = try repo.addWorktree(branch: "first")
        let second = try repo.addWorktree(branch: "second")
        let client = try await GitClient.open(first, runner: makeRunner(home: repo.directory))

        try await client.removeWorktree(try await target(client, "second"))

        #expect(!FileManager.default.fileExists(atPath: second.path))
    }

    @Test func deletingABranchDeletesItsConfig() async throws {
        let repo = try committedRepo()
        defer { try? repo.remove() }
        try repo.branch("feature")
        try repo.config("branch.feature.description", "Feature work")
        let client = try await open(repo)

        try await client.deleteBranch(try await branchTarget(client, "feature"))

        #expect(try await client.resolveCommit(Revision("refs/heads/feature")) == nil)
        #expect(try repo.configValue("branch.feature.description") == nil)
    }

    @Test func aMissingBranchIsRefused() async throws {
        let repo = try committedRepo()
        defer { try? repo.remove() }
        let client = try await open(repo)

        await #expect(throws: failure("gone no longer exists.")) {
            try await client.deleteBranch(BranchTarget(name: RefName("refs/heads/gone"), tip: CommitHash(repo.revParse("HEAD"))))
        }
    }

    @Test func aBranchThatMovedIsRefused() async throws {
        let repo = try committedRepo()
        defer { try? repo.remove() }
        try repo.branch("feature")
        let client = try await open(repo)
        let shown = try await branchTarget(client, "feature")
        try repo.checkout("feature")
        try repo.write("b.txt", "b\n")
        let moved = try repo.commit("Feature work")
        try repo.checkout("main")

        await #expect(throws: failure("feature moved to \(moved.prefix(7)) since the list was read.")) { try await client.deleteBranch(shown) }
        #expect(try await client.resolveCommit(Revision("refs/heads/feature")) != nil)
    }

    @Test func gitsRefusalOfABranchCheckedOutInAWorktreeReachesTheError() async throws {
        let repo = try committedRepo()
        defer { try? repo.remove() }
        _ = try repo.addWorktree(branch: "side")
        let client = try await open(repo)

        let error = await #expect(throws: GitError.self) { try await client.deleteBranch(try await branchTarget(client, "side")) }

        guard case .failed(_, let stderr) = error else { Issue.record("expected git's failure, got \(String(describing: error))"); return }
        #expect(stderr.lowercased().contains("cannot delete branch 'side'"))
        #expect(try await client.resolveCommit(Revision("refs/heads/side")) != nil)
    }

    @Test func cleanUpDeletesABranchCheckedOutInAWorktreeTheSameRunRemoves() async throws {
        let repo = try committedRepo()
        defer { try? repo.remove() }
        _ = try repo.addWorktree(branch: "side")
        let client = try await open(repo)
        let request = CleanupRequest(worktrees: [try await target(client, "side")], branches: [try await branchTarget(client, "side")])

        let result = await client.cleanUp(request)

        #expect(result == CleanupResult(worktrees: [nil], branches: [nil]))
        #expect(try await client.resolveCommit(Revision("refs/heads/side")) == nil)
    }

    @Test func aFailedItemDoesntStopTheNext() async throws {
        let repo = try committedRepo()
        defer { try? repo.remove() }
        let side = try repo.addWorktree(branch: "side")
        try repo.branch("feature")
        let client = try await open(repo)
        let unlisted = repo.directory.appendingPathComponent("elsewhere").path
        let tip = try CommitHash(repo.revParse("HEAD"))
        let request = try CleanupRequest(
            worktrees: [WorktreeTarget(path: unlisted, head: nil), try await target(client, "side")],
            branches: [BranchTarget(name: RefName("refs/heads/gone"), tip: tip), try await branchTarget(client, "feature")]
        )

        let result = await client.cleanUp(request)

        #expect(result == CleanupResult(
            worktrees: ["\(unlisted) isn't a worktree of this repository anymore.", nil], branches: ["gone no longer exists.", nil]
        ))
        #expect(!FileManager.default.fileExists(atPath: side.path))
        #expect(try await client.resolveCommit(Revision("refs/heads/feature")) == nil)
    }

    @Test func resultsComeInTheRequestsOrder() async throws {
        let repo = try committedRepo()
        defer { try? repo.remove() }
        let initial = try CommitHash(repo.revParse("HEAD"))
        try repo.branch("first")
        try repo.branch("moved")
        try repo.write("b.txt", "b\n")
        let second = try repo.commit("Second commit")
        try repo.updateRef("refs/heads/moved", to: second)
        let client = try await open(repo)
        let request = try CleanupRequest(worktrees: [], branches: [
            BranchTarget(name: RefName("refs/heads/first"), tip: initial),
            BranchTarget(name: RefName("refs/heads/gone"), tip: initial),
            BranchTarget(name: RefName("refs/heads/moved"), tip: initial),
        ])

        let result = await client.cleanUp(request)

        #expect(result == CleanupResult(worktrees: [], branches: [
            nil, "gone no longer exists.", "moved moved to \(second.prefix(7)) since the list was read.",
        ]))
    }
}

private func committedRepo() throws -> RepoBuilder {
    let repo = try RepoBuilder()
    try repo.write("a.txt", "a\n")
    try repo.commit("Initial commit")
    return repo
}

private func repoWithIgnoredEnv() throws -> RepoBuilder {
    let repo = try RepoBuilder()
    try repo.write(".gitignore", ".env\n")
    try repo.commit("Initial commit")
    return repo
}

private func failure(_ message: String) -> GitError {
    .failed(exitCode: 0, stderr: message)
}

private func listed(_ client: GitClient, _ folder: String) async throws -> Worktree? {
    try await client.worktrees().first { URL(fileURLWithPath: $0.root).lastPathComponent == folder }
}

private func target(_ client: GitClient, _ folder: String) async throws -> WorktreeTarget {
    let worktree = try #require(try await listed(client, folder))
    return WorktreeTarget(path: worktree.root, head: worktree.head)
}

private func branchTarget(_ client: GitClient, _ name: String) async throws -> BranchTarget {
    let ref = try RefName("refs/heads/" + name)
    return try BranchTarget(name: ref, tip: #require(try await client.resolveCommit(Revision(ref.value))))
}

private func open(_ repo: RepoBuilder) async throws -> GitClient {
    try await GitClient.open(repo.root, runner: makeRunner(home: repo.directory))
}

private func makeRunner(home: URL) throws -> GitRunner {
    let environment = ProcessInfo.processInfo.environment.merging(["HOME": home.path, "XDG_CONFIG_HOME": home.path]) { $1 }
    return GitRunner(git: try GitLocator.find(), environment: environment)
}
