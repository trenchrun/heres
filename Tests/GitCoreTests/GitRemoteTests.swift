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

    @Test func tracksReportEachLocalBranchsStateAgainstItsUpstream() async throws {
        try await withClone { source, clone, client in
            try clone.branch("gone", at: "origin/old")
            try clone.branch("diverged", at: "origin/main")
            try clone.branch("plain")
            try clone.checkout("diverged")
            try clone.write("local.txt", "local\n")
            try clone.commit("Local")
            try clone.checkout("main")
            try source.deleteBranch("old")
            try source.write("src/a.txt", "a2\n")
            try source.commit("Source one")
            try source.write("src/a.txt", "a3\n")
            try source.commit("Source two")
            try await client.perform(.fetch)

            #expect(try await client.run(.tracks(nil)).outputs == [
                "tracks": "refs/heads/diverged\u{0}ahead 1, behind 2\nrefs/heads/gone\u{0}gone\nrefs/heads/main\u{0}behind 2\nrefs/heads/plain\u{0}\n",
            ])
            #expect(try await client.run(.tracks(RefName("refs/heads/main"))).outputs == ["tracks": "refs/heads/main\u{0}behind 2\n"])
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
                .refs, .log(.all(heads: [])), .log(.head), .log(.ref(upstream)), .commit(head), .changes(head, .commit(parent)),
                .fileDiff(commit: head, parent: .commit(parent), path: try RepoPath("src/b.txt"), oldPath: nil, context: .hunks), .blobs([readme]),
                .aheadBehind(upstream), .tracks(nil), .tracks(try RefName("refs/heads/main")), .content(at: head, path: try RepoPath("README.md")),
            ]
            let gitDir = clone.root.appendingPathComponent(".git")
            let before = try snapshot(gitDir)

            let client = try await GitClient.open(clone.root, runner: makeRunner(home: clone.directory))
            for request in requests { _ = try await client.run(request) }
            _ = try await client.resolveCommit(Revision("HEAD"))

            #expect(try snapshot(gitDir) == before)
        }
    }

    @Test func readsNeedingMissingContentsThrowContentsNotDownloadedAndWriteNothing() async throws {
        try await withPartialClone(filter: "blob:none") { source, clone, client in
            let reads = try renameComparison(in: source).reads
            let gitDir = clone.root.appendingPathComponent(".git")
            let before = try snapshot(gitDir)

            for request in reads {
                await #expect(throws: GitError.contentsNotDownloaded) { try await client.run(request) }
            }
            #expect(try snapshot(gitDir) == before)
        }
    }

    @Test func contentOfABlobAPartialCloneLacksThrowsContentsNotDownloaded() async throws {
        try await withPartialClone(filter: "blob:none") { source, _, client in
            let commit = try CommitHash(source.revParse("HEAD~1"))

            await #expect(throws: GitError.contentsNotDownloaded) { try await client.run(.content(at: commit, path: RepoPath("src/b.txt"))) }
        }
    }

    @Test func copyFileOfABlobAPartialCloneLacksThrowsContentsNotDownloaded() async throws {
        try await withPartialClone(filter: "blob:none") { source, clone, client in
            let commit = try CommitHash(source.revParse("HEAD~1")), copy = clone.directory.appendingPathComponent("copy.txt")

            await #expect(throws: GitError.contentsNotDownloaded) { try await client.copyFile(at: commit, path: RepoPath("src/b.txt"), limit: 100, to: copy) }
        }
    }

    @Test func siteFilesAndMentionsOfBlobsAPartialCloneLacksThrowContentsNotDownloaded() async throws {
        try await withPartialClone(filter: "blob:none") { source, _, client in
            let commit = try CommitHash(source.revParse("HEAD~1"))

            await #expect(throws: GitError.contentsNotDownloaded) {
                try await client.siteFile(SiteLocation(version: .commit(commit), root: nil), address: "/src/b.txt")
            }
            await #expect(throws: GitError.contentsNotDownloaded) { try await client.run(.mentions(at: commit, root: nil, names: ["b2"])) }
        }
    }

    @Test(arguments: ["blob:none", "tree:0"])
    func commitDetailsNeedNoDownload(filter: String) async throws {
        try await withPartialClone(filter: filter) { source, clone, client in
            let commit = try CommitHash(source.revParse("HEAD~1"))
            let expected = try await sourceClient(source).run(.commit(commit))
            let gitDir = clone.root.appendingPathComponent(".git")
            let before = try snapshot(gitDir)

            #expect(try await client.run(.commit(commit)) == expected)
            #expect(try snapshot(gitDir) == before)
        }
    }

    @Test(arguments: ["blob:none", "tree:0"])
    func downloadLetsTheReadsOfThatComparisonSucceed(filter: String) async throws {
        try await withPartialClone(filter: filter) { source, clone, client in
            try await expectDownloadCompletes(try renameComparison(in: source), source: source, clone: clone, client: client)
        }
    }

    @Test func downloadOfARootCommitFetchesWhatItsComparisonWithTheEmptyTreeNeeds() async throws {
        try await withPartialClone(filter: "blob:none") { source, clone, client in
            try await expectDownloadCompletes(try rootComparison(in: source), source: source, clone: clone, client: client)
        }
    }

    @Test func downloadFromAMissingPromisorRemoteThrowsGitsError() async throws {
        try await withPartialClone(filter: "blob:none") { source, clone, client in
            let download = try renameComparison(in: source).download
            try clone.config("remote.origin.url", clone.directory.appendingPathComponent("missing.git").path)

            await #expect { try await client.perform(download) } throws: { failure($0, contains: "missing.git") }
        }
    }

    @Test func pullFastForwardsABloblessCloneAndUpdatesItsFiles() async throws {
        try await withPartialClone(filter: "blob:none") { source, clone, client in
            try source.write("src/b.txt", "b4\n")
            let head = try source.commit("Edit b once more")

            try await client.perform(.pull)

            #expect(try clone.revParse("HEAD") == head)
            #expect(try String(contentsOf: clone.root.appendingPathComponent("src/b.txt"), encoding: .utf8) == "b4\n")
        }
    }
}

