import Foundation
import Testing
@testable import Heres

private let folder = URL(fileURLWithPath: "/Users/me/Library/Application Support/Heres/version-notes", isDirectory: true)
private let hash = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"

@Suite struct VersionNotesWatcherTests {
    @Test func eachRepositoryFolderWithChangesIsOneID() {
        let paths = [
            folder.path + "/repo-a/\(hash)/11111111-2222-3333-4444-555555555555-1.png",
            folder.path + "/repo-a/\(hash)/11111111-2222-3333-4444-555555555555.json",
            folder.path + "/repo-b",
            folder.path + "/repo-c/\(hash)",
        ]

        #expect(VersionNotesWatcher.change(paths: paths, dropped: false, under: folder) == .repositories(["repo-a", "repo-b", "repo-c"]))
    }

    @Test func pathsOutsideTheFolderAndTheFolderItselfAreIgnored() {
        let paths = [
            folder.path, folder.path + "/", folder.deletingLastPathComponent().path + "/selection.json",
            folder.deletingLastPathComponent().path + "/version-notes-old/repo-a/x.json", "/tmp/repo-a",
        ]

        #expect(VersionNotesWatcher.change(paths: paths, dropped: false, under: folder) == .repositories([]))
    }

    @Test func aFolderReachedThroughASymlinkMatchesItsRealPath() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-notes-watcher-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let real = directory.appendingPathComponent("real", isDirectory: true), link = directory.appendingPathComponent("link", isDirectory: true)
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)

        let realPath = try #require(realpath(real.path, nil))
        defer { free(realPath) }

        let path = String(cString: realPath) + "/repo-a/\(hash)/x.json"
        #expect(VersionNotesWatcher.change(paths: [path], dropped: false, under: link) == .repositories(["repo-a"]))
    }

    @Test func droppedEventsChangeEveryRepository() {
        #expect(VersionNotesWatcher.change(paths: [folder.path], dropped: true, under: folder) == .all)
    }
}
