import Foundation
import Testing
import GitCore
import RepoBuilder

@Suite struct GitRemoteTests {
    @Test func refsReportMainsUpstreamAndTheRemote() async throws {
        try await withClone { _, _, client in
            let outputs = try await client.run(.refs).outputs

            #expect(outputs["upstreams"] == "refs/heads/main\u{0}refs/remotes/origin/main\n")
            #expect(outputs["remotes"] == "origin\n")
        }
    }

    @Test func aheadBehindCountsTheCommitsOnEachSide() async throws {
        try await withClone { source, clone, client in
            let upstream = try RefName("refs/remotes/origin/main")
            try source.write("src/a.txt", "a2\n")
            try source.commit("Source one")
            try source.write("src/a.txt", "a3\n")
            try source.commit("Source two")
            try await client.perform(.fetch)

            #expect(try await client.run(.aheadBehind(upstream)).outputs == ["counts": "0\t2\n"])

            try clone.write("local.txt", "local\n")
            try clone.commit("Local")

            #expect(try await client.run(.aheadBehind(upstream)).outputs == ["counts": "1\t2\n"])
        }
    }

    @Test func fetchBringsInNewBranchesAndTagsAndPrunesDeletedBranches() async throws {
        try await withClone { source, clone, client in
            try source.deleteBranch("old")
            try source.write("src/a.txt", "a2\n")
            try source.commit("Source one")
            try source.branch("topic")
            try source.tag("v1.0")

            try await client.perform(.fetch)

            let refs = try await client.run(.refs).outputs["forEachRef"] ?? ""
            #expect(refs.contains("\u{0}refs/remotes/origin/topic\u{0}"))
            #expect(refs.contains("\u{0}refs/tags/v1.0\u{0}"))
            #expect(!refs.contains("\u{0}refs/remotes/origin/old\u{0}"))
            #expect(!FileManager.default.fileExists(atPath: clone.root.appendingPathComponent(".git/FETCH_HEAD").path))
        }
    }

    @Test func fetchWithAnUnreachableRemoteThrowsAndStillUpdatesOrigin() async throws {
        try await withClone { source, clone, client in
            try addUnreachableRemote(to: clone)
            try source.write("src/a.txt", "a2\n")
            let head = try source.commit("Source one")

            await #expect { try await client.perform(.fetch) } throws: { failure($0, contains: "missing.git") }
            #expect(try clone.revParse("refs/remotes/origin/main") == head)
        }
    }

    @Test func pullFastForwardsMainAndKeepsAStagedChangeToAnotherFile() async throws {
        try await withClone { source, clone, client in
            try source.write("src/a.txt", "a2\n")
            try source.commit("Source one")
            try source.write("src/a.txt", "a3\n")
            let head = try source.commit("Source two")
            try clone.write("src/b.txt", "b staged\n")
            try clone.stage("src/b.txt")
            let staged = try clone.revParse(":src/b.txt")

            try await client.perform(.pull)

            #expect(try clone.revParse("HEAD") == head)
            #expect(try String(contentsOf: clone.root.appendingPathComponent("src/a.txt"), encoding: .utf8) == "a3\n")
            #expect(try clone.revParse(":src/b.txt") == staged)
            #expect(try String(contentsOf: clone.root.appendingPathComponent("src/b.txt"), encoding: .utf8) == "b staged\n")
        }
    }

    @Test func pullWithALocalChangeToAFileTheCommitsChangeThrowsAndKeepsIt() async throws {
        try await withClone { source, clone, client in
            try source.write("src/a.txt", "a2\n")
            try source.commit("Source one")
            try clone.write("src/a.txt", "a local\n")
            let head = try clone.revParse("HEAD")

            await #expect { try await client.perform(.pull) } throws: { failure($0, contains: "would be overwritten") }
            #expect(try clone.revParse("HEAD") == head)
            #expect(try String(contentsOf: clone.root.appendingPathComponent("src/a.txt"), encoding: .utf8) == "a local\n")
        }
    }

    @Test func pullIgnoresMergeAutoStash() async throws {
        try await withClone { source, clone, client in
            try clone.config("merge.autoStash", "true")
            try source.write("src/a.txt", "a2\n")
            try source.commit("Source one")
            try clone.write("src/a.txt", "a local\n")

            await #expect { try await client.perform(.pull) } throws: { failure($0, contains: "would be overwritten") }
            #expect(throws: RepoBuilderError.self) { try clone.revParse("refs/stash") }
        }
    }

