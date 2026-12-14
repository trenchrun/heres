import Foundation
import GitCore
import Testing
@testable import Heres

@Suite struct FolderOpeningTests {
    @Test func aRepositoryOpensAsOne() {
        #expect(FolderOpening.decide(openError: nil, hasHistory: false, isFolder: true) == .repository)
    }

    @Test func aFolderWithAHistoryOpensIt() {
        #expect(FolderOpening.decide(openError: .notARepository(path: "/a"), hasHistory: true, isFolder: true) == .history)
    }

    @Test func aPlainFolderAsks() {
        #expect(FolderOpening.decide(openError: .notARepository(path: "/a"), hasHistory: false, isFolder: true) == .ask)
    }

    @Test(arguments: [GitError.bareRepository(path: "/a.git"), .developerToolsMissing, .gitNotFound(searched: [])])
    func anyOtherFailureShowsItself(error: GitError) {
        #expect(FolderOpening.decide(openError: error, hasHistory: false, isFolder: true) == .notAFolder)
        #expect(FolderOpening.decide(openError: error, hasHistory: true, isFolder: true) == .notAFolder)
    }

    @Test func aFileShowsItsFailure() {
        #expect(FolderOpening.decide(openError: .notARepository(path: "/a.txt"), hasHistory: false, isFolder: false) == .notAFolder)
        #expect(FolderOpening.decide(openError: .notARepository(path: "/a.txt"), hasHistory: true, isFolder: false) == .notAFolder)
    }

    @Test func aFolderInsideAHistorysFolderOpensTheHistory() async throws {
        let scene = try Scene()
        defer { scene.remove() }
        let inside = scene.book.appendingPathComponent("chapters", isDirectory: true)
        try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
        try Data("one\n".utf8).write(to: inside.appendingPathComponent("one.txt"))
        _ = try await FolderHistory.create(for: scene.book, in: scene.histories, runner: try scene.runner(), at: Date(timeIntervalSince1970: 0))

        let opening = [scene.book, inside].map { FolderOpening.decide($0, openError: .notARepository(path: $0.path), histories: scene.histories) }

        #expect(opening == [.history, .history])
    }

    @Test func theFolderAndItsKindAreReadFromDisk() throws {
        let scene = try Scene()
        defer { scene.remove() }
        let file = scene.book.appendingPathComponent("a.txt")
        try Data("a\n".utf8).write(to: file)

        #expect(FolderOpening.decide(scene.book, openError: .notARepository(path: scene.book.path), histories: scene.histories) == .ask)
        #expect(FolderOpening.decide(file, openError: .notARepository(path: file.path), histories: scene.histories) == .notAFolder)
    }
}

private struct Scene {
    let directory: URL, book: URL, histories: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-opening-\(UUID().uuidString)", isDirectory: true)
        book = directory.appendingPathComponent("Book", isDirectory: true)
        histories = directory.appendingPathComponent("Versions", isDirectory: true)
        try FileManager.default.createDirectory(at: book, withIntermediateDirectories: true)
    }

    func runner() throws -> GitRunner {
        let environment = ProcessInfo.processInfo.environment.merging(["HOME": directory.path, "XDG_CONFIG_HOME": directory.path]) { $1 }
        return GitRunner(git: try GitLocator.find(), environment: environment)
    }

    func remove() {
        try? FileManager.default.removeItem(at: directory)
    }
}
