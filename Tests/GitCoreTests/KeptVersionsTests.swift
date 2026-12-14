import Foundation
import Testing
import GitCore
import RepoBuilder

private let recordedAt = 1_800_000_000

@Suite struct KeptVersionsTests {
    @Test func recordingLeavesTheIndexHEADTheBranchesTheFilesAndTheStatusUnchanged() async throws {
        let repo = try keptRepo()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a staged\n")
        try repo.stage("a.txt")
        try repo.write("a.txt", "a unstaged\n")
        try repo.write("b.txt", "b2\n")
        try repo.delete("gone.txt")
        try repo.write("new.txt", "new\n")
        try repo.branch("side")
        let client = try await open(repo)
        let index = repo.root.appendingPathComponent(".git/index")
        let before = try snapshot(repo, client)
        let indexBefore = try Data(contentsOf: index)

        let version = try await record(client, repo)

        #expect(version != nil)
        #expect(try Data(contentsOf: index) == indexBefore)
        #expect(try snapshot(repo, client) == before)
    }

    @Test func theVersionHoldsModifiedDeletedAndUntrackedFilesWithoutIgnoredOnes() async throws {
        let repo = try keptRepo()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a2\n")
        try repo.delete("gone.txt")
        try repo.write("docs/new.txt", "new\n")
        try repo.write("debug.log", "log\n")
        let client = try await open(repo)

        let version = try #require(try await record(client, repo))

        #expect(try await content(client, version, "a.txt") == "a2\n")
        #expect(try await content(client, version, "b.txt") == "b\n")
        #expect(try await content(client, version, "gone.txt") == nil)
        #expect(try await content(client, version, "docs/new.txt") == "new\n")
        #expect(try await content(client, version, "debug.log") == nil)
        #expect(version.base?.value == (try repo.revParse("HEAD")))
        #expect(version.changeCount == 3)
        #expect(version.tree == (try repo.revParse("\(version.hash.value)^{tree}")))
    }

    @Test func aLargeUntrackedFileIsLeftOutAndCountedWhileATrackedOneIsKept() async throws {
        let repo = try keptRepo()
        defer { try? repo.remove() }
        try repo.write("tracked.bin", "small\n")
        try repo.commit("Track")
        let large = Data(count: 51 << 20)
        try repo.write("tracked.bin", bytes: large)
        try repo.write("media/big.bin", bytes: large)
        try repo.write("new.txt", "new\n")
        let client = try await open(repo)

        let version = try #require(try await record(client, repo))

        #expect(version.leftOut == 1)
        #expect(try await entry(client, version, "media/big.bin") == nil)
        #expect(try await entry(client, version, "tracked.bin")?.hasSuffix(" \(51 << 20)\ttracked.bin\u{0}") == true)
        #expect(try await content(client, version, "new.txt") == "new\n")
        #expect(try await messageJSON(client, version)["leftOut"] as? Int == 1)
    }

    @Test func anUntrackedEmbeddedRepositoryIsRecordedAsAGitlink() async throws {
        let repo = try keptRepo()
        defer { try? repo.remove() }
        try repo.initRepository(in: "vendor")
        let vendor = repo.builder(forWorktree: repo.root.appendingPathComponent("vendor"))
        try vendor.write("lib.txt", "lib\n")
        let library = try vendor.commit("Start the library")
        let client = try await open(repo)

        let version = try #require(try await record(client, repo))

        #expect(try await entry(client, version, "vendor") == "160000 commit \(library) -\tvendor\u{0}")
    }

    @Test func anUntrackedEmbeddedRepositoryWithoutACommitIsLeftOutUncounted() async throws {
        let repo = try keptRepo()
        defer { try? repo.remove() }
        try repo.initRepository(in: "empty")
        try repo.write("empty/draft.txt", "draft\n")
        try repo.write("new.txt", "new\n")
        let client = try await open(repo)

        let version = try #require(try await record(client, repo))

        #expect(try await entry(client, version, "empty") == nil)
        #expect(try await content(client, version, "new.txt") == "new\n")
        #expect(version.leftOut == 0)
    }

