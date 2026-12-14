import Foundation
import Testing
@testable import GitCore
import RepoBuilder

private let createdAt = Date(timeIntervalSince1970: 1_800_000_000)
private let day: TimeInterval = 86_400

@Suite struct FolderHistoryTests {
    @Test func creatingAHistoryChangesAndAddsNothingInTheFolder() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        try scene.write("docs/b.txt", "b\n")
        try scene.write(".DS_Store", "finder\n")
        let before = try scene.listing()

        _ = try await scene.create()

        #expect(try scene.listing() == before)
    }

    @Test func theHistorysConfigNamesTheFolderAndItsExcludesAreInInfoExclude() async throws {
        let scene = try Scene()
        defer { scene.remove() }

        _ = try await scene.create()

        let history = try #require(FolderHistory.find(for: scene.folder, in: scene.histories))
        #expect(try FolderHistory.all(in: scene.histories).map { [$0.history.path, $0.folder.path] } == [[history.path, scene.realFolder]])
        #expect(try String(contentsOf: history.appendingPathComponent("info/exclude"), encoding: .utf8) == ".DS_Store\n~$*\n.~lock.*#\n")
    }

    @Test func theFirstVersionHoldsTheFilesWithoutTheExcludedOrIgnoredOnes() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        try scene.write(".gitignore", "*.log\n")
        try scene.write("docs/b.txt", "b\n")
        for name in [".DS_Store", "docs/.DS_Store", "~$report.docx", ".~lock.notes.odt#", "debug.log"] { try scene.write(name, "x\n") }

        let client = try await scene.create()

        let head = try #require(try await client.resolveCommit(Revision("HEAD")))
        #expect(try await scene.paths(at: head, client) == [".gitignore", "a.txt", "docs/b.txt"])
    }

    @Test func moreFilesThanTheLimitAreRefusedLeavingNoHistory() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        for index in 1...FolderHistory.fileLimit {
            try Data().write(to: scene.folder.appendingPathComponent("file-\(index)"))
        }

        await #expect(throws: GitError.folderTooBig(path: scene.realFolder)) { try await scene.create() }
        #expect(FolderHistory.find(for: scene.folder, in: scene.histories) == nil)
        #expect(try FolderHistory.all(in: scene.histories).isEmpty)
    }

    @Test func filesOverTheByteLimitAreRefusedLeavingNoHistory() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        try scene.write("b.txt", "b\n")
        let half = Int(FolderHistory.byteLimit / 2)

        await #expect(throws: GitError.folderTooBig(path: scene.realFolder)) {
            try await scene.create(sizeOf: { $0.value == "a.txt" ? half + 1 : half })
        }
        #expect(FolderHistory.find(for: scene.folder, in: scene.histories) == nil)
    }

    @Test func filesAtTheByteLimitAreKept() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        try scene.write("b.txt", "b\n")
        let half = Int(FolderHistory.byteLimit / 2)

        _ = try await scene.create(sizeOf: { _ in half })

        #expect(FolderHistory.find(for: scene.folder, in: scene.histories) != nil)
    }

    @Test func theFolderAndAFolderInsideItOpenAsItsHistory() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        try scene.write("docs/b.txt", "b\n")
        let created = try await scene.create()

        for folder in [scene.folder, scene.folder.appendingPathComponent("docs", isDirectory: true)] {
            let client = try await GitClient.open(folder, runner: scene.runner, histories: scene.histories)
            #expect(client.repo == created.repo)
        }
        #expect(created.repo.history == "heres")
        #expect(created.repo.root == scene.realFolder)
        #expect(created.repo.gitDir == created.repo.commonDir)
        #expect(created.repo.gitDir.hasPrefix(try realPath(scene.histories)))
        #expect(!created.repo.hasCommits)
    }

    @Test func aHistorysOnlyWorktreeIsTheFolderAtItsNewestVersion() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        let client = try await scene.create()
        let head = try await client.resolveCommit(Revision("HEAD"))

        #expect(try await client.worktrees() == [Worktree(root: scene.realFolder, head: head)])
    }

    @Test func aFolderWithoutAHistoryIsNotARepository() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        _ = try await scene.create()
        let other = scene.directory.appendingPathComponent("other", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)

        await #expect(throws: GitError.notARepository(path: other.path)) {
            try await GitClient.open(other, runner: scene.runner, histories: scene.histories)
        }
    }

    @Test func aRepositoryOpensAsARepositoryEvenWithAHistory() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("One")
        let histories = repo.directory.appendingPathComponent("histories", isDirectory: true)
        let runner = try makeRunner(home: repo.directory)
        let folder = try await GitClient.open(repo.root, runner: runner)
        try FileManager.default.createDirectory(at: histories.appendingPathComponent(KeptVersions.folderID(RepoKey(root: folder.repo.root)) + ".git"),
            withIntermediateDirectories: true)

        let client = try await GitClient.open(repo.root, runner: runner, histories: histories)

        #expect(client.repo == folder.repo)
        #expect(client.repo.history == "git")
        #expect(client.repo.hasCommits)
    }

    @Test func aHistoryDeletedAfterOpeningFailsAsMissing() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        let client = try await scene.create()
        let history = try #require(FolderHistory.find(for: scene.folder, in: scene.histories))
        try FileManager.default.removeItem(at: history)

        await #expect(throws: GitError.folderHistoryMissing(path: history.path)) { try await client.run(.uncommitted(base: nil)) }
    }

    @Test func aVersionInAHistoryHasNoParentAndBecomesHEADAndTheIndex() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        let client = try await scene.create()
        let first = try await client.resolveCommit(Revision("HEAD"))
        try scene.write("a.txt", "a2\n")

        let version = try #require(try await scene.record(client))

        #expect(try await client.resolveCommit(Revision("HEAD")) == version.hash)
        #expect(version.base == first)
        #expect(try await client.run(.commit(version.hash)).outputs["show"]?.split(separator: "\u{0}", omittingEmptySubsequences: false)[1] == "")
        #expect(try await client.run(.uncommitted(base: nil)).outputs["status"] == "")
        let ref = KeptVersions.ref(of: RepoKey(root: scene.realFolder), version.hash)
        #expect(try await client.run(.versions).outputs["versions"]?.contains(ref.value) == true)
    }

    @Test func theUncommittedChangesAreTheEditsSinceTheNewestVersion() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        try scene.write("b.txt", "b\n")
        let client = try await scene.create()
        try scene.write("a.txt", "a2\n")
        try FileManager.default.removeItem(at: scene.folder.appendingPathComponent("b.txt"))
        try scene.write("c.txt", "c\n")

        let status = try StatusRecord.list(parsing: try #require(try await client.run(.uncommitted(base: nil)).outputs["status"]))

        #expect(status == [
            StatusRecord(kind: .tracked, path: "a.txt"), StatusRecord(kind: .tracked, path: "b.txt"), StatusRecord(kind: .untracked, path: "c.txt"),
        ])
    }

    @Test func anUnchangedFolderRecordsNothing() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        let client = try await scene.create()

        #expect(try await scene.record(client, at: createdAt + 60) == nil)
    }

    @Test func pruningInAHistoryDeletesTheExpiredVersionsAndTheirObjects() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        let client = try await scene.create()
        let old = try #require(try await client.resolveCommit(Revision("HEAD")))
        try scene.git(["repack", "-q"], gitDir: client.repo.gitDir)
        try scene.write("a.txt", "a2\n")
        let kept = try #require(try await scene.record(client, at: createdAt + 100 * day))
        // a second pack passes the limit, so gc --auto runs
        try scene.git(["repack", "-q"], gitDir: client.repo.gitDir)
        try scene.git(["config", "gc.autoPackLimit", "1"], gitDir: client.repo.gitDir)

        let deleted = try await client.pruneVersions(now: createdAt + 100 * day + 60, calendar: utcCalendar())

        #expect(deleted == 1)
        #expect(try scene.git(["for-each-ref", "--format=%(objectname)", "refs/heres/"], gitDir: client.repo.gitDir) == kept.hash.value + "\n")
        #expect(throws: (any Error).self) { try scene.git(["cat-file", "-e", old.value], gitDir: client.repo.gitDir) }
    }

    @Test func pruningInARepositoryLeavesTheDeletedVersionsObjectsToGit() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a\n")
        try repo.commit("One")
        let client = try await GitClient.open(repo.root, runner: try makeRunner(home: repo.directory))
        try repo.write("a.txt", "a2\n")
        let temporary = repo.directory.appendingPathComponent("temporary", isDirectory: true)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        let old = try #require(try await client.recordVersion(VersionRequest(trigger: .settled, agent: nil, at: createdAt, temporaryFolder: temporary)))
        try runGit(["repack", "-q"], in: repo.root, home: repo.directory)
        try repo.commit("Two")
        try runGit(["repack", "-q"], in: repo.root, home: repo.directory)
        try repo.config("gc.autoPackLimit", "1")

        #expect(try await client.pruneVersions(now: createdAt + 100 * day, calendar: utcCalendar()) == 1)
        #expect(try repo.revParse(old.hash.value + "^{commit}") == old.hash.value)
    }

    @Test func startTrackingMakesARepositoryOnMainWithTheVersionsAndDeletesTheHistory() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        let history = try await scene.create()
        try scene.write("a.txt", "a2\n")
        let second = try #require(try await scene.record(history, at: createdAt + 60))
        let first = try #require(second.base)

        let repository = try await history.startTracking()

        #expect(repository.repo.history == "git")
        #expect(repository.repo.root == scene.realFolder)
        #expect(repository.repo.gitDir == scene.realFolder + "/.git")
        #expect(!repository.repo.hasCommits)
        #expect(try scene.git(["symbolic-ref", "HEAD"], in: scene.folder) == "refs/heads/main\n")
        #expect(try scene.git(["for-each-ref", "--format=%(refname)", "refs/heres/"], in: scene.folder) == [first, second.hash].map {
            KeptVersions.ref(of: RepoKey(root: scene.realFolder), $0).value + "\n"
        }.sorted().joined())
        #expect(try scene.git(["cat-file", "-p", second.hash.value + ":a.txt"], in: scene.folder) == "a2\n")
        #expect(!FileManager.default.fileExists(atPath: history.repo.gitDir))
    }

    @Test func startTrackingUsesTheConfiguredDefaultBranch() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        try "[init]\n\tdefaultBranch = trunk\n".write(to: scene.home.appendingPathComponent(".gitconfig"), atomically: true, encoding: .utf8)
        let history = try await scene.create()

        _ = try await history.startTracking()

        #expect(try scene.git(["symbolic-ref", "HEAD"], in: scene.folder) == "refs/heads/trunk\n")
    }

    @Test func startTrackingIsRefusedWhenTheFolderHoldsGit() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        let history = try await scene.create()
        try scene.write(".git", "gitdir: elsewhere\n")

        await #expect {
            try await history.startTracking()
        } throws: { error in
            guard case GitError.failed(_, let stderr) = error else { return false }
            return stderr.contains("“\(scene.realFolder)/.git” already exists")
        }
        #expect(FileManager.default.fileExists(atPath: history.repo.gitDir))
    }

    @Test func aFailedFetchLeavesTheHistoryAndNamesTheNewRepository() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        let history = try await scene.create()
        let head = try #require(try await history.resolveCommit(Revision("HEAD"))).value
        let object = URL(fileURLWithPath: history.repo.gitDir).appendingPathComponent("objects/\(head.prefix(2))/\(head.dropFirst(2))")
        try FileManager.default.removeItem(at: object)

        await #expect {
            try await history.startTracking()
        } throws: { error in
            guard case GitError.failed(_, let stderr) = error else { return false }
            return stderr.hasSuffix("The new repository “\(scene.realFolder)/.git” stays in the folder.")
        }
        #expect(FileManager.default.fileExists(atPath: history.repo.gitDir))
        #expect(FileManager.default.fileExists(atPath: scene.folder.appendingPathComponent(".git").path))
    }

    @Test func initRepositoryMakesARepositoryWithoutCommitsOnTheDefaultBranch() async throws {
        let scene = try Scene()
        defer { scene.remove() }

        let repository = try await GitClient.initRepository(scene.folder, runner: scene.runner)

        #expect(repository.repo.history == "git")
        #expect(repository.repo.root == scene.realFolder)
        #expect(!repository.repo.hasCommits)
        #expect(try scene.git(["symbolic-ref", "HEAD"], in: scene.folder) == "refs/heads/main\n")
    }

    @Test func initRepositoryIsRefusedWhenTheFolderHoldsGit() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        try scene.write(".git", "gitdir: elsewhere\n")

        await #expect {
            try await GitClient.initRepository(scene.folder, runner: scene.runner)
        } throws: { error in
            guard case GitError.failed(_, let stderr) = error else { return false }
            return stderr.contains("“\(scene.folder.path)/.git” already exists")
        }
    }

    @Test func deletingAHistoryRemovesIt() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        let history = try await scene.create()

        try history.deleteHistory()

        #expect(!FileManager.default.fileExists(atPath: history.repo.gitDir))
        #expect(FolderHistory.find(for: scene.folder, in: scene.histories) == nil)
    }

    @Test func aRepositorysClientRefusesToDeleteAHistory() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        let client = try await GitClient.open(repo.root, runner: try makeRunner(home: repo.directory))

        #expect(throws: GitError.self) { try client.deleteHistory() }
        #expect(FileManager.default.fileExists(atPath: client.repo.gitDir))
    }

    @Test func allListsEveryHistoryWithItsFolder() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        let other = scene.directory.appendingPathComponent("other folder", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try "o\n".write(to: other.appendingPathComponent("o.txt"), atomically: true, encoding: .utf8)
        let first = try await scene.create()
        let second = try await FolderHistory.create(for: other, in: scene.histories, runner: scene.runner, at: createdAt)
        let histories = try [scene.folder, other].map { try #require(FolderHistory.find(for: $0, in: scene.histories)).path }

        let all = try FolderHistory.all(in: scene.histories)

        #expect(Set(all.map { [$0.history.path, $0.folder.path] }) == [[histories[0], first.repo.root], [histories[1], second.repo.root]])
    }

    @Test func aHistoryWithoutCoreWorktreeIsAnErrorNamingIt() throws {
        let scene = try Scene()
        defer { scene.remove() }
        let history = scene.histories.appendingPathComponent("0123456789abcdef.git", isDirectory: true)
        try FileManager.default.createDirectory(at: history, withIntermediateDirectories: true)
        try "[core]\n\tbare = false\n".write(to: history.appendingPathComponent("config"), atomically: true, encoding: .utf8)

        #expect { try FolderHistory.all(in: scene.histories) } throws: { error in
            guard case GitError.failed(_, let stderr) = error else { return false }
            return stderr.contains(history.path)
        }
    }

    @Test func aHistoriesFolderThatDoesntExistListsNone() throws {
        #expect(try FolderHistory.all(in: URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)")).isEmpty)
    }

    @Test(arguments: [
        ("[core]\n\tworktree = /Users/me/Book\n", "/Users/me/Book"),
        ("[core]\n\tworktree = \"/Users/me/My #1 Book \"\n", "/Users/me/My #1 Book "),
        ("[core]\n\tworktree = /Users/me/a\\\"b\\\\c ; a comment\n", "/Users/me/a\"b\\c"),
        ("[Core]\n\tWorkTree=/a\n[core]\n\tworktree = /b\n", "/b"),
        ("[user]\n\tworktree = /a\n", nil),
    ] as [(String, String?)])
    func theWorktreeIsReadAsGitWritesIt(config: String, worktree: String?) {
        #expect(FolderHistory.worktree(inConfig: config) == worktree)
    }
}