func withClone(_ body: (RepoBuilder, RepoBuilder, GitClient) async throws -> Void) async throws {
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

private func withPartialClone(filter: String, _ body: (RepoBuilder, RepoBuilder, GitClient) async throws -> Void) async throws {
    let source = try RepoBuilder()
    defer { try? source.remove() }
    try source.write("README.md", "# Remote\n")
    try source.write("src/a.txt", "one\ntwo\nthree\nfour\nfive\n")
    try source.write("src/b.txt", "b\n")
    try source.commit("Initial commit")
    try source.move("src/a.txt", to: "src/c.txt")
    try source.write("src/c.txt", "one\ntwo\nthree\nfour\nfive\nsix\n")
    try source.write("src/b.txt", "b2\n")
    try source.commit("Rename a to c with an edit, and edit b")
    try source.write("src/b.txt", "b3\n")
    try source.commit("Edit b again")
    let clone = try RepoBuilder(partiallyCloning: source, filter: filter)
    defer { try? clone.remove() }
    try await body(source, clone, try await GitClient.open(clone.root, runner: makeRunner(home: clone.directory)))
}

private struct Comparison {
    let download: RepoAction, changes: GitRequest, fileDiff: GitRequest, blobs: GitRequest

    var reads: [GitRequest] {
        [changes, fileDiff, blobs]
    }
}

private func renameComparison(in source: RepoBuilder) throws -> Comparison {
    let commit = try CommitHash(source.revParse("HEAD~1")), parent = Parent.commit(try CommitHash(source.revParse("HEAD~2")))
    return Comparison(
        download: .download(commit, parent), changes: .changes(commit, parent),
        fileDiff: .fileDiff(commit: commit, parent: parent, path: try RepoPath("src/c.txt"), oldPath: try RepoPath("src/a.txt"), context: .hunks),
        blobs: .blobs([try CommitHash(source.revParse("HEAD~2:src/a.txt")), try CommitHash(source.revParse("HEAD~1:src/b.txt"))])
    )
}

private func rootComparison(in source: RepoBuilder) throws -> Comparison {
    let commit = try CommitHash(source.revParse("HEAD~2"))
    return Comparison(
        download: .download(commit, .emptyTree), changes: .changes(commit, .emptyTree),
        fileDiff: .fileDiff(commit: commit, parent: .emptyTree, path: try RepoPath("src/a.txt"), oldPath: nil, context: .hunks),
        blobs: .blobs([try CommitHash(source.revParse("HEAD~2:src/a.txt"))])
    )
}

private func expectDownloadCompletes(_ comparison: Comparison, source: RepoBuilder, clone: RepoBuilder, client: GitClient) async throws {
    await #expect(throws: GitError.contentsNotDownloaded) { try await client.run(comparison.changes) }
    let refs = try await client.run(.refs)

    try await client.perform(comparison.download)

    let full = try await sourceClient(source)
    for request in comparison.reads {
        let expected = try await full.run(request)
        #expect(try await client.run(request) == expected)
    }
    #expect(try await client.run(.refs) == refs)
    #expect(!FileManager.default.fileExists(atPath: clone.root.appendingPathComponent(".git/FETCH_HEAD").path))
}

private func sourceClient(_ source: RepoBuilder) async throws -> GitClient {
    try await GitClient.open(source.root, runner: makeRunner(home: source.directory))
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
