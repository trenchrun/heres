import Foundation
import GitCore
import RepoBuilder
import Testing
@testable import FilePreviews

@Suite struct PreviewCopiesTests {
    @Test func eachCopyHasAFolderOfItsOwnAndDeletingOneLeavesTheOthers() throws {
        let folder = temporaryFolder(), copies = PreviewCopies(folder: folder)
        defer { try? copies.deleteAll() }

        let first = try copies.make(name: "a.psd"), second = try copies.make(name: "a.psd")
        for copy in [first, second] { try Data("art".utf8).write(to: copy, options: .withoutOverwriting) }
        copies.delete(first)

        #expect(first != second)
        #expect([first, second].map(\.lastPathComponent) == ["a.psd", "a.psd"])
        #expect(try contents(folder) == [second.deletingLastPathComponent().lastPathComponent])
    }

    @Test func deletingWhatIsAlreadyGoneIsFine() throws {
        let folder = temporaryFolder(), copies = PreviewCopies(folder: folder)
        let copy = try copies.make(name: "a.psd")

        copies.delete(copy)
        copies.delete(copy)
        try copies.deleteAll()

        #expect(throws: Never.self) { try copies.deleteAll() }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }
}

@Suite struct FilePreviewReaderTests {
    @Test func aDrawnPictureIsItsPNGInBase64WithItsSizeAndTheFilesAndInTheWorkingTreeAlsoTheFilesSizeLine() async throws {
        let repo = try PreviewRepo()
        defer { repo.remove() }
        let reader = try await repo.reader { _ in .drawn(png: Data([0x89, 0x50]), width: 30, height: 20) }

        let committed = await reader.reply(to: .filePreview(at: repo.commit, path: try RepoPath("art/été.psd")))
        let working = await reader.reply(to: .filePreview(at: nil, path: try RepoPath("art/été.psd")))

        let drawn = ["state": JSONValue.string("drawn"), "png": .string("iVA="), "width": .number(30), "height": .number(20)]
        #expect(committed == .success(drawn.merging(["size": .number(4)]) { $1 }))
        #expect(working == .success(drawn.merging(["size": .number(6), "working": .string("6\n")]) { $1 }))
        #expect(try contents(repo.copies) == [])
    }

    @Test(arguments: [(FilePicture.noPicture, "noPicture"), (.tookTooLong, "tookTooLong")])
    func aFileWithoutAPictureIsItsStateAndSize(picture: FilePicture, state: String) async throws {
        let repo = try PreviewRepo()
        defer { repo.remove() }
        let reader = try await repo.reader { _ in picture }

        let committed = await reader.reply(to: .filePreview(at: repo.commit, path: try RepoPath("art/été.psd")))
        let working = await reader.reply(to: .filePreview(at: nil, path: try RepoPath("art/été.psd")))

        #expect(committed == .success(["state": .string(state), "size": .number(4)]))
        #expect(working == .success(["state": .string(state), "size": .number(6), "working": .string("6\n")]))
        #expect(try contents(repo.copies) == [])
    }

    @Test func theDrawingSeesAFileWithThePathsOwnNameAndTheVersionsBytes() async throws {
        let repo = try PreviewRepo(), seen = Seen()
        defer { repo.remove() }
        let reader = try await repo.reader { file in await seen.look(at: file) }

        _ = await reader.reply(to: .filePreview(at: repo.commit, path: try RepoPath("art/été.psd")))
        _ = await reader.reply(to: .filePreview(at: nil, path: try RepoPath("art/été.psd")))

        #expect(await seen.names == ["été.psd", "été.psd"])
        #expect(await seen.bytes == [PreviewRepo.committed, PreviewRepo.working])
    }