    @Test func recordingRunsNoHook() async throws {
        let repo = try keptRepo()
        defer { try? repo.remove() }
        let marker = repo.directory.appendingPathComponent("hook-ran")
        for hook in ["post-index-change", "reference-transaction"] {
            try repo.write(".git/hooks/\(hook)", "#!/bin/sh\ntouch '\(marker.path)'\n")
            try repo.chmod(".git/hooks/\(hook)", 0o755)
        }
        try repo.write("new.txt", "new\n")
        let client = try await open(repo)

        _ = try #require(try await record(client, repo))
        #expect(!FileManager.default.fileExists(atPath: marker.path))

        try repo.stage("new.txt")
        #expect(FileManager.default.fileExists(atPath: marker.path))
    }

    @Test func aSecondRecordingWithoutAChangeRecordsNothing() async throws {
        let repo = try keptRepo()
        defer { try? repo.remove() }
        try repo.write("new.txt", "new\n")
        let client = try await open(repo)
        _ = try #require(try await record(client, repo))

        #expect(try await record(client, repo, at: recordedAt + 60) == nil)
    }

    @Test func aChangeAfterAVersionComparesWithThatVersion() async throws {
        let repo = try keptRepo()
        defer { try? repo.remove() }
        try repo.write("new.txt", "new\n")
        let client = try await open(repo)
        let first = try #require(try await record(client, repo))
        try repo.write("a.txt", "a2\n")

        let second = try #require(try await record(client, repo, at: recordedAt + 60))

        #expect(second.base == first.hash)
        #expect(try await messageJSON(client, second)["changes"] as? [[String]] == [["M", "a.txt"]])
        #expect(try repo.revParse("\(second.hash.value)^") == repo.revParse("HEAD"))
    }

    @Test func aChangeAfterANewCommitComparesWithHEAD() async throws {
        let repo = try keptRepo()
        defer { try? repo.remove() }
        try repo.write("new.txt", "new\n")
        let client = try await open(repo)
        _ = try #require(try await record(client, repo))
        let head = try repo.commit("Two")
        try repo.write("c.txt", "c\n")

        let version = try #require(try await record(client, repo, at: recordedAt + 60))

        #expect(version.base?.value == head)
        #expect(try await messageJSON(client, version)["changes"] as? [[String]] == [["A", "c.txt"]])
    }

    @Test func anUnbornHEADGivesAVersionWithoutAParentComparedWithTheEmptyTree() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        let client = try await open(repo)

        let version = try #require(try await record(client, repo))