    @Test func pullOnADivergedBranchThrowsAndLeavesHEAD() async throws {
        try await withClone { source, clone, client in
            try source.write("src/a.txt", "a2\n")
            try source.commit("Source one")
            try clone.write("local.txt", "local\n")
            let head = try clone.commit("Local")

            await #expect { try await client.perform(.pull) } throws: { failure($0, contains: "Not possible to fast-forward") }
            #expect(try clone.revParse("HEAD") == head)
        }
    }

    @Test func pullOnABranchWithoutAnUpstreamThrows() async throws {
        try await withClone { _, clone, client in
            try clone.branch("topic")
            try clone.checkout("topic")

            await #expect { try await client.perform(.pull) } throws: { failure($0, contains: "no upstream") }
        }
    }

    @Test func pullFetchesOnlyTheBranchsRemote() async throws {
        try await withClone { source, clone, client in
            try addUnreachableRemote(to: clone)
            try source.write("src/a.txt", "a2\n")
            let head = try source.commit("Source one")

            try await client.perform(.pull)

            #expect(try clone.revParse("HEAD") == head)
        }
    }

    @Test func readRequestsLeaveTheGitDirUnchanged() async throws {
        try await withClone { _, clone, _ in
            let head = try CommitHash(clone.revParse("HEAD")), parent = try CommitHash(clone.revParse("HEAD~1"))
            let readme = try CommitHash(clone.revParse("HEAD:README.md")), upstream = try RefName("refs/remotes/origin/main")
            let requests: [GitRequest] = [
                .refs, .log(.all), .log(.head), .log(.ref(upstream)), .commit(head), .changes(head, .commit(parent)),
                .fileDiff(commit: head, parent: .commit(parent), path: try RepoPath("src/b.txt"), oldPath: nil), .blobs([readme]),
                .aheadBehind(upstream),
            ]
            let gitDir = clone.root.appendingPathComponent(".git")
            let before = try snapshot(gitDir)

            let client = try await GitClient.open(clone.root, runner: makeRunner(home: clone.directory))
            for request in requests { _ = try await client.run(request) }
            _ = try await client.resolveCommit(Revision("HEAD"))

            #expect(try snapshot(gitDir) == before)
        }
    }
}

private func withClone(_ body: (RepoBuilder, RepoBuilder, GitClient) async throws -> Void) async throws {
    let source = try RepoBuilder()
    defer { try? source.remove() }
    try source.write("README.md", "# Remote\n")
    try source.write("src/a.txt", "a\n")
    try source.commit("Initial commit")
    try source.write("src/b.txt", "b\n")
    try source.commit("Add b")
    try source.branch("old")
    let clone = try RepoBuilder(cloning: source)
    defer { try? clone.remove() }
    try await body(source, clone, try await GitClient.open(clone.root, runner: makeRunner(home: clone.directory)))
}

private func addUnreachableRemote(to clone: RepoBuilder) throws {
    try clone.config("remote.broken.url", clone.directory.appendingPathComponent("missing.git").path)
    try clone.config("remote.broken.fetch", "+refs/heads/*:refs/remotes/broken/*")
}

private func failure(_ error: any Error, contains text: String) -> Bool {
    guard case GitError.failed(exitCode: let code, stderr: let stderr) = error else { return false }
    return code != 0 && stderr.contains(text)
}

private struct Entry: Equatable {
    let size: Int?, modified: Date?
}

private func snapshot(_ directory: URL) throws -> [String: Entry] {
    let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
    var entries: [String: Entry] = [:]
    let items = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: keys)?.compactMap { $0 as? URL } ?? []
    for item in [directory] + items {
        let values = try item.resourceValues(forKeys: Set(keys))
        entries[item.path] = Entry(size: values.fileSize, modified: values.contentModificationDate)
    }
    return entries
}

private func makeRunner(home: URL) throws -> GitRunner {
    let environment = ProcessInfo.processInfo.environment.merging(["HOME": home.path, "XDG_CONFIG_HOME": home.path]) { $1 }
    return GitRunner(git: try GitLocator.find(), environment: environment)
}
