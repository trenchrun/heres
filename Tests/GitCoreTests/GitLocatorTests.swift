import Foundation
import Testing
import GitCore

@Suite struct GitLocatorTests {
    @Test func returnsTheFirstExecutableCandidate() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let missing = dir.appendingPathComponent("missing")
        let first = try makeFile(in: dir, named: "first", permissions: 0o755)
        let second = try makeFile(in: dir, named: "second", permissions: 0o755)

        let git = try GitLocator.find(candidates: [missing, first, second])

        #expect(git == first)
    }

    @Test func skipsNonExecutableFilesAndDirectories() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let plain = try makeFile(in: dir, named: "plain", permissions: 0o644)
        let folder = dir.appendingPathComponent("folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let executable = try makeFile(in: dir, named: "executable", permissions: 0o755)

        let git = try GitLocator.find(candidates: [plain, folder, executable])

        #expect(git == executable)
    }

    @Test func throwsGitNotFoundListingTheSearchedPaths() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let missing = dir.appendingPathComponent("missing")
        let plain = try makeFile(in: dir, named: "plain", permissions: 0o644)

        #expect(throws: GitError.gitNotFound(searched: [missing.path, plain.path])) {
            try GitLocator.find(candidates: [missing, plain])
        }
    }
}

private func makeTemporaryDirectory() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitLocatorTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private func makeFile(in dir: URL, named name: String, permissions: Int) throws -> URL {
    let url = dir.appendingPathComponent(name)
    guard FileManager.default.createFile(atPath: url.path, contents: Data(), attributes: [.posixPermissions: permissions]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    return url
}
