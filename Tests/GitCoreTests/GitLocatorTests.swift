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

    @Test func developerDirNamingAFolderWithGitHoldsGit() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let folder = try makeDeveloperFolder(in: dir, named: "Developer")

        let tools = DeveloperTools(environment: ["DEVELOPER_DIR": folder.path], selectLink: dir.appendingPathComponent("link"), defaultFolders: [])

        #expect(tools.holdGit(fileManager: .default))
    }

    @Test func developerDirNamingAnAppLooksInItsContentsDeveloper() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = dir.appendingPathComponent("Xcode-beta.app")
        _ = try makeDeveloperFolder(in: app.appendingPathComponent("Contents"), named: "Developer")

        let tools = DeveloperTools(environment: ["DEVELOPER_DIR": app.path], selectLink: dir.appendingPathComponent("link"), defaultFolders: [])

        #expect(tools.holdGit(fileManager: .default))
    }

    @Test func developerDirWithoutGitRefusesEvenWhenADefaultFolderHoldsIt() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let empty = dir.appendingPathComponent("Empty")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        let fallback = try makeDeveloperFolder(in: dir, named: "CommandLineTools")

        let tools = DeveloperTools(
            environment: ["DEVELOPER_DIR": empty.path], selectLink: dir.appendingPathComponent("link"), defaultFolders: [fallback])

        #expect(!tools.holdGit(fileManager: .default))
    }

    @Test func anEmptyDeveloperDirIsIgnored() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fallback = try makeDeveloperFolder(in: dir, named: "CommandLineTools")

        let tools = DeveloperTools(environment: ["DEVELOPER_DIR": ""], selectLink: dir.appendingPathComponent("link"), defaultFolders: [fallback])

        #expect(tools.holdGit(fileManager: .default))
    }

    @Test func theSelectLinkToAFolderWithGitHoldsGit() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let folder = try makeDeveloperFolder(in: dir, named: "CommandLineTools")
        let link = dir.appendingPathComponent("xcode_select_link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)

        let tools = DeveloperTools(environment: [:], selectLink: link, defaultFolders: [])

        #expect(tools.holdGit(fileManager: .default))
    }

    @Test func aDanglingSelectLinkRefusesEvenWhenADefaultFolderHoldsGit() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fallback = try makeDeveloperFolder(in: dir, named: "CommandLineTools")
        let link = dir.appendingPathComponent("xcode_select_link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: dir.appendingPathComponent("Removed"))

        let tools = DeveloperTools(environment: [:], selectLink: link, defaultFolders: [fallback])

        #expect(!tools.holdGit(fileManager: .default))
    }

    @Test func withoutVariableOrLinkTheFirstDefaultFolderWithGitHoldsIt() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let first = try makeDeveloperFolder(in: dir, named: "Xcode")

        let tools = DeveloperTools(
            environment: [:], selectLink: dir.appendingPathComponent("link"), defaultFolders: [first, dir.appendingPathComponent("Missing")])

        #expect(tools.holdGit(fileManager: .default))
    }

    @Test func withoutVariableOrLinkTheSecondDefaultFolderHoldsGitWhenTheFirstLacksIt() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let second = try makeDeveloperFolder(in: dir, named: "CommandLineTools")

        let tools = DeveloperTools(
            environment: [:], selectLink: dir.appendingPathComponent("link"), defaultFolders: [dir.appendingPathComponent("Missing"), second])

        #expect(tools.holdGit(fileManager: .default))
    }

    @Test func noDefaultFolderWithGitRefuses() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let tools = DeveloperTools(
            environment: [:], selectLink: dir.appendingPathComponent("link"),
            defaultFolders: [dir.appendingPathComponent("Xcode"), dir.appendingPathComponent("CommandLineTools")])

        #expect(!tools.holdGit(fileManager: .default))
    }

    @Test func aNonExecutableGitRefuses() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let folder = try makeDeveloperFolder(in: dir, named: "CommandLineTools", gitPermissions: 0o644)

        let tools = DeveloperTools(environment: ["DEVELOPER_DIR": folder.path], selectLink: dir.appendingPathComponent("link"), defaultFolders: [])

        #expect(!tools.holdGit(fileManager: .default))
    }

    @Test(arguments: [true, false])
    func aHomebrewCandidateComesBeforeTheStubWhateverTheToolsHold(toolsHoldGit: Bool) throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let homebrew = try makeFile(in: dir, named: "homebrew-git", permissions: 0o755)
        let stub = try makeFile(in: dir, named: "stub-git", permissions: 0o755)
        let tools = try makeTools(in: dir, holdingGit: toolsHoldGit)

        let git = try GitLocator.find(candidates: [homebrew, stub], appleStub: stub, developerTools: tools)

        #expect(git == homebrew)
    }

    @Test func theStubIsReturnedWhenTheToolsHoldGit() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let stub = try makeFile(in: dir, named: "stub-git", permissions: 0o755)
        let tools = try makeTools(in: dir, holdingGit: true)

        let git = try GitLocator.find(candidates: [dir.appendingPathComponent("homebrew-git"), stub], appleStub: stub, developerTools: tools)

        #expect(git == stub)
    }

    @Test func onlyTheStubWithoutToolsThrowsDeveloperToolsMissing() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let stub = try makeFile(in: dir, named: "stub-git", permissions: 0o755)
        let tools = try makeTools(in: dir, holdingGit: false)

        #expect(throws: GitError.developerToolsMissing) {
            try GitLocator.find(candidates: [dir.appendingPathComponent("homebrew-git"), stub], appleStub: stub, developerTools: tools)
        }
    }

    @Test func aMissingStubThrowsGitNotFound() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let homebrew = dir.appendingPathComponent("homebrew-git")
        let stub = dir.appendingPathComponent("stub-git")
        let tools = try makeTools(in: dir, holdingGit: false)

        #expect(throws: GitError.gitNotFound(searched: [homebrew.path, stub.path])) {
            try GitLocator.find(candidates: [homebrew, stub], appleStub: stub, developerTools: tools)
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

private func makeDeveloperFolder(in dir: URL, named name: String, gitPermissions: Int = 0o755) throws -> URL {
    let folder = dir.appendingPathComponent(name)
    let bin = folder.appendingPathComponent("usr/bin")
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    _ = try makeFile(in: bin, named: "git", permissions: gitPermissions)
    return folder
}

private func makeTools(in dir: URL, holdingGit: Bool) throws -> DeveloperTools {
    let folder = holdingGit ? try makeDeveloperFolder(in: dir, named: "CommandLineTools") : dir.appendingPathComponent("CommandLineTools")
    return DeveloperTools(environment: [:], selectLink: dir.appendingPathComponent("xcode_select_link"), defaultFolders: [folder])
}
