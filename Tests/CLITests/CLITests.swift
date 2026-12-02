import Foundation
import GitCore
import Testing
@testable import heres_cli

@Suite struct ParseTests {
    @Test func noArgumentsOpenTheCurrentFolder() throws {
        #expect(try CLI.parse([]) == open())
    }

    @Test func aPathOpensThatFolder() throws {
        #expect(try CLI.parse(["../other"]) == open("../other"))
    }

    @Test func commitAndFileTakeTheNextArgument() throws {
        #expect(try CLI.parse(["--commit", "HEAD~2", "--file", "src/a.txt"]) == open(commit: "HEAD~2", file: "src/a.txt"))
    }

    @Test func optionsAndThePathComeInAnyOrder() throws {
        let expected = open("repo", commit: "v1", file: "a.txt")
        #expect(try CLI.parse(["repo", "--file", "a.txt", "--commit", "v1"]) == expected)
        #expect(try CLI.parse(["--file", "a.txt", "repo", "--commit", "v1"]) == expected)
    }

    @Test func linesAreNewLinesInTheFile() throws {
        let expected = try open(commit: "HEAD", file: "a.txt", lines: LineRange(side: .new, start: 40, end: 58))
        #expect(try CLI.parse(["--commit", "HEAD", "--file", "a.txt", "--lines", "40-58"]) == expected)
    }

    @Test func sideOldMakesThemOldLines() throws {
        let expected = try open(commit: "HEAD", file: "a.txt", lines: LineRange(side: .old, start: 40, end: 58))
        #expect(try CLI.parse(["--commit", "HEAD", "--file", "a.txt", "--lines", "40-58", "--side", "old"]) == expected)
        #expect(try CLI.parse(["--side", "old", "--lines", "40-58", "--file", "a.txt", "--commit", "HEAD"]) == expected)
    }

    @Test func oneLineReadsAsARangeOfOne() throws {
        let expected = try open(commit: "HEAD", file: "a.txt", lines: LineRange(side: .new, start: 7, end: 7))
        #expect(try CLI.parse(["--commit", "HEAD", "--file", "a.txt", "--lines", "7"]) == expected)
    }

    @Test func backgroundOpensInTheBackground() throws {
        #expect(try CLI.parse(["--background"]) == open(background: true))
        #expect(try CLI.parse(["repo", "--background", "--commit", "HEAD"]) == open("repo", commit: "HEAD", background: true))
    }

    @Test func anOptionValueMayStartWithADash() throws {
        #expect(try CLI.parse(["--commit", "HEAD", "--file", "-p"]) == open(commit: "HEAD", file: "-p"))
    }

    @Test(arguments: [["-h"], ["--help"], ["repo", "--help"], ["link", "--help"], ["link", "--background", "-h"], ["diff", "-h"], ["diff", "--file", "a", "--help"]])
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

    @Test(arguments: [
        ["--commit", "a", "--commit", "b"], ["--commit", "a", "--file", "x", "--file", "y"],
        ["--commit", "a", "--file", "x", "--lines", "1", "--lines", "2"],
        ["--commit", "a", "--file", "x", "--lines", "1", "--side", "old", "--side", "new"],
        ["--background", "--background"],
    ])
    func aRepeatedOptionIsAUsageError(arguments: [String]) {
        #expect(throws: UsageError.self) { try CLI.parse(arguments) }
    }

    @Test func aSecondPathIsAUsageError() {
        #expect(throws: UsageError.self) { try CLI.parse(["one", "two"]) }
    }

    @Test func aFileWithoutACommitIsAUsageError() {
        #expect(throws: UsageError(message: "--file requires --commit")) { try CLI.parse(["--file", "a.txt"]) }
    }

    @Test func linesWithoutAFileIsAUsageError() {
        #expect(throws: UsageError(message: "--lines requires --file")) { try CLI.parse(["--commit", "HEAD", "--lines", "3"]) }
    }

    @Test func aSideWithoutLinesIsAUsageError() {
        #expect(throws: UsageError(message: "--side requires --lines")) { try CLI.parse(["--commit", "HEAD", "--file", "a.txt", "--side", "old"]) }
    }

    @Test(arguments: [["--lines", "0"], ["--lines", "9-3"], ["--lines", "x"], ["--lines", "3", "--side", "both"]])
    func anInvalidLinesOrSideIsAUsageError(arguments: [String]) {
        #expect(throws: UsageError.self) { try CLI.parse(["--commit", "HEAD", "--file", "a.txt"] + arguments) }
    }

