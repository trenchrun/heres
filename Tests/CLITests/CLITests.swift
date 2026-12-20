import Foundation
import GitCore
import RepoBuilder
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

    @Test(arguments: [
        ["-h"], ["--help"], ["repo", "--help"], ["link", "--help"], ["link", "--background", "-h"], ["diff", "-h"], ["diff", "--file", "a", "--help"],
        ["diff", "main...feature", "-h"], ["diff", "a", "b", "c", "--help"], ["link", "diff", "a..b", "--help"], ["link", "diff", "-h"],
    ])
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
        #expect(try CLI.parse(["selection"]) == .selection(all: false))
    }

    @Test func selectionAllAsksForEveryWindow() throws {
        #expect(try CLI.parse(["selection", "--all"]) == .selection(all: true))
    }

    @Test(arguments: [
        (["selection", "--all", "--wait"], "--all can't be used with --wait or --timeout"),
        (["selection", "--wait", "--all"], "--all can't be used with --wait or --timeout"),
        (["selection", "--all", "--all"], "--all is given more than once"),
    ])
    func aMisusedSelectionAllIsAUsageErrorNamingIt(arguments: [String], message: String) {
        #expect(throws: UsageError(message: message)) { try CLI.parse(arguments) }
    }

    @Test func theUsageAndHelpDescribeSelection() {
        #expect(CLI.usage.contains("heres selection [--all | --wait [--timeout <seconds>]]"))
        #expect(CLI.help.contains("heres selection prints the commit, file and diff lines selected in one window"))
        #expect(CLI.help.contains("--all prints every worktree open in a window, the most recently shown first."))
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

    @Test(arguments: [
        (["main"], DiffRevisions.workingTree(base: "main", mergeBase: false)),
        (["--merge-base", "main"], .workingTree(base: "main", mergeBase: true)),
        (["main", "--merge-base"], .workingTree(base: "main", mergeBase: true)),
        (["main", "feature"], .commits(base: "main", head: "feature", mergeBase: false)),
        (["main..feature"], .commits(base: "main", head: "feature", mergeBase: false)),
        (["main...feature"], .commits(base: "main", head: "feature", mergeBase: true)),
        (["--merge-base", "main", "feature"], .commits(base: "main", head: "feature", mergeBase: true)),
        (["main", "--merge-base", "feature"], .commits(base: "main", head: "feature", mergeBase: true)),
    ])
    func diffRevisionsMapToTheirForm(arguments: [String], revisions: DiffRevisions) throws {
        #expect(try CLI.parse(["diff"] + arguments) == diff(revisions))
    }

    @Test(arguments: [
        ("main..", DiffRevisions.commits(base: "main", head: "HEAD", mergeBase: false)),
        ("..main", .commits(base: "HEAD", head: "main", mergeBase: false)),
        ("main...", .commits(base: "main", head: "HEAD", mergeBase: true)),
        ("...main", .commits(base: "HEAD", head: "main", mergeBase: true)),
    ])
    func anEmptySideOfARangeIsHEAD(argument: String, revisions: DiffRevisions) throws {
        #expect(try CLI.parse(["diff", argument]) == diff(revisions))
    }

    @Test(arguments: [
        ("v1.2..v1.3", DiffRevisions.commits(base: "v1.2", head: "v1.3", mergeBase: false)),
        ("v1.2...v1.3", .commits(base: "v1.2", head: "v1.3", mergeBase: true)),
        ("a....b", .commits(base: "a", head: ".b", mergeBase: true)),
    ])
    func aRangeSplitsAtItsFirstTwoDots(argument: String, revisions: DiffRevisions) throws {
        #expect(try CLI.parse(["diff", argument]) == diff(revisions))
    }

    @Test func diffRevisionsTakeAFileLinesAndBackground() throws {
        let expected = try diff(
            .commits(base: "main", head: "feature", mergeBase: true), file: "a", lines: LineRange(side: .old, start: 3, end: 5), background: true)
        #expect(try CLI.parse(["diff", "main...feature", "--file", "a", "--lines", "3-5", "--side", "old", "--background"]) == expected)
    }

    @Test(arguments: [
        (["a", "b", "c"], "only two revisions may be given"),
        (["a..b", "c"], "a..b can't be given with another revision"),
        (["c", "a...b"], "a...b can't be given with another revision"),
        (["--merge-base"], "--merge-base needs one or two revisions"),
        (["--merge-base", "a..b"], "--merge-base takes one or two revisions, not the range a..b"),
        (["a...b", "--merge-base"], "--merge-base takes one or two revisions, not the range a...b"),
        (["--merge-base", "--merge-base", "a"], "--merge-base is given more than once"),
        ([".."], ".. needs a revision on at least one side"),
        (["..."], "... needs a revision on at least one side"),
    ])
    func aMisusedRevisionIsAUsageError(arguments: [String], message: String) {
        #expect(throws: UsageError(message: message)) { try CLI.parse(["diff"] + arguments) }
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
        #expect(CLI.usage.contains(
            "heres diff [<rev> | <a> <b> | <a>..<b> | <a>...<b>] [--merge-base] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background]"))
        #expect(CLI.help.contains("heres diff opens the current folder's repository on its uncommitted changes"))
        #expect(CLI.help.contains("A folder named diff opens as ./diff."))
    }

    @Test(arguments: [
        (["a", "b"], DiffRevisions.commits(base: "a", head: "b", mergeBase: false)),
        (["a..b"], .commits(base: "a", head: "b", mergeBase: false)),
        (["a...b"], .commits(base: "a", head: "b", mergeBase: true)),
        (["--merge-base", "a", "b"], .commits(base: "a", head: "b", mergeBase: true)),
    ])
    func linkDiffPrintsACommitRangesLink(arguments: [String], revisions: DiffRevisions) throws {
        #expect(try CLI.parse(["link", "diff"] + arguments) == .linkDiff(DiffArguments(revisions: revisions, file: nil, lines: nil)))
    }

    @Test func linkDiffTakesAFileAndLines() throws {
        let expected = try CLICommand.linkDiff(
            DiffArguments(revisions: .commits(base: "main", head: "HEAD", mergeBase: true), file: "a", lines: LineRange(side: .new, start: 4, end: 9)))
        #expect(try CLI.parse(["link", "diff", "main...", "--file", "a", "--lines", "4-9"]) == expected)
    }

    @Test(arguments: [[], ["HEAD~1"], ["--merge-base", "main"], ["--file", "a"]])
    func linkDiffWithoutTwoCommitsIsAUsageError(arguments: [String]) {
        let message = "heres link diff needs a range between two commits, such as main...feature: uncommitted changes get no links, since their lines move"
        #expect(throws: UsageError(message: message)) { try CLI.parse(["link", "diff"] + arguments) }
    }

    @Test func linkDiffInTheBackgroundIsAUsageError() {
        #expect(throws: UsageError(message: "--background can't be used with link")) { try CLI.parse(["link", "diff", "a..b", "--background"]) }
    }

    @Test func aFolderNamedDiffIsLinkedWithAPathPrefix() throws {
        #expect(try CLI.parse(["link", "./diff"]) == .link(OpenArguments(path: "./diff", commit: nil, file: nil, lines: nil)))
        #expect(try CLI.parse(["link", "--commit", "HEAD", "diff"]) == .link(OpenArguments(path: "diff", commit: "HEAD", file: nil, lines: nil)))
    }

    @Test func theUsageDescribesLinkDiff() {
        #expect(CLI.usage.contains("heres link diff (<a> <b> | <a>..<b> | <a>...<b>) [--merge-base] [--file <path>] [--lines <n>[-<m>]] [--side old|new]"))
    }

    @Test(arguments: [
        (["notes"], CLICommand.notes(file: nil, background: false)),
        (["notes", "-"], .notes(file: "-", background: false)),
        (["notes", "set.json"], .notes(file: "set.json", background: false)),
        (["notes", "--background", "set.json"], .notes(file: "set.json", background: true)),
        (["notes", "-", "--background"], .notes(file: "-", background: true)),
        (["notes", "--keep"], .notes(file: nil, background: false, keep: true)),
        (["notes", "set.json", "--keep"], .notes(file: "set.json", background: false, keep: true)),
    ])
    func notesReadsAFileOrStdin(arguments: [String], command: CLICommand) throws {
        #expect(try CLI.parse(arguments) == command)
    }

    @Test(arguments: [["notes", "-h"], ["notes", "--help"], ["notes", "set.json", "--help"], ["notes", "--background", "-h"]])
    func notesHelpAsksForTheUsage(arguments: [String]) throws {
        #expect(try CLI.parse(arguments) == .help)
    }

    @Test(arguments: [
        (["notes", "a.json", "b.json"], "only one file may be given"),
        (["notes", "-", "set.json"], "only one file may be given"),
        (["notes", "--background", "--background"], "--background is given more than once"),
        (["notes", "--file", "a.json"], "unknown option --file"),
        (["notes", "-x"], "unknown option -x"),
        (["notes", "--keep", "--keep"], "--keep is given more than once"),
        (["notes", "--keep", "--background"], "--keep and --background can't be combined"),
        (["notes", "--background", "set.json", "--keep"], "--keep and --background can't be combined"),
    ])
    func aMisusedNotesArgumentIsAUsageError(arguments: [String], message: String) {
        #expect(throws: UsageError(message: message)) { try CLI.parse(arguments) }
    }

    @Test func aFolderNamedNotesOpensWithAPathPrefix() throws {
        #expect(try CLI.parse(["./notes"]) == open("./notes"))
        #expect(try CLI.parse(["--commit", "HEAD", "notes"]) == open("notes", commit: "HEAD"))
    }

    @Test func theUsageAndHelpDescribeNotes() {
        #expect(CLI.usage.contains("heres notes [--background | --keep] [<file> | -]"))
        #expect(CLI.help.contains("heres notes reads a note set as JSON"))
        #expect(CLI.help.contains("--keep keeps the notes with their commit instead of showing them"))
        #expect(CLI.help.contains("A folder named notes opens as ./notes."))
    }

    @Test func reviewAsTheFirstArgumentPrintsTheReviews() throws {
        #expect(try CLI.parse(["review"]) == .review(all: false))
    }

    @Test func reviewAllPrintsEverySentComment() throws {
        #expect(try CLI.parse(["review", "--all"]) == .review(all: true))
    }

    @Test(arguments: [
        (["review", "--wait"], 600), (["review", "--wait", "--timeout", "1"], 1), (["review", "--timeout", "3600", "--wait"], 3600),
    ])
    func reviewWaitWaitsForTheNextSendReview(arguments: [String], seconds: Int) throws {
        #expect(try CLI.parse(arguments) == .waitForReview(timeout: seconds))
    }

    @Test(arguments: [
        (["review", "repo"], "review takes only --all, --wait and --timeout <seconds>"),
        (["review", "--help"], "review takes only --all, --wait and --timeout <seconds>"),
        (["review", "--wait", "repo"], "review takes only --all, --wait and --timeout <seconds>"),
        (["review", "--all", "--timeout", "5"], "--all can't be used with --wait or --timeout"),
        (["review", "--all", "--wait", "--timeout", "5"], "--all can't be used with --wait or --timeout"),
        (["review", "--all", "--all"], "--all is given more than once"),
        (["review", "--wait", "--wait"], "--wait is given more than once"),
        (["review", "--wait", "--timeout"], "--timeout needs a value"),
        (["review", "--wait", "--timeout", "5", "--timeout", "6"], "--timeout is given more than once"),
        (["review", "--timeout", "30"], "--timeout requires --wait"),
        (["review", "--wait", "--timeout", "0"], "--timeout expects whole seconds from 1 to 3600"),
        (["review", "--wait", "--timeout", "3601"], "--timeout expects whole seconds from 1 to 3600"),
    ])
    func aMisusedReviewArgumentIsAUsageError(arguments: [String], message: String) {
        #expect(throws: UsageError(message: message)) { try CLI.parse(arguments) }
    }

    @Test func aFolderNamedReviewOpensWithAPathPrefix() throws {
        #expect(try CLI.parse(["./review"]) == open("./review"))
        #expect(try CLI.parse(["--commit", "HEAD", "review"]) == open("review", commit: "HEAD"))
    }

    @Test func theUsageAndHelpDescribeReview() {
        #expect(CLI.usage.contains("heres review [--all | --wait [--timeout <seconds>]]"))
        #expect(CLI.help.contains("heres review prints the reviews"))
        #expect(CLI.help.contains("--all prints every sent comment with its reply"))
        #expect(CLI.help.contains("heres review --wait waits for the next review"))
        #expect(CLI.help.contains("A folder named review opens as ./review."))
    }

    @Test(arguments: [
        (["review", "reply"], CLICommand.reviewReply(file: nil)),
        (["review", "reply", "-"], .reviewReply(file: "-")),
        (["review", "reply", "replies.json"], .reviewReply(file: "replies.json")),
    ])
    func reviewReplyReadsAFileOrStdin(arguments: [String], command: CLICommand) throws {
        #expect(try CLI.parse(arguments) == command)
    }

    @Test(arguments: [["review", "reply", "-h"], ["review", "reply", "replies.json", "--help"]])
    func reviewReplyHelpAsksForTheUsage(arguments: [String]) throws {
        #expect(try CLI.parse(arguments) == .help)
    }

    @Test(arguments: [
        (["review", "reply", "a.json", "b.json"], "review reply takes one file, or - for stdin"),
        (["review", "reply", "-", "a.json"], "review reply takes one file, or - for stdin"),
        (["review", "reply", "--background"], "unknown option --background"),
        (["review", "reply", "a.json", "-x"], "unknown option -x"),
    ])
    func aMisusedReviewReplyArgumentIsAUsageError(arguments: [String], message: String) {
        #expect(throws: UsageError(message: message)) { try CLI.parse(arguments) }
    }

    @Test func theUsageAndHelpDescribeReviewReply() {
        #expect(CLI.usage.contains("heres review reply [<file> | -]"))
        #expect(CLI.help.contains("heres review reply reads replies to a review's comments as JSON"))
    }

    @Test func mcpAloneServesTheTools() throws {
        #expect(try CLI.parse(["mcp"]) == .mcp)
    }

    @Test(arguments: [["mcp", "-h"], ["mcp", "--help"]])
    func mcpHelpAsksForTheUsage(arguments: [String]) throws {
        #expect(try CLI.parse(arguments) == .help)
    }

    @Test(arguments: [["mcp", "extra"], ["mcp", "--background"]])
    func mcpWithAnotherArgumentIsAUsageError(arguments: [String]) {
        #expect(throws: UsageError(message: "mcp takes no arguments")) { try CLI.parse(arguments) }
    }

    @Test func aFolderNamedMcpOpensWithAPathPrefix() throws {
        #expect(try CLI.parse(["./mcp"]) == open("./mcp"))
    }

    @Test func pluginPathPrintsThePluginFolder() throws {
        #expect(try CLI.parse(["plugin", "path"]) == .pluginPath)
    }

    @Test(arguments: [["plugin", "-h"], ["plugin", "--help"], ["plugin", "path", "--help"]])
    func pluginHelpAsksForTheUsage(arguments: [String]) throws {
        #expect(try CLI.parse(arguments) == .help)
    }

    @Test(arguments: [["plugin"], ["plugin", "x"], ["plugin", "path", "extra"]])
    func pluginWithoutPathAloneIsAUsageError(arguments: [String]) {
        #expect(throws: UsageError(message: "plugin takes one subcommand, path")) { try CLI.parse(arguments) }
    }

    @Test func aFolderNamedPluginOpensWithAPathPrefix() throws {
        #expect(try CLI.parse(["./plugin"]) == open("./plugin"))
    }

    @Test func theUsageAndHelpDescribePluginPath() {
        #expect(CLI.usage.contains("heres plugin path"))
        #expect(CLI.help.contains("heres plugin path prints"))
        #expect(CLI.help.contains("A folder named plugin opens as ./plugin."))
    }

    @Test func theUsageAndHelpDescribeMcp() {
        #expect(CLI.usage.contains("heres mcp"))
        #expect(CLI.help.contains("heres mcp serves"))
        #expect(CLI.help.contains("A folder named mcp opens as ./mcp."))
    }

    @Test func worktreesPrintsTheOverviewCompactOrWhole() throws {
        #expect(try CLI.parse(["worktrees"]) == .worktrees(all: false))
        #expect(try CLI.parse(["worktrees", "--all"]) == .worktrees(all: true))
    }

    @Test(arguments: [["worktrees", "-h"], ["worktrees", "--all", "--help"]])
    func worktreesHelpAsksForTheUsage(arguments: [String]) throws {
        #expect(try CLI.parse(arguments) == .help)
    }

    @Test(arguments: [
        (["worktrees", "--wait"], "worktrees takes only --all"), (["worktrees", "extra"], "worktrees takes only --all"),
        (["worktrees", "--all", "--all"], "--all is given more than once"),
    ])
    func aMisusedWorktreesArgumentIsAUsageErrorExiting2(arguments: [String], message: String) async {
        #expect(throws: UsageError(message: message)) { try CLI.parse(arguments) }
        #expect(await CLI.run(arguments) == 2)
    }

    @Test func aFolderNamedWorktreesOpensWithAPathPrefix() throws {
        #expect(try CLI.parse(["./worktrees"]) == open("./worktrees"))
    }

    @Test func theUsageAndHelpDescribeWorktrees() {
        #expect(CLI.usage.contains("heres worktrees [--all]"))
        #expect(CLI.help.contains("heres worktrees prints the current folder's repository's worktrees"))
        #expect(CLI.help.contains("A folder named worktrees opens as ./worktrees."))
    }
}