        #expect(version.base == nil)
        #expect(throws: RepoBuilderError.self) { try repo.revParse("\(version.hash.value)^") }
        #expect(try await messageJSON(client, version)["changes"] as? [[String]] == [["A", "a.txt"]])
        #expect(try await record(client, repo, at: recordedAt + 60) == nil)
    }

    @Test func anUnbornRepositoryHoldingAVersionHasNoCommits() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        _ = try #require(try await record(try await open(repo), repo))

        #expect(try await open(repo).repo.hasCommits == false)
    }

    @Test func anExistingRefFailsTheRecordingWithoutMovingIt() async throws {
        let repo = try keptRepo()
        defer { try? repo.remove() }
        try repo.write("new.txt", "new\n")
        let client = try await open(repo)
        let first = try #require(try await record(client, repo, at: 1_000_000_000))
        // a newer version recorded elsewhere makes the next recording compare with HEAD again, as the first one did
        let head = try repo.revParse("HEAD")
        try repo.updateRef(KeptVersions.ref(of: RepoKey(root: repo.root.path), try CommitHash(head)).value, to: head)

        await #expect { try await record(client, repo, at: 1_000_000_000) } throws: { gitFailure($0, contains: first.ref.value) }
        #expect(try repo.revParse(first.ref.value) == first.hash.value)
    }

    @Test func theMessageRecordsTheFolderTheTriggerTheAgentAndTheChanges() async throws {
        let repo = try keptRepo()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a2\n")
        try repo.write("new.txt", "new\n")
        let client = try await open(repo)

        let version = try #require(try await record(client, repo, trigger: .turn, agent: "Claude"))

        let folder = RepoKey(root: repo.root.path).path, message = try await commit(client, version).message
        #expect(message == """
            Version kept by Heres

            {"heres":1,"folder":"\(folder)","trigger":"turn","agent":"Claude","changes":[["M","a.txt"],["A","new.txt"]],"more":0,"leftOut":0}

            """)
    }

    @Test func theVersionIsByHeresAtTheRecordingTimeWhateverTheRepositorysIdentity() async throws {
        let repo = try keptRepo()
        defer { try? repo.remove() }
        for key in ["user", "author", "committer"] {
            try repo.config("\(key).name", "Someone")
            try repo.config("\(key).email", "someone@example.com")
        }
        try repo.write("new.txt", "new\n")
        let client = try await open(repo)

        let version = try #require(try await record(client, repo))

        let fields = try await commit(client, version).fields
        #expect(Array(fields[2...7]) == ["Heres", "versions@heres.invalid", "\(recordedAt)", "Heres", "versions@heres.invalid", "\(recordedAt)"])
    }

    @Test func changesPastFiftyAreCountedNotListed() async throws {
        let repo = try keptRepo()
        defer { try? repo.remove() }
        for number in 1...53 { try repo.write(String(format: "new/%02d.txt", number), "\(number)\n") }
        let client = try await open(repo)

        let version = try #require(try await record(client, repo))
        let message = try await messageJSON(client, version)

        #expect((message["changes"] as? [[String]])?.map { $0[1] } == (1...50).map { String(format: "new/%02d.txt", $0) })
        #expect(message["more"] as? Int == 3)
        #expect(version.changeCount == 53)
    }

    @Test func changesWhosePathsWouldOverfillGitsInputAreCountedNotListed() async throws {
        let repo = try keptRepo()
        defer { try? repo.remove() }
        let long = String(repeating: "x", count: 240)
        for number in 1...50 { try repo.write(String(format: "new/%02d-\(long).txt", number), "\(number)\n") }
        let client = try await open(repo)

        let version = try #require(try await record(client, repo))
        let message = try await messageJSON(client, version)

        let listed = try #require(message["changes"] as? [[String]])
        #expect(listed.count < 50)
        #expect(listed.count + (message["more"] as? Int ?? 0) == 50)
    }

    @Test func noTemporaryIndexIsLeftBehindAfterARecording() async throws {
        let repo = try keptRepo()
        defer { try? repo.remove() }
        try repo.write("new.txt", "new\n")
        let client = try await open(repo)

        _ = try #require(try await record(client, repo))

        #expect(try FileManager.default.contentsOfDirectory(atPath: try temporaryFolder(repo).path).isEmpty)
    }

    @Test func noTemporaryIndexIsLeftBehindAfterAFailure() async throws {
        let repo = try keptRepo()
        defer { try? repo.remove() }
        try repo.write("secret.txt", "secret\n")
        try repo.chmod("secret.txt", 0)
        let client = try await open(repo)

        await #expect { try await record(client, repo) } throws: { gitFailure($0, contains: "secret.txt") }
        #expect(try FileManager.default.contentsOfDirectory(atPath: try temporaryFolder(repo).path).isEmpty)
    }

    @Test func aLinkedWorktreeRecordsFromItsOwnIndex() async throws {
        let repo = try keptRepo()
        defer { try? repo.remove() }
        let worktree = repo.builder(forWorktree: try repo.addWorktree(branch: "feature"))
        try worktree.write("notes/out.txt", "out\n")
        try worktree.commit("Add notes")
        try worktree.write(".gitignore", "*.log\nnotes/\n")
        try worktree.commit("Ignore notes")
        try worktree.write("notes/out.txt", "changed\n")
        let mainIndex = try Data(contentsOf: repo.root.appendingPathComponent(".git/index"))
        let client = try await open(worktree)

        let version = try #require(try await record(client, worktree))

        #expect(try await content(client, version, "notes/out.txt") == "changed\n")
        #expect(version.base?.value == (try worktree.revParse("HEAD")))
        #expect(version.ref.value.hasPrefix(KeptVersions.refPrefix + KeptVersions.folderID(RepoKey(root: worktree.root.path)) + "/"))
        #expect(try Data(contentsOf: repo.root.appendingPathComponent(".git/index")) == mainIndex)
    }

    @Test func aFolderIDIsTheFNV1aHashOfItsPath() {
        #expect(KeptVersions.folderID(RepoKey(root: "/Users/me/Website")) == "7e3872bc71392013")
        #expect(KeptVersions.folderID(RepoKey(root: "/Users/me/Website/")) == "7e3872bc71392013")
        #expect(KeptVersions.folderID(RepoKey(root: "/Users/me/Website 2")) != "7e3872bc71392013")
    }
}

private struct Snapshot: Equatable {
    let head: String, branch: String?, branches: [String], status: String, files: [String: String]
}

private func snapshot(_ repo: RepoBuilder, _ client: GitClient) throws -> Snapshot {
    var files: [String: String] = [:]
    for path in ["a.txt", "b.txt", "gone.txt", "new.txt"] {
        files[path] = try? String(contentsOf: repo.root.appendingPathComponent(path), encoding: .utf8)
    }
    return Snapshot(
        head: try repo.revParse("HEAD"), branch: try repo.checkedOutBranch(),
        branches: [try repo.revParse("refs/heads/main"), try repo.revParse("refs/heads/side")],
        status: try statusOutput(repo), files: files
    )
}

private func statusOutput(_ repo: RepoBuilder) throws -> String {
    let process = Process(), pipe = Pipe()
    process.executableURL = try GitLocator.find()
    process.arguments = ["status", "--porcelain=v2", "-z", "--untracked-files=all"]
    process.currentDirectoryURL = repo.root
    process.environment = ["HOME": repo.directory.path, "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_OPTIONAL_LOCKS": "0"]
    process.standardOutput = pipe
    try process.run()
    let output = String(decoding: try pipe.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
    process.waitUntilExit()
    return output
}

private func keptRepo() throws -> RepoBuilder {
    let repo = try RepoBuilder()
    do {
        try repo.write(".gitignore", "*.log\n")
        try repo.write("a.txt", "a\n")
        try repo.write("b.txt", "b\n")
        try repo.write("gone.txt", "gone\n")
        try repo.commit("One")
        return repo
    } catch {
        try? repo.remove()
        throw error
    }
}

private func record(
    _ client: GitClient, _ repo: RepoBuilder, trigger: VersionTrigger = .settled, agent: String? = nil, at seconds: Int = recordedAt
) async throws -> KeptVersion? {
    let at = Date(timeIntervalSince1970: TimeInterval(seconds))
    return try await client.recordVersion(VersionRequest(trigger: trigger, agent: agent, at: at, temporaryFolder: try temporaryFolder(repo)))
}

private func temporaryFolder(_ repo: RepoBuilder) throws -> URL {
    let folder = repo.directory.appendingPathComponent("temporary", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

private func content(_ client: GitClient, _ version: KeptVersion, _ path: String) async throws -> String? {
    let outputs = try await client.run(.content(at: version.hash, path: try RepoPath(path))).outputs
    guard outputs["entry"] != "" else { return nil }
    return String(decoding: try #require(Data(base64Encoded: outputs["content"] ?? "")), as: UTF8.self)
}

private func entry(_ client: GitClient, _ version: KeptVersion, _ path: String) async throws -> String? {
    let entries = try await client.run(.entries(at: version.hash, paths: [try RepoPath(path)])).outputs["entries"]
    return entries == "" ? nil : entries
}

private func commit(_ client: GitClient, _ version: KeptVersion) async throws -> (fields: [String], message: String) {
    let show = try #require(try await client.run(.commit(version.hash)).outputs["show"])
    let fields = show.split(separator: "\u{0}", maxSplits: 8, omittingEmptySubsequences: false).map(String.init)
    // the log ends each commit's format with a newline
    return (fields, String(fields[8].dropLast()))
}

private func messageJSON(_ client: GitClient, _ version: KeptVersion) async throws -> [String: Any] {
    let lines = try await commit(client, version).message.split(separator: "\n", omittingEmptySubsequences: false)
    #expect(lines[0] == "Version kept by Heres" && lines[1] == "")
    return try #require(try JSONSerialization.jsonObject(with: Data(lines[2].utf8)) as? [String: Any])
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