    @Test func linkAsTheFirstArgumentPrintsTheTargetsLink() throws {
        let expected = try CLICommand.link(OpenArguments(path: ".", commit: "HEAD", file: "a.txt", lines: LineRange(side: .new, start: 3, end: 3)))
        #expect(try CLI.parse(["link", "--commit", "HEAD", "--file", "a.txt", "--lines", "3"]) == expected)
    }

    @Test func linkAloneLinksTheCurrentFolder() throws {
        #expect(try CLI.parse(["link"]) == .link(OpenArguments(path: ".", commit: nil, file: nil, lines: nil)))
    }

    @Test func linkInTheBackgroundIsAUsageError() {
        #expect(throws: UsageError(message: "--background can't be used with link")) { try CLI.parse(["link", "--background"]) }
    }

    @Test func aFolderNamedLinkOpensWithAPathPrefix() throws {
        #expect(try CLI.parse(["./link"]) == open("./link"))
    }

    @Test func selectionAsTheFirstArgumentAsksForTheSelection() throws {
        #expect(try CLI.parse(["selection"]) == .selection)
    }

    @Test(arguments: [["selection", "repo"], ["selection", "--help"], ["selection", "selection"]])
    func selectionWithMoreArgumentsIsAUsageError(arguments: [String]) {
        #expect(throws: UsageError.self) { try CLI.parse(arguments) }
    }

    @Test func selectionWaitWaits600SecondsByDefault() throws {
        #expect(try CLI.parse(["selection", "--wait"]) == .waitForSend(timeout: 600))
    }

    @Test(arguments: ["1", "30", "3600"])
    func aTimeoutComesOnEitherSideOfWait(seconds: String) throws {
        let expected = CLICommand.waitForSend(timeout: Int(seconds)!)
        #expect(try CLI.parse(["selection", "--wait", "--timeout", seconds]) == expected)
        #expect(try CLI.parse(["selection", "--timeout", seconds, "--wait"]) == expected)
    }

    @Test func aTimeoutWithoutWaitIsAUsageError() {
        #expect(throws: UsageError(message: "--timeout requires --wait")) { try CLI.parse(["selection", "--timeout", "30"]) }
    }

