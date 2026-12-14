import Foundation
import Testing
import GitCore

private func withVersionsFile(_ contents: String?, _ body: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-kept-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("versions.json")
    if let contents { try Data(contents.utf8).write(to: url) }
    try body(url)
}

private func stored(_ url: URL) throws -> [String: JSONValue] {
    try JSONDecoder().decode([String: JSONValue].self, from: Data(contentsOf: url))
}

@Suite struct KeptFoldersTests {
    @Test func theFileIsVersionsJSONBesideTheStateFile() {
        let url = KeptFolders.fileURL(besides: URL(fileURLWithPath: "/tmp/heres/selection.json"))

        #expect(url == URL(fileURLWithPath: "/tmp/heres/versions.json"))
    }

    @Test func aMissingFileKeepsNoRepository() throws {
        try withVersionsFile(nil) { url in
            let kept = try KeptFolders.read(from: url)

            #expect(kept.repositories == [])
            #expect(kept.keepsVersions(commonDir: "/a/.git") == false)
        }
    }

    @Test func aFileWithRepositoriesReads() throws {
        try withVersionsFile(#"{"version":1,"repositories":["/b/.git","/a/.git"]}"#) { url in
            let kept = try KeptFolders.read(from: url)

            #expect(kept.repositories == ["/a/.git", "/b/.git"])
            #expect([kept.keepsVersions(commonDir: "/a/.git"), kept.keepsVersions(commonDir: "/b/.git/"), kept.keepsVersions(commonDir: "/c/.git")]
                == [true, true, false])
        }
    }

    @Test func turningOnCreatesTheFolderAndWritesTheRepository() throws {
        try withVersionsFile(nil) { url in
            let nested = url.deletingLastPathComponent().appendingPathComponent("missing/versions.json")

            let written = try KeptFolders.set(true, commonDir: "/a/.git", in: nested)

            #expect(written.keepsVersions(commonDir: "/a/.git"))
            #expect(try String(contentsOf: nested, encoding: .utf8) == #"{"repositories":["/a/.git"],"version":1}"#)
            #expect(try KeptFolders.read(from: nested) == written)
        }
    }

    @Test func turningOnTwiceListsTheRepositoryOnceAndKeepsTheOthersSorted() throws {
        try withVersionsFile(#"{"version":1,"repositories":["/c/.git"]}"#) { url in
            try KeptFolders.set(true, commonDir: "/b/.git", in: url)
            let written = try KeptFolders.set(true, commonDir: "/b/.git", in: url)

            #expect(written.repositories == ["/b/.git", "/c/.git"])
            #expect(try stored(url)["repositories"] == .array([.string("/b/.git"), .string("/c/.git")]))
        }
    }

    @Test func turningOffRemovesOnlyThatRepository() throws {
        try withVersionsFile(#"{"version":1,"repositories":["/a/.git","/b/.git"]}"#) { url in
            let written = try KeptFolders.set(false, commonDir: "/a/.git", in: url)

            #expect(written.repositories == ["/b/.git"])
            #expect(try stored(url) == ["version": .number(1), "repositories": .array([.string("/b/.git")])])
        }
    }

    @Test func turningOffARepositoryNotListedLeavesTheOthers() throws {
        try withVersionsFile(#"{"version":1,"repositories":["/b/.git"]}"#) { url throws in
            #expect(try KeptFolders.set(false, commonDir: "/a/.git", in: url).repositories == ["/b/.git"])
        }
    }

    @Test func aSymlinkedCommonDirReachesTheSameRepository() throws {
        try withVersionsFile(nil) { url in
            let folder = url.deletingLastPathComponent()
            let repo = folder.appendingPathComponent("repo/.git", isDirectory: true)
            try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
            let link = folder.appendingPathComponent("link")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: repo.deletingLastPathComponent())

            let written = try KeptFolders.set(true, commonDir: link.path + "/.git", in: url)

            #expect(written.repositories == [RepoKey(root: repo.path).path])
            #expect(written.keepsVersions(commonDir: repo.path + "/"))
            #expect(try KeptFolders.set(false, commonDir: repo.path, in: url).repositories == [])
        }
    }

    @Test func aWriteKeepsUnknownKeys() throws {
        try withVersionsFile(#"{"version":1,"limit":"none","repositories":[]}"#) { url in
            try KeptFolders.set(true, commonDir: "/a/.git", in: url)

            #expect(try stored(url) == ["version": .number(1), "limit": .string("none"), "repositories": .array([.string("/a/.git")])])
        }
    }

    @Test(arguments: [
        ("not json", nil, "expected a JSON object"),
        (#"{"repositories":[]}"#, "version", "is missing"),
        (#"{"version":2,"repositories":[]}"#, "version", "2 isn't one this version of Heres reads"),
        (#"{"version":"1"}"#, "version", "expected a whole number"),
        (#"{"version":1,"repositories":{"/a/.git":true}}"#, "repositories", "expected an array of paths"),
        (#"{"version":1,"repositories":["/a/.git",1]}"#, "repositories", "expected an array of paths"),
        (#"{"version":1,"repositories":null}"#, "repositories", "expected an array of paths"),
    ] as [(String, String?, String)])
    func aWrongTypeOrAHigherVersionIsAnErrorNamingTheKeyAndTheFile(text: String, key: String?, reason: String) throws {
        try withVersionsFile(text) { url in
            let field = key.map { "\($0) in \(url.path)" } ?? url.path

            #expect(throws: GitError.invalidRequest(field: field, reason: reason)) { try KeptFolders.read(from: url) }
        }
    }

    @Test func aWriteToAnUnreadableFileFailsWithoutWriting() throws {
        try withVersionsFile(#"{"version":2,"repositories":[]}"#) { url throws in
            #expect(throws: GitError.invalidRequest(field: "version in \(url.path)", reason: "2 isn't one this version of Heres reads")) {
                try KeptFolders.set(true, commonDir: "/a/.git", in: url)
            }
            #expect(try String(contentsOf: url, encoding: .utf8) == #"{"version":2,"repositories":[]}"#)
        }
    }
}
