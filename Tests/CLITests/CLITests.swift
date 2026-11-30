import Foundation
import Testing
@testable import gitview_cli

@Suite struct ParseTests {
    @Test func noArgumentsOpenTheCurrentFolder() throws {
        #expect(try CLI.parse([]) == .open(path: ".", commit: nil, file: nil))
    }

    @Test func aPathOpensThatFolder() throws {
        #expect(try CLI.parse(["../other"]) == .open(path: "../other", commit: nil, file: nil))
    }

    @Test func commitAndFileTakeTheNextArgument() throws {
        #expect(try CLI.parse(["--commit", "HEAD~2", "--file", "src/a.txt"]) == .open(path: ".", commit: "HEAD~2", file: "src/a.txt"))
    }

    @Test func optionsAndThePathComeInAnyOrder() throws {
        let expected = CLICommand.open(path: "repo", commit: "v1", file: "a.txt")
        #expect(try CLI.parse(["repo", "--file", "a.txt", "--commit", "v1"]) == expected)
        #expect(try CLI.parse(["--file", "a.txt", "repo", "--commit", "v1"]) == expected)
    }

    @Test func anOptionValueMayStartWithADash() throws {
        #expect(try CLI.parse(["--commit", "HEAD", "--file", "-p"]) == .open(path: ".", commit: "HEAD", file: "-p"))
    }

    @Test(arguments: [["-h"], ["--help"], ["repo", "--help"]])
    func helpAsksForTheUsage(arguments: [String]) throws {
        #expect(try CLI.parse(arguments) == .help)
    }

    @Test(arguments: [["--verbose"], ["-x"], ["--commit=HEAD"], ["-"]])
    func anUnknownOptionIsAUsageError(arguments: [String]) {
        #expect(throws: UsageError.self) { try CLI.parse(arguments) }
    }

    @Test(arguments: [["--commit"], ["--commit", "HEAD", "--file"]])
    func aMissingOptionValueIsAUsageError(arguments: [String]) {
        #expect(throws: UsageError.self) { try CLI.parse(arguments) }
    }

    @Test(arguments: [["--commit", "a", "--commit", "b"], ["--commit", "a", "--file", "x", "--file", "y"]])
    func aRepeatedOptionIsAUsageError(arguments: [String]) {
        #expect(throws: UsageError.self) { try CLI.parse(arguments) }
    }

    @Test func aSecondPathIsAUsageError() {
        #expect(throws: UsageError.self) { try CLI.parse(["one", "two"]) }
    }

    @Test func aFileWithoutACommitIsAUsageError() {
        #expect(throws: UsageError(message: "--file requires --commit")) { try CLI.parse(["--file", "a.txt"]) }
    }
}

@Suite(Tree.Scope()) struct RepoPathTests {
    @Test func aRelativePathIsReadFromTheCurrentFolder() throws {
        let tree = try Tree.require()

        #expect(try CLI.repoPath("a.txt", currentDirectory: tree.root.appendingPathComponent("src"), root: tree.root).value == "src/a.txt")
        #expect(try CLI.repoPath("../Docs/Guide.md", currentDirectory: tree.root.appendingPathComponent("src"), root: tree.root).value == "Docs/Guide.md")
    }

    @Test func anAbsolutePathIgnoresTheCurrentFolder() throws {
        let tree = try Tree.require()
        let absolute = tree.root.appendingPathComponent("Docs/Guide.md").path

        #expect(try CLI.repoPath(absolute, currentDirectory: tree.directory, root: tree.root).value == "Docs/Guide.md")
    }

    @Test func aCurrentFolderReachedThroughASymlinkResolves() throws {
        let tree = try Tree.require()

        #expect(try CLI.repoPath("a.txt", currentDirectory: tree.directory.appendingPathComponent("src-link"), root: tree.root).value == "src/a.txt")
    }

    @Test(.enabled(if: Tree.caseInsensitive)) func aDifferentlyCasedPathTakesTheCaseOnDisk() throws {
        let tree = try Tree.require()
        let typed = tree.root.path + "/docs/GUIDE.md"

        #expect(try CLI.repoPath(typed, currentDirectory: tree.directory, root: tree.root).value == "Docs/Guide.md")
    }

    @Test func aMissingFileKeepsItsPathUnderTheFolderThatExists() throws {
        let tree = try Tree.require()

        #expect(try CLI.repoPath("src/deleted.txt", currentDirectory: tree.root, root: tree.root).value == "src/deleted.txt")
        #expect(try CLI.repoPath("gone/old.txt", currentDirectory: tree.root, root: tree.root).value == "gone/old.txt")
    }

    @Test func aSymlinkInTheRepoIsTheFileItself() throws {
        let tree = try Tree.require()

        #expect(try CLI.repoPath("hosts-link", currentDirectory: tree.root, root: tree.root).value == "hosts-link")
    }

    @Test(arguments: ["../outside.txt", "src/../../outside.txt", "/etc/hosts"])
    func aPathOutsideTheRepoIsAnError(argument: String) throws {
        let tree = try Tree.require()

        #expect(throws: CLIError.self) { try CLI.repoPath(argument, currentDirectory: tree.root, root: tree.root) }
    }

    @Test(arguments: [".", "src/..", ""])
    func theTopLevelIsAnError(argument: String) throws {
        let tree = try Tree.require()

        #expect(throws: CLIError.self) { try CLI.repoPath(argument, currentDirectory: tree.root, root: tree.root) }
    }

    @Test func theTopLevelAsAnAbsolutePathIsAnError() throws {
        let tree = try Tree.require()

        #expect(throws: CLIError.self) { try CLI.repoPath(tree.root.path, currentDirectory: tree.directory, root: tree.root) }
    }
}

private struct Tree: Sendable {
    @TaskLocal static var current: Tree?

    static let caseInsensitive =
        (try? FileManager.default.temporaryDirectory.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]))?.volumeSupportsCaseSensitiveNames == false

    let directory: URL, root: URL

    static func require() throws -> Tree {
        try #require(current, "RepoPathTests needs the Tree.Scope trait")
    }

    struct Scope: SuiteTrait, TestScoping {
        func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
            let files = FileManager.default
            let directory = files.temporaryDirectory.appendingPathComponent("gitview-cli-\(UUID().uuidString)", isDirectory: true)
            defer { try? files.removeItem(at: directory) }
            let root = directory.appendingPathComponent("repo", isDirectory: true)
            try files.createDirectory(at: root.appendingPathComponent("src"), withIntermediateDirectories: true)
            try files.createDirectory(at: root.appendingPathComponent("Docs"), withIntermediateDirectories: true)
            try Data("a\n".utf8).write(to: root.appendingPathComponent("src/a.txt"))
            try Data("guide\n".utf8).write(to: root.appendingPathComponent("Docs/Guide.md"))
            try Data("outside\n".utf8).write(to: directory.appendingPathComponent("outside.txt"))
            try files.createSymbolicLink(atPath: root.appendingPathComponent("hosts-link").path, withDestinationPath: "/etc/hosts")
            try files.createSymbolicLink(atPath: directory.appendingPathComponent("src-link").path, withDestinationPath: "repo/src")
            let resolved = try #require(realpath(root.path, nil))
            defer { free(resolved) }
            let tree = Tree(directory: directory, root: URL(fileURLWithPath: String(cString: resolved), isDirectory: true))
            try await Tree.$current.withValue(tree) { try await function() }
        }
    }
}
