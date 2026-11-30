import Foundation
import Testing
import GitCore

@Suite struct RepoKeyTests {
    @Test func aSymlinkGivesTheKeyOfItsTarget() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try makeFolder(in: dir, named: "repo")
        let link = dir.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: repo)

        #expect(RepoKey(root: link.path) == RepoKey(root: repo.path))
    }

    @Test func aTrailingSlashGivesTheSameKey() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try makeFolder(in: dir, named: "repo")

        #expect(RepoKey(root: repo.path + "/") == RepoKey(root: repo.path))
    }

    @Test func aParentSegmentGivesTheSameKey() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try makeFolder(in: dir, named: "repo")
        _ = try makeFolder(in: repo, named: "sub")

        #expect(RepoKey(root: repo.path + "/sub/..") == RepoKey(root: repo.path))
    }

    @Test func differentFoldersGiveDifferentKeys() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let first = try makeFolder(in: dir, named: "first")
        let second = try makeFolder(in: dir, named: "second")

        #expect(RepoKey(root: first.path) != RepoKey(root: second.path))
    }
}

private func makeTemporaryDirectory() throws -> URL {
    try makeFolder(in: FileManager.default.temporaryDirectory, named: "RepoKeyTests-\(UUID().uuidString)")
}

private func makeFolder(in dir: URL, named name: String) throws -> URL {
    let url = dir.appendingPathComponent(name, isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