    @Test(arguments: ["0", "3601", "x", "-5", "2.5"])
    func aTimeoutOutsideWholeSecondsFrom1To3600IsAUsageError(seconds: String) {
        #expect(throws: UsageError(message: "--timeout expects whole seconds from 1 to 3600")) {
            try CLI.parse(["selection", "--wait", "--timeout", seconds])
        }
    }

    @Test(arguments: [
        ["selection", "--wait", "--timeout"], ["selection", "--wait", "--wait"], ["selection", "--wait", "--timeout", "5", "--timeout", "6"],
        ["selection", "--wait", "repo"], ["selection", "--wait", "--help"],
    ])
    func aWaitWithAMissingRepeatedOrOtherArgumentIsAUsageError(arguments: [String]) {
        #expect(throws: UsageError.self) { try CLI.parse(arguments) }
    }

    @Test func aFolderNamedSelectionOpensWithAPathPrefix() throws {
        #expect(try CLI.parse(["./selection"]) == open("./selection"))
        #expect(try CLI.parse(["--commit", "HEAD", "selection"]) == open("selection", commit: "HEAD"))
    }

    @Test func hookAloneRunsThePromptHook() throws {
        #expect(try CLI.parse(["hook"]) == .hook)
    }

    @Test(arguments: [["hook", "x"], ["hook", "--help"]])
    func hookWithMoreArgumentsIsAUsageError(arguments: [String]) {
        #expect(throws: UsageError.self) { try CLI.parse(arguments) }
    }

    @Test func aFolderNamedHookOpensWithAPathPrefix() throws {
        #expect(try CLI.parse(["./hook"]) == open("./hook"))
    }

    @Test func aHookUsageErrorExits1SoThePromptGoesAhead() async {
        #expect(await CLI.run(["hook", "x"]) == 1)
    }

    @Test func diffAloneOpensTheUncommittedChanges() throws {
        #expect(try CLI.parse(["diff"]) == diff())
    }

    @Test func diffTakesAFileLinesAndSideWithoutACommit() throws {
        let expected = try diff(file: "a", lines: LineRange(side: .old, start: 3, end: 5))
        #expect(try CLI.parse(["diff", "--file", "a", "--lines", "3-5", "--side", "old"]) == expected)
        #expect(try CLI.parse(["diff", "--side", "old", "--lines", "3-5", "--file", "a"]) == expected)
    }

    @Test func diffLinesAreNewLinesByDefault() throws {
        #expect(try CLI.parse(["diff", "--file", "a", "--lines", "7"]) == diff(file: "a", lines: LineRange(side: .new, start: 7, end: 7)))
    }

    @Test func diffInTheBackgroundOpensInTheBackground() throws {
        #expect(try CLI.parse(["diff", "--background"]) == diff(background: true))
        #expect(try CLI.parse(["diff", "--file", "a", "--background"]) == diff(file: "a", background: true))
    }

    @Test func diffLinesWithoutAFileIsAUsageError() {
        #expect(throws: UsageError(message: "--lines requires --file")) { try CLI.parse(["diff", "--lines", "3"]) }
    }

    @Test func diffSideWithoutLinesIsAUsageError() {
        #expect(throws: UsageError(message: "--side requires --lines")) { try CLI.parse(["diff", "--file", "a", "--side", "old"]) }
    }

    @Test(arguments: [["--lines", "0"], ["--lines", "9-3"], ["--lines", "x"], ["--lines", "3", "--side", "both"]])
    func diffWithAnInvalidLinesOrSideIsAUsageError(arguments: [String]) {
        #expect(throws: UsageError.self) { try CLI.parse(["diff", "--file", "a.txt"] + arguments) }
    }

    @Test(arguments: ["x", ".", "../repo"])
    func diffWithAnArgumentIsAUsageError(argument: String) {
        #expect(throws: UsageError(message: "unexpected argument \(argument): heres diff opens the repository of the current folder")) {
            try CLI.parse(["diff", argument])
        }
    }

    @Test(arguments: ["--commit", "--verbose", "-"])
    func diffWithAnUnknownOptionIsAUsageError(option: String) {
        #expect(throws: UsageError(message: "unknown option \(option)")) { try CLI.parse(["diff", option, "HEAD"]) }
    }

    @Test(arguments: [
        ["diff", "--file", "a", "--file", "b"], ["diff", "--file", "a", "--lines", "1", "--lines", "2"],
        ["diff", "--file", "a", "--lines", "1", "--side", "old", "--side", "new"], ["diff", "--background", "--background"],
    ])
    func diffWithARepeatedOptionIsAUsageError(arguments: [String]) {
        #expect(throws: UsageError.self) { try CLI.parse(arguments) }
    }

    @Test(arguments: [["diff", "--file"], ["diff", "--file", "a", "--lines"]])
    func diffWithAMissingOptionValueIsAUsageError(arguments: [String]) {
        #expect(throws: UsageError.self) { try CLI.parse(arguments) }
    }

    @Test func aFolderNamedDiffOpensWithAPathPrefix() throws {
        #expect(try CLI.parse(["./diff"]) == open("./diff"))
        #expect(try CLI.parse(["--commit", "HEAD", "diff"]) == open("diff", commit: "HEAD"))
    }

    @Test func theUsageAndHelpDescribeDiff() {
        #expect(CLI.usage.contains("heres diff [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background]"))
        #expect(CLI.help.contains("heres diff opens the current folder's repository on its uncommitted changes"))
        #expect(CLI.help.contains("A folder named diff opens as ./diff."))
    }
}

private func open(_ path: String = ".", commit: String? = nil, file: String? = nil, lines: LineRange? = nil, background: Bool = false) -> CLICommand {
    .open(OpenArguments(path: path, commit: commit, file: file, lines: lines), background: background)
}

private func diff(file: String? = nil, lines: LineRange? = nil, background: Bool = false) -> CLICommand {
    .diff(DiffArguments(file: file, lines: lines), background: background)
}

@Suite struct PrintSelectionTests {
    @Test func aStoppedAppIsAnErrorEvenWithAFileLeft() throws {
        try withStateFile(validFile) { url in
            var output = ""
            #expect(throws: CLIError("Heres isn't running.")) { try CLI.printSelection(fileURL: url, isAppRunning: false, to: &output) }
            #expect(output.isEmpty)
        }
    }