@Suite struct WorktreesCommandTests {
    @Test func aRunInALinkedWorktreePrintsTheCompactOverviewNamingIt() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("a.txt", "one\n")
        _ = try builder.commit("Initial commit")
        let folder = try builder.addWorktree(branch: "feature")
        try builder.builder(forWorktree: folder).write("b.txt", "two\n")
        let resolved = try #require(realpath(folder.path, nil))
        defer { free(resolved) }

        let output = try await CLI.worktrees(in: folder, all: false, limit: AgentSettings.defaults.sizeLimit)

        guard case .object(let printed) = try JSONDecoder().decode(JSONValue.self, from: Data(output.utf8)),
              case .array(let worktrees)? = printed["worktrees"], worktrees.count == 2, case .object(var linked) = worktrees[1]
        else { Issue.record("expected two worktrees in \(output)"); return }
        guard case .string? = linked.removeValue(forKey: "lastActivity") else { Issue.record("expected a lastActivity time in \(output)"); return }
        #expect(printed["base"] == .string("main"))
        #expect(linked == [
            "path": .string(String(cString: resolved)), "branch": .string("feature"), "ahead": .number(0), "behind": .number(0), "files": .number(1),
            "merged": .bool(true), "uncommitted": .number(1),
        ])
    }

    @Test func aRunOutsideARepositoryFailsWithGitsMessage() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-worktrees-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        await #expect(throws: CLIError("\(directory.path) isn't in a Git repository.")) {
            try await CLI.worktrees(in: directory, all: false, limit: AgentSettings.defaults.sizeLimit)
        }
    }
}

