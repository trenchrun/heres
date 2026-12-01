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

        let outputs = try await client.run(.refs).outputs

        #expect(outputs == ["forEachRef": "", "head": "", "upstreams": "", "remotes": ""])
    }

    @Test func logOfAllHoldsTheMergeAndTheCommitCap() async throws {
        let shared = try SharedRepo.require()

        let response = try await shared.client.run(.log(.all))

        #expect(response.outputs["log"]?.contains(shared.merge.value + "\u{0}") == true)
        #expect(response.limit == 50_000)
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
            .fileDiff(commit: shared.rename, parent: .commit(shared.merge), path: RepoPath("src/helpers.txt"), oldPath: RepoPath("src/util.txt"))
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
}

private struct SharedRepo: Sendable {
    @TaskLocal static var current: SharedRepo?

    let home: URL, root: URL
    let client: GitClient
    let initial: CommitHash, feature: CommitHash, merge: CommitHash, rename: CommitHash, binary: CommitHash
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
        try repo.commit("Edit readme")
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
            initial: try CommitHash(initial), feature: try CommitHash(feature), merge: try CommitHash(merge),
            rename: try CommitHash(rename), binary: try CommitHash(binary),
            logoBlob: try CommitHash(repo.revParse("HEAD:assets/logo.png")), readmeBlob: try CommitHash(repo.revParse("HEAD:README.md"))
        )
    }
}

private func makeRunner(home: URL) throws -> GitRunner {
    let environment = ProcessInfo.processInfo.environment.merging(["HOME": home.path, "XDG_CONFIG_HOME": home.path]) { $1 }
    return GitRunner(git: try GitLocator.find(), environment: environment)
}

private func canonical(_ path: String) -> String {
    URL(fileURLWithPath: path).resolvingSymlinksInPath().path
}