    @Test func noFilePrintsTheEmptySnapshot() throws {
        try withStateFile(nil) { url in
            var output = ""
            try CLI.printSelection(fileURL: url, isAppRunning: true, to: &output)

            #expect(try JSONDecoder().decode(SelectionSnapshot.self, from: Data(output.utf8)) == SelectionSnapshot(windows: []))
            #expect(output.hasSuffix("}\n"))
        }
    }

    @Test func aVersion2FileIsAnErrorNamingTheFile() throws {
        try withStateFile(#"{"version":2,"windows":[]}"#) { url in
            var output = ""
            let error = #expect(throws: CLIError.self) { try CLI.printSelection(fileURL: url, isAppRunning: true, to: &output) }

            #expect(error?.message.contains(url.path) == true)
            #expect(error?.message.contains("expected version 1, got 2") == true)
            #expect(output.isEmpty)
        }
    }

    @Test func aFileWithACommonDirAndASendPrintsWithoutThem() throws {
        let window = #"{"commit":"\#(hashA)","commonDir":"\/tmp\/one\/.git","file":null,"lines":[],"parent":"empty","repo":"\/tmp\/one","#
            + #""sent":{"at":"2026-12-01T14:03:22Z","commit":"\#(hashA)","file":null,"id":"8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F","#
            + #""lines":[],"parent":"empty","truncated":false},"truncated":false}"#
        try withStateFile(#"{"version":1,"windows":[\#(window)]}"#) { url in
            var output = ""
            try CLI.printSelection(fileURL: url, isAppRunning: true, to: &output)

            let report = try SelectionReport(params: ["commit": .string(hashA), "parent": .string("empty"), "lines": .array([]), "truncated": .bool(false)])
            let printed = try JSONDecoder().decode(SelectionSnapshot.self, from: Data(output.utf8))
            #expect(printed == SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: report)]))
        }
    }

    @Test func aValidFilePrintsCompactOnOneLineWithSortedKeysAndPlainSlashes() throws {
        try withStateFile(validFile) { url in
            var output = ""
            try CLI.printSelection(fileURL: url, isAppRunning: true, to: &output)

            #expect(output == #"{"version":1,"windows":[{"commit":"\#(hashA)","file":{"oldPath":null,"path":"src/a.txt"},"#
                + #""lines":[{"kind":"+","new":4,"old":null,"text":"new"}],"parent":"\#(hashB)","repo":"/tmp/one","truncated":false,"#
                + #""uncommitted":false}]}"# + "\n")
        }
    }

    @Test func a400LineSelectionWithLongLinesPrintsWithin25000CharactersKeepingItsFirstLines() throws {
        let lines = (1...400).map { number in
            let text = "\(number) " + String(repeating: "x", count: 60)
            return JSONValue.object(["kind": .string("+"), "old": .null, "new": .number(Double(number)), "text": .string(text)])
        }
        let report = try SelectionReport(params: ["commit": .string(hashA), "parent": .string(hashB), "lines": .array(lines), "truncated": .bool(false)])
        let file = String(decoding: try JSONEncoder().encode(SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: report)])), as: UTF8.self)
        try withStateFile(file) { url in
            var output = ""
            try CLI.printSelection(fileURL: url, isAppRunning: true, to: &output)

            #expect(output.dropLast().utf16.count <= 25_000)
            #expect(output.firstIndex(of: "\n") == output.index(before: output.endIndex))
            let printed = try JSONDecoder().decode(SelectionSnapshot.self, from: Data(output.utf8)).windows
            let kept = printed.first?.report.lines.count ?? 0
            #expect(kept > 0 && kept < 400)
            #expect(printed == [WindowSelection(repo: "/tmp/one", report: report.prefix(lines: kept))])
        }
    }
}

private let hashA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
private let hashB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
private let validFile = #"{"version":1,"windows":[{"commit":"\#(hashA)","file":{"oldPath":null,"path":"src\/a.txt"},"#
    + #""lines":[{"kind":"+","new":4,"old":null,"text":"new"}],"parent":"\#(hashB)","repo":"\/tmp\/one","truncated":false}]}"#

private func withStateFile(_ contents: String?, _ body: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-selection-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("selection.json")
    if let contents { try Data(contents.utf8).write(to: url) }
    try body(url)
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
            let directory = files.temporaryDirectory.appendingPathComponent("heres-cli-\(UUID().uuidString)", isDirectory: true)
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