@Suite struct FolderHistoryCommandTests {
    @Test func reviewInAFolderInsideAFolderWithAHistoryReadsThatHistory() async throws {
        let scene = try await HistoryScene()
        defer { scene.remove() }

        let commonDir = try await CLI.reviewCommonDir(folder: scene.subfolder, isAppRunning: true, histories: scene.histories)

        #expect(commonDir == scene.client.repo.commonDir)
    }

    @Test func worktreesInAFolderInsideAFolderWithAHistoryPrintTheFolderAtItsNewestVersion() async throws {
        let scene = try await HistoryScene()
        defer { scene.remove() }

        let output = try await CLI.worktrees(in: scene.subfolder, all: true, limit: AgentSettings.defaults.sizeLimit, histories: scene.histories)

        guard case .object(let printed) = try JSONDecoder().decode(JSONValue.self, from: Data(output.utf8)),
              case .array(let worktrees)? = printed["worktrees"], worktrees.count == 1, case .object(let folder) = worktrees[0]
        else { Issue.record("expected one worktree in \(output)"); return }
        #expect(printed["commonDir"] == .string(scene.client.repo.commonDir))
        #expect(folder["path"] == .string(scene.client.repo.root))
        #expect(folder["head"] == .string(try #require(try await scene.client.resolveCommit(Revision("HEAD"))).value))
    }
}