    @Test func anAbsentPathASymlinkAndAFileOver100MiBAreTheirStatesWithoutADrawing() async throws {
        let repo = try PreviewRepo(), seen = Seen()
        defer { repo.remove() }
        let large = repo.builder.root.appendingPathComponent("large.mov")
        #expect(FileManager.default.createFile(atPath: large.path, contents: nil))
        let handle = try FileHandle(forWritingTo: large)
        try handle.truncate(atOffset: 104_857_601)
        try handle.close()
        let reader = try await repo.reader { file in await seen.look(at: file) }

        let absent = await reader.reply(to: .filePreview(at: repo.commit, path: try RepoPath("gone.psd")))
        let absentWorking = await reader.reply(to: .filePreview(at: nil, path: try RepoPath("gone.psd")))
        let symlink = await reader.reply(to: .filePreview(at: repo.commit, path: try RepoPath("link.psd")))
        let tooLarge = await reader.reply(to: .filePreview(at: nil, path: try RepoPath("large.mov")))

        #expect(absent == .success(["state": .string("absent")]))
        #expect(absentWorking == .success(["state": .string("absent"), "working": .string("")]))
        #expect(symlink == .success(["state": .string("notRegular")]))
        #expect(tooLarge == .success(["state": .string("tooLarge"), "size": .number(104_857_601), "working": .string("104857601\n")]))
        #expect(await seen.names == [])
        #expect(try contents(repo.copies) == [])
    }

    @Test func aGitFailureIsAFailureReplyWithoutACopyLeft() async throws {
        let repo = try PreviewRepo()
        defer { repo.remove() }
        let reader = try await repo.reader { _ in .noPicture }

        let reply = await reader.reply(to: .filePreview(at: try CommitHash(String(repeating: "a", count: 40)), path: try RepoPath("art/été.psd")))

        #expect(failureCode(reply) == "gitFailed")
        #expect(try contents(repo.copies) == [])
    }

    @Test func aCopyThatCantBeWrittenFailsWithItsMessage() async throws {
        let repo = try PreviewRepo()
        defer { repo.remove() }
        try Data().write(to: repo.copies)
        let reader = try await repo.reader { _ in .noPicture }

        let reply = await reader.reply(to: .filePreview(at: nil, path: try RepoPath("art/été.psd")))

        guard case .failure(let code, let message) = reply else { Issue.record("expected a failure, got \(reply)"); return }
        #expect(code == "gitFailed" && message.contains("été.psd"))
    }

    @Test func anyOtherRequestIsInvalid() async throws {
        let repo = try PreviewRepo()
        defer { repo.remove() }
        let reader = try await repo.reader { _ in .noPicture }

        #expect(await reader.reply(to: .repoInfo) == .failure(code: "invalidRequest", message: "Invalid kind: expected filePreview."))
    }
}

private struct PreviewRepo {
    static let committed = Data([0x38, 0x00, 0xFF, 0x0A]), working = Data([0x38, 0x00, 0xFF, 0x0A, 0x00, 0x01])

    let builder: RepoBuilder, commit: CommitHash
    var copies: URL { builder.directory.appendingPathComponent("previews", isDirectory: true) }

    init() throws {
        builder = try RepoBuilder()
        do {
            try builder.write("art/été.psd", bytes: Self.committed)
            try builder.symlink("link.psd", to: "art/été.psd")
            commit = try CommitHash(builder.commit("Add the artwork"))
            try builder.write("art/été.psd", bytes: Self.working)
        } catch {
            try? builder.remove()
            throw error
        }
    }

    func reader(draw: @escaping @Sendable (URL) async -> FilePicture) async throws -> FilePreviewReader {
        let environment = ProcessInfo.processInfo.environment.merging(["HOME": builder.directory.path, "XDG_CONFIG_HOME": builder.directory.path]) { $1 }
        let client = try await GitClient.open(builder.root, runner: GitRunner(git: try GitLocator.find(), environment: environment))
        return FilePreviewReader(client: client, copies: PreviewCopies(folder: copies), draw: draw)
    }

    func remove() { try? builder.remove() }
}

private actor Seen {
    private(set) var names: [String] = [], bytes: [Data?] = []

    func look(at file: URL) -> FilePicture {
        names.append(file.lastPathComponent)
        bytes.append(try? Data(contentsOf: file))
        return .noPicture
    }
}

private func temporaryFolder() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("heres-preview-copies-\(UUID().uuidString)", isDirectory: true)
}

private func contents(_ folder: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder.path)
}

private func failureCode(_ reply: BridgeReply) -> String? {
    guard case .failure(let code, _) = reply else { return nil }
    return code
}