private struct Scene {
    let directory: URL, folder: URL, histories: URL, home: URL, runner: GitRunner

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-history-\(UUID().uuidString)", isDirectory: true)
        folder = directory.appendingPathComponent("Book", isDirectory: true)
        histories = directory.appendingPathComponent("histories", isDirectory: true)
        home = directory.appendingPathComponent("home", isDirectory: true)
        for created in [folder, home] { try FileManager.default.createDirectory(at: created, withIntermediateDirectories: true) }
        runner = try makeRunner(home: home)
        try write("a.txt", "a\n")
    }

    var realFolder: String {
        (try? realPath(folder)) ?? folder.path
    }

    func create(sizeOf: ((RepoPath) -> Int?)? = nil) async throws -> GitClient {
        try await FolderHistory.create(for: folder, in: histories, runner: runner, at: createdAt, sizeOf: sizeOf)
    }

    func record(_ client: GitClient, at date: Date = createdAt + 60) async throws -> KeptVersion? {
        try await client.recordVersion(VersionRequest(trigger: .settled, agent: nil, at: date, temporaryFolder: directory))
    }

    func write(_ path: String, _ text: String) throws {
        let url = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    func paths(at commit: CommitHash, _ client: GitClient) async throws -> [String] {
        try git(["ls-tree", "-r", "--name-only", commit.value], gitDir: client.repo.gitDir).split(separator: "\n").map(String.init)
    }

    // every item under the folder with its size and modification time
    func listing() throws -> [String] {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let items = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys))
        return try items.compactMap { $0 as? URL }.map { item in
            let values = try item.resourceValues(forKeys: Set(keys))
            return "\(item.path) \(values.fileSize ?? -1) \(values.contentModificationDate?.timeIntervalSince1970 ?? -1)"
        }.sorted()
    }

    @discardableResult
    func git(_ arguments: [String], gitDir: String? = nil, in directory: URL? = nil) throws -> String {
        try runGit(arguments, in: directory ?? folder, gitDir: gitDir, home: home)
    }

    func remove() {
        try? FileManager.default.removeItem(at: directory)
    }
}

@discardableResult
private func runGit(_ arguments: [String], in directory: URL, gitDir: String? = nil, home: URL) throws -> String {
    let process = Process(), pipe = Pipe()
    process.executableURL = try GitLocator.find()
    process.arguments = arguments
    process.currentDirectoryURL = directory
    process.environment = ["HOME": home.path, "GIT_CONFIG_NOSYSTEM": "1"].merging(gitDir.map { ["GIT_DIR": $0] } ?? [:]) { $1 }
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try process.run()
    let output = String(decoding: try pipe.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw GitError.failed(exitCode: process.terminationStatus, stderr: arguments.joined(separator: " ")) }
    return output
}

private func realPath(_ url: URL) throws -> String {
    let resolved = try #require(realpath(url.path, nil))
    defer { free(resolved) }
    return String(cString: resolved)
}

private func utcCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}

private func makeRunner(home: URL) throws -> GitRunner {
    let environment = ProcessInfo.processInfo.environment.merging(["HOME": home.path, "XDG_CONFIG_HOME": home.path]) { $1 }
    return GitRunner(git: try GitLocator.find(), environment: environment)
}