private struct HistoryScene {
    let directory: URL, histories: URL, subfolder: URL, client: GitClient

    init() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-cli-history-\(UUID().uuidString)", isDirectory: true)
        let folder = directory.appendingPathComponent("Book", isDirectory: true)
        histories = directory.appendingPathComponent("histories", isDirectory: true)
        subfolder = folder.appendingPathComponent("chapters", isDirectory: true)
        try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
        try Data("one\n".utf8).write(to: subfolder.appendingPathComponent("one.md"))
        let environment = ProcessInfo.processInfo.environment.merging(["HOME": directory.path, "XDG_CONFIG_HOME": directory.path]) { $1 }
        let runner = GitRunner(git: try GitLocator.find(), environment: environment)
        client = try await FolderHistory.create(for: folder, in: histories, runner: runner, at: Date(timeIntervalSince1970: 0))
    }

    func remove() {
        try? FileManager.default.removeItem(at: directory)
    }
}

private let pngBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + Data(repeating: 1, count: 16)
private let jpegBytes = Data([0xFF, 0xD8, 0xFF, 0xE0]) + Data(repeating: 2, count: 16)

private func keptInput(_ notes: [(commit: String, image: String?)], title: String? = nil) -> NotesInput {
    NotesInput(title: title, notes: notes.enumerated().map { index, note in
        NoteInput(place: .commit(note.commit), file: nil, lines: nil, text: "Note \(index + 1).", image: note.image)
    })
}

@Suite struct ReadImagesTests {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-images-\(UUID().uuidString)", isDirectory: true)

    private func write(_ data: Data, as name: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    @Test func relativeAndAbsolutePathsAreReadKeyedByNoteIndex() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = try write(pngBytes, as: "screen.png")
        let absolute = try write(jpegBytes, as: "email.jpg")

        let images = try CLI.readImages(
            keptInput([("HEAD", "screen.png"), ("HEAD", nil), ("HEAD", absolute.path)]), currentDirectory: directory)

        #expect(images == [0: pngBytes, 2: jpegBytes])
    }

    @Test func aRelativePathWithoutACurrentDirectoryIsRefused() {
        #expect(throws: NotesInputError(message: "notes[0].image: expected an absolute path")) {
            try CLI.readImages(keptInput([("HEAD", "screen.png")]), currentDirectory: nil)
        }
    }

    @Test func aMissingFileCantBeRead() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        #expect(throws: NotesInputError(message: "notes[1].image: missing.png couldn't be read: No such file or directory")) {
            try CLI.readImages(keptInput([("HEAD", nil), ("HEAD", "missing.png")]), currentDirectory: directory)
        }
    }

    @Test func aTextFileIsntAnImage() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = try write(Data("not a picture".utf8), as: "notes.txt")

        #expect(throws: NotesInputError(message: "notes[0].image: notes.txt isn't a PNG or JPEG image")) {
            try CLI.readImages(keptInput([("HEAD", "notes.txt")]), currentDirectory: directory)
        }
    }

    @Test func anImageOf10MiBIsReadAndOneByteMoreRefused() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let limit = pngBytes + Data(count: NoteImage.maxBytes - pngBytes.count)
        _ = try write(limit, as: "limit.png")
        _ = try write(limit + Data([0]), as: "big.png")

        #expect(try CLI.readImages(keptInput([("HEAD", "limit.png")]), currentDirectory: directory)[0]?.count == NoteImage.maxBytes)
        #expect(throws: NotesInputError(message: "notes[0].image: big.png is over 10 MiB")) {
            try CLI.readImages(keptInput([("HEAD", "big.png")]), currentDirectory: directory)
        }
    }
}

@Suite struct KeepNotesTests {
    private static let now = Date(timeIntervalSince1970: 1_766_160_000.5)

    private struct Scene {
        let builder: RepoBuilder, stateFile: URL, first: String, second: String

        init() throws {
            builder = try RepoBuilder()
            try builder.write("a.txt", "one\n")
            first = try builder.commit("Initial commit")
            try builder.write("a.txt", "two\n")
            second = try builder.commit("Edit a")
            stateFile = builder.directory.appendingPathComponent("state/selection.json")
        }

        var store: URL { VersionNotes.folder(besides: stateFile) }
        var commonDir: String { builder.root.appendingPathComponent(".git").path }

        func keep(_ input: NotesInput, images: [Int: Data] = [:], in folder: URL? = nil) async throws(KeepFailure) -> String {
            let repo: CLI.Repo
            do throws(CLIError) { repo = try await CLI.Repo(folder: folder ?? builder.root) } catch { throw .other(error) }
            return try await CLI.keepNotes(input, images: images, repo: repo, stateFile: stateFile, now: KeepNotesTests.now) { _ in }
        }
    }

    @Test func aSetOnHEADIsKeptWithItsImageUnderTheCommonDirAndNamesTheShortHash() async throws {
        let scene = try Scene()
        defer { try? scene.builder.remove() }

        let line = try await scene.keep(keptInput([("HEAD", "a.png"), ("HEAD", nil)], title: "Reminder"), images: [0: pngBytes])

        #expect(line == "Kept 2 notes with \(scene.second.prefix(7)).")
        let reads = VersionNotes.sets(commit: try CommitHash(scene.second), commonDir: scene.commonDir, in: scene.store)
        guard case .set(let set)? = reads.first, reads.count == 1 else { Issue.record("expected one set, not \(reads)"); return }
        #expect(set.title == "Reminder")
        #expect(set.time == Date(timeIntervalSince1970: 1_766_160_000))
        #expect(set.notes.map(\.image) == [.png, nil])
        #expect(set.notes.map(\.text) == ["Note 1.", "Note 2."])
        let image = try VersionNotes.image(
            commit: CommitHash(scene.second), set: set.id, name: try #require(set.imageName(at: 0)), commonDir: scene.commonDir, in: scene.store)
        #expect(image.data == pngBytes)
    }

    @Test func notesOnDifferentCommitsAreAMistakeInTheInput() async throws {
        let scene = try Scene()
        defer { try? scene.builder.remove() }

        await #expect(throws: KeepFailure.input(NotesInputError(
            message: "notes[1].commit: names \(scene.first.prefix(7)), not \(scene.second.prefix(7)) as notes[0] does; kept notes are on one commit"
        ))) {
            try await scene.keep(keptInput([("HEAD", nil), ("HEAD~1", nil)]))
        }
        #expect(VersionNotes.marks(commonDir: scene.commonDir, in: scene.store).isEmpty)
    }

    @Test func aRevisionNamingNoCommitFailsAsHeresNotesDoes() async throws {
        let scene = try Scene()
        defer { try? scene.builder.remove() }

        await #expect(throws: KeepFailure.other(CLIError("nope doesn't name a commit in \(scene.builder.root.lastPathComponent)."))) {
            try await scene.keep(keptInput([("nope", nil)]))
        }
    }

    @Test func aLinkedWorktreesSetLandsInTheMainRepositorysFolder() async throws {
        let scene = try Scene()
        defer { try? scene.builder.remove() }
        let linked = try scene.builder.addWorktree(branch: "feature")

        let line = try await scene.keep(keptInput([("HEAD", nil)]), in: linked)

        #expect(line == "Kept 1 note with \(scene.second.prefix(7)).")
        #expect(VersionNotes.marks(commonDir: scene.commonDir, in: scene.store) == [
            VersionNoteMark(commit: try CommitHash(scene.second), notes: 1, images: 0, unreadable: 0),
        ])
    }

    @Test func aFolderWithAHeresHistoryIsRefused() async throws {
        let scene = try await HistoryScene()
        defer { scene.remove() }
        let repo = try await CLI.Repo(folder: scene.subfolder, histories: scene.histories)
        let stateFile = scene.directory.appendingPathComponent("state/selection.json")

        await #expect(throws: KeepFailure.other(CLIError("Kept notes need a commit, and this folder has no git repository."))) {
            try await CLI.keepNotes(keptInput([("HEAD", nil)]), images: [:], repo: repo, stateFile: stateFile, now: KeepNotesTests.now) { _ in }
        }
        #expect(!FileManager.default.fileExists(atPath: VersionNotes.folder(besides: stateFile).path))
    }
}

@Suite struct CLIErrorTests {
    @Test func missingDeveloperToolsSayHowToInstallThem() {
        #expect(CLIError(.developerToolsMissing).message == """
            Git isn't installed. Heres needs Apple's Command Line Developer Tools, which include git.
            Install them with: xcode-select --install
            """)
    }

    @Test func anotherGitErrorIsTheAppsMessage() {
        #expect(CLIError(.notARepository(path: "/tmp")).message == "/tmp isn't in a Git repository.")
    }
}

private func open(_ path: String = ".", commit: String? = nil, file: String? = nil, lines: LineRange? = nil, background: Bool = false) -> CLICommand {
    .open(OpenArguments(path: path, commit: commit, file: file, lines: lines), background: background)
}

private func diff(_ revisions: DiffRevisions = .uncommitted, file: String? = nil, lines: LineRange? = nil, background: Bool = false) -> CLICommand {
    .diff(DiffArguments(revisions: revisions, file: file, lines: lines), background: background)
}

@Suite struct ResolveEndsTests {
    @Test(arguments: [
        (DiffRevisions.workingTree(base: "main", mergeBase: false), hashMain, nil),
        (.workingTree(base: "main", mergeBase: true), hashBase, nil),
        (.commits(base: "main", head: "feature", mergeBase: false), hashMain, hashFeature),
        (.commits(base: "main", head: "feature", mergeBase: true), hashBase, hashFeature),
    ])
    func eachFormGivesItsEnds(revisions: DiffRevisions, base: String, head: String?) async throws {
        let resolution = try await resolveEnds(revisions)

        #expect(resolution.ends == (try DiffEnds(base: CommitHash(base), head: head.map { try CommitHash($0) })))
        #expect(resolution.warnings.isEmpty)
    }

    @Test(arguments: [
        (DiffRevisions.workingTree(base: "main", mergeBase: false), [[String]]()),
        (.workingTree(base: "main", mergeBase: true), [[hashMain, hashHead]]),
        (.commits(base: "main", head: "feature", mergeBase: false), []),
        (.commits(base: "main", head: "feature", mergeBase: true), [[hashMain, hashFeature]]),
    ])
    func onlyMergeBaseFormsAskForTheMergeBasesOfTheirPair(revisions: DiffRevisions, pairs: [[String]]) async throws {
        #expect(try await resolveEnds(revisions).asked == pairs)
    }

    @Test(arguments: [
        DiffRevisions.workingTree(base: "nope", mergeBase: false), .workingTree(base: "nope", mergeBase: true),
        .commits(base: "nope", head: "main", mergeBase: false), .commits(base: "main", head: "nope", mergeBase: true),
    ])
    func aRevisionNamingNoCommitFails(revisions: DiffRevisions) async {
        await #expect(throws: CLIError("nope doesn't name a commit in repo.")) { try await resolveEnds(revisions) }
    }

    @Test(arguments: [
        (DiffRevisions.commits(base: "main", head: "feature", mergeBase: true), "main and feature have no merge base."),
        (.workingTree(base: "main", mergeBase: true), "main and HEAD have no merge base."),
    ])
    func endsWithoutAMergeBaseFail(revisions: DiffRevisions, message: String) async {
        await #expect(throws: CLIError(message)) { try await resolveEnds(revisions, mergeBases: []) }
    }

    @Test func severalMergeBasesUseTheFirstAndWarnOnce() async throws {
        let resolution = try await resolveEnds(.commits(base: "main", head: "feature", mergeBase: true), mergeBases: [hashBase, hashOther])

        #expect(resolution.ends == (try DiffEnds(base: CommitHash(hashBase), head: CommitHash(hashFeature))))
        #expect(resolution.warnings == ["warning: main and feature have several merge bases; using \(hashBase)."])
    }

    @Test func theUncommittedChangesHaveNoEndsAndResolveNothing() async throws {
        let resolution = try await resolveEnds(.uncommitted)

        #expect(resolution.ends == nil)
        #expect(resolution.resolved.isEmpty)
        #expect(resolution.asked.isEmpty)
    }
}

private let hashMain = String(repeating: "1", count: 40)
private let hashFeature = String(repeating: "2", count: 40)
private let hashHead = String(repeating: "3", count: 40)
private let hashBase = String(repeating: "4", count: 40)
private let hashOther = String(repeating: "5", count: 40)

private struct Resolution {
    let ends: DiffEnds?
    let asked: [[String]]
    let warnings: [String]
    let resolved: [String]
}

private func resolveEnds(_ revisions: DiffRevisions, mergeBases: [String] = [hashBase]) async throws -> Resolution {
    let commits = try ["main": hashMain, "feature": hashFeature, "HEAD": hashHead].mapValues { try CommitHash($0) }
    let bases = try mergeBases.map { try CommitHash($0) }
    var asked: [[String]] = [], warnings: [String] = [], resolved: [String] = []
    let ends = try await CLI.resolveEnds(
        revisions, repoName: "repo", resolve: { resolved.append($0); return commits[$0] }, mergeBases: { asked.append([$0.value, $1.value]); return bases },
        warn: { warnings.append($0) })
    return Resolution(ends: ends, asked: asked, warnings: warnings, resolved: resolved)
}

@Suite struct PrintSelectionTests {
    @Test func aStoppedAppIsAnErrorEvenWithAFileLeft() async throws {
        try await withStateFile(validFile) { url in
            var output = ""
            await #expect(throws: CLIError("Heres isn't running.")) {
                try await CLI.printSelection(fileURL: url, isAppRunning: false, commonDir: { nil }, to: &output)
            }
            #expect(output.isEmpty)
        }
    }

    @Test func noFilePrintsTheEmptySnapshot() async throws {
        try await withStateFile(nil) { url in
            var output = ""
            try await CLI.printSelection(fileURL: url, isAppRunning: true, commonDir: { nil }, to: &output)

            #expect(try JSONDecoder().decode(SelectionSnapshot.self, from: Data(output.utf8)) == SelectionSnapshot(windows: []))
            #expect(output.hasSuffix("}\n"))
        }
    }

    @Test func aVersion2FileIsAnErrorNamingTheFile() async throws {
        try await withStateFile(#"{"version":2,"windows":[]}"#) { url in
            var output = ""
            let error = await #expect(throws: CLIError.self) {
                try await CLI.printSelection(fileURL: url, isAppRunning: true, commonDir: { nil }, to: &output)
            }

            #expect(error?.message.contains(url.path) == true)
            #expect(error?.message.contains("expected version 1, got 2") == true)
            #expect(output.isEmpty)
        }
    }

    @Test func aFileWithACommonDirAndASendPrintsWithoutThem() async throws {
        let window = #"{"commit":"\#(hashA)","commonDir":"\/tmp\/one\/.git","file":null,"lines":[],"parent":"empty","repo":"\/tmp\/one","#
            + #""sent":{"at":"2026-12-01T14:03:22Z","commit":"\#(hashA)","file":null,"id":"8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F","#
            + #""lines":[],"parent":"empty","truncated":false},"truncated":false}"#
        try await withStateFile(#"{"version":1,"windows":[\#(window)]}"#) { url in
            var output = ""
            try await CLI.printSelection(fileURL: url, isAppRunning: true, commonDir: { nil }, to: &output)

            let report = try SelectionReport(params: ["commit": .string(hashA), "parent": .string("empty"), "lines": .array([]), "truncated": .bool(false)])
            let printed = try JSONDecoder().decode(SelectionSnapshot.self, from: Data(output.utf8))
            #expect(printed == SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: report)]))
        }
    }

    @Test func aValidFilePrintsCompactOnOneLineWithSortedKeysAndPlainSlashes() async throws {
        try await withStateFile(validFile) { url in
            var output = ""
            try await CLI.printSelection(fileURL: url, isAppRunning: true, commonDir: { nil }, to: &output)

            #expect(output == #"{"version":1,"windows":[{"commit":"\#(hashA)","file":{"oldPath":null,"path":"src/a.txt"},"#
                + #""lines":[{"kind":"+","new":4,"old":null,"text":"new"}],"note":null,"parent":"\#(hashB)","range":false,"repo":"/tmp/one","#
                + #""truncated":false,"uncommitted":false}]}"# + "\n")
        }
    }

    @Test func a400LineSelectionWithLongLinesPrintsWithin25000CharactersKeepingItsFirstLines() async throws {
        let lines = (1...400).map { number in
            let text = "\(number) " + String(repeating: "x", count: 60)
            return JSONValue.object(["kind": .string("+"), "old": .null, "new": .number(Double(number)), "text": .string(text)])
        }
        let report = try SelectionReport(params: ["commit": .string(hashA), "parent": .string(hashB), "lines": .array(lines), "truncated": .bool(false)])
        let file = String(decoding: try JSONEncoder().encode(SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: report)])), as: UTF8.self)
        try await withStateFile(file) { url in
            var output = ""
            try await CLI.printSelection(fileURL: url, isAppRunning: true, limit: 25_000, commonDir: { nil }, to: &output)

            #expect(output.dropLast().utf16.count <= 25_000)
            #expect(output.firstIndex(of: "\n") == output.index(before: output.endIndex))
            let printed = try JSONDecoder().decode(SelectionSnapshot.self, from: Data(output.utf8)).windows
            let kept = printed.first?.report.lines.count ?? 0
            #expect(kept > 0 && kept < 400)
            #expect(printed == [WindowSelection(repo: "/tmp/one", report: report.prefix(lines: kept))])
        }
    }

    @Test func a6000LimitKeepsTheFirstLinesWithin6000Characters() async throws {
        let report = longReport()
        let file = String(decoding: try JSONEncoder().encode(SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: report)])), as: UTF8.self)
        try await withStateFile(file) { url in
            var output = ""
            try await CLI.printSelection(fileURL: url, isAppRunning: true, limit: 6_000, commonDir: { nil }, to: &output)

            #expect(output.dropLast().utf16.count <= 6_000)
            let printed = try JSONDecoder().decode(SelectionSnapshot.self, from: Data(output.utf8)).windows
            let kept = printed.first?.report.lines.count ?? 0
            #expect(kept > 0 && kept < 400)
            #expect(printed == [WindowSelection(repo: "/tmp/one", report: report.prefix(lines: kept))])
        }
    }

    @Test func aStoppedAppRunsNoGit() async throws {
        try await withStateFile(validFile) { url in
            var output = "", ranGit = false
            await #expect(throws: CLIError("Heres isn't running.")) {
                try await CLI.printSelection(fileURL: url, isAppRunning: false, commonDir: { ranGit = true; return nil }, to: &output)
            }
            #expect(!ranGit)
        }
    }

    @Test func theCurrentRepositorysWindowIsPrintedAndAllPrintsEveryWindowWithoutGit() async throws {
        let one = WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: .empty)
        let two = WindowSelection(repo: "/tmp/two", commonDir: "/tmp/two/.git", report: .empty)
        let file = String(decoding: try JSONEncoder().encode(SelectionSnapshot(windows: [one, two])), as: UTF8.self)
        try await withStateFile(file) { url in
            var current = "", all = "", ranGit = false
            try await CLI.printSelection(fileURL: url, isAppRunning: true, commonDir: { "/tmp/two/.git" }, to: &current)
            try await CLI.printSelection(fileURL: url, isAppRunning: true, all: true, commonDir: { ranGit = true; return nil }, to: &all)

            #expect(try JSONDecoder().decode(SelectionSnapshot.self, from: Data(current.utf8)) == SelectionSnapshot(windows: [two]).printed)
            #expect(try JSONDecoder().decode(SelectionSnapshot.self, from: Data(all.utf8)) == SelectionSnapshot(windows: [one, two]).printed)
            #expect(!ranGit)
        }
    }

    @Test func aBrokenSettingsFileIsAnErrorNamingTheKeyAndTheFile() async throws {
        try await withStateFile(validFile) { url in
            let settings = AgentSettings.fileURL(besides: url)
            try Data(#"{"version":1,"sizeLimit":7}"#.utf8).write(to: settings)

            #expect(throws: CLIError("Invalid sizeLimit in \(settings.path): expected 25000, 12000 or 6000.")) { try CLI.readSettings(besides: url) }
        }
    }

    @Test func aMissingSettingsFileReadsAsTheDefaults() async throws {
        try await withStateFile(validFile) { url in
            let settings = try CLI.readSettings(besides: url)

            #expect(settings == .defaults)
        }
    }
}

@Suite struct SelectedWindowsTests {
    @Test func theCurrentRepositorysFirstWindowWinsOverAnotherRepositorysFirst() {
        let snapshot = SelectionSnapshot(windows: [
            window("/tmp/two", "/tmp/two/.git"), window("/tmp/one-side", "/tmp/one/.git"), window("/tmp/one", "/tmp/one/.git"),
        ])

        #expect(CLI.selectedWindows(snapshot, commonDir: "/tmp/one/.git", all: false).windows == [window("/tmp/one-side", "/tmp/one/.git")])
    }

    @Test func aCommonDirReachedThroughASymlinkMatches() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heres-selected-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let repo = folder.appendingPathComponent("repo", isDirectory: true), link = folder.appendingPathComponent("link")
        try FileManager.default.createDirectory(at: repo.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: repo)
        let snapshot = SelectionSnapshot(windows: [window("/tmp/two", "/tmp/two/.git"), window(repo.path, repo.path + "/.git")])

        #expect(CLI.selectedWindows(snapshot, commonDir: link.path + "/./.git", all: false).windows == [window(repo.path, repo.path + "/.git")])
    }

    @Test(arguments: ["/tmp/three/.git", nil] as [String?])
    func withoutAWindowOfTheCurrentRepositoryTheFirstWindowIsPicked(commonDir: String?) {
        let snapshot = SelectionSnapshot(windows: [window("/tmp/two", "/tmp/two/.git"), window("/tmp/one", "/tmp/one/.git")])

        #expect(CLI.selectedWindows(snapshot, commonDir: commonDir, all: false).windows == [window("/tmp/two", "/tmp/two/.git")])
    }

    @Test func aWindowWithoutACommonDirIsPickedOnlyAsTheFirstWindow() {
        let snapshot = SelectionSnapshot(windows: [window("/tmp/old", nil), window("/tmp/one", "/tmp/one/.git")])

        #expect(CLI.selectedWindows(snapshot, commonDir: "/tmp/one/.git", all: false).windows == [window("/tmp/one", "/tmp/one/.git")])
        #expect(CLI.selectedWindows(snapshot, commonDir: "/tmp/three/.git", all: false).windows == [window("/tmp/old", nil)])
    }

    @Test func allKeepsEveryWindowInOrder() {
        let windows = [window("/tmp/two", "/tmp/two/.git"), window("/tmp/one", "/tmp/one/.git"), window("/tmp/old", nil)]

        #expect(CLI.selectedWindows(SelectionSnapshot(windows: windows), commonDir: "/tmp/one/.git", all: true).windows == windows)
    }

    @Test(arguments: [false, true])
    func noWindowsPickNone(all: Bool) {
        #expect(CLI.selectedWindows(SelectionSnapshot(windows: []), commonDir: "/tmp/one/.git", all: all).windows.isEmpty)
    }
}

private func window(_ repo: String, _ commonDir: String?) -> WindowSelection {
    WindowSelection(repo: repo, commonDir: commonDir, report: .empty)
}

private func longReport() -> SelectionReport {
    let lines = (1...400).map { number in
        let text = "\(number) " + String(repeating: "x", count: 60)
        return JSONValue.object(["kind": .string("+"), "old": .null, "new": .number(Double(number)), "text": .string(text)])
    }
    return try! SelectionReport(params: ["commit": .string(hashA), "parent": .string(hashB), "lines": .array(lines), "truncated": .bool(false)])
}

private let hashA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
private let hashB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
private let validFile = #"{"version":1,"windows":[{"commit":"\#(hashA)","file":{"oldPath":null,"path":"src\/a.txt"},"#
    + #""lines":[{"kind":"+","new":4,"old":null,"text":"new"}],"parent":"\#(hashB)","repo":"\/tmp\/one","truncated":false}]}"#

private func withStateFile(_ contents: String?, _ body: (URL) async throws -> Void) async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-selection-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("selection.json")
    if let contents { try Data(contents.utf8).write(to: url) }
    try await body(url)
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
