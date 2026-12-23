import Foundation
import GitCore
import Testing
@testable import heres_cli

@Suite struct HookTests {
    @Test func aNewSendOfTheSessionsRepoIsAddedToThePromptOnce() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, sent: sentA)])

            let first = try await hook(state, cwd: "/tmp/one/src")
            let second = try await hook(state, cwd: "/tmp/one/src")

            let context = try additionalContext(#require(first))
            #expect(try snapshot(in: context) == SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: sentA.report)]))
            #expect(second == nil)
        }
    }

    @Test func aCommonDirReachedThroughASymlinkMatches() async throws {
        try await withStateFolder { state in
            let repo = state.folder.appendingPathComponent("repo/.git", isDirectory: true)
            try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
            let link = state.folder.appendingPathComponent("link")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: repo.deletingLastPathComponent())
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: repo.path, report: current, sent: sentA)])

            let output = try await hook(state, cwd: "/tmp/one", commonDirs: ["/tmp/one": link.path + "/./.git"])

            #expect(try snapshot(in: additionalContext(#require(output))).windows.map(\.report) == [sentA.report])
        }
    }

    @Test func aSendOfAnotherRepoIsLeftForItsOwnSessions() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/two", commonDir: "/tmp/two/.git", report: current, sent: sentA)])

            let output = try await hook(state, cwd: "/tmp/one")

            #expect(output == nil)
            #expect(try CLI.takeSend(sentA.id, folder: state.delivered))
        }
    }

    @Test(arguments: [-60, 0, 1800])
    func aSendAtMost30MinutesOldOrFromTheFutureIsDelivered(age: Int) async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, sent: sentA)])

            let output = try await hook(state, cwd: "/tmp/one", now: sentA.at.addingTimeInterval(TimeInterval(age)))

            #expect(output != nil)
        }
    }

    @Test func aSendOver30MinutesOldHasExpired() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, sent: sentA)])

            let output = try await hook(state, cwd: "/tmp/one", now: sentA.at.addingTimeInterval(1801))

            #expect(output == nil)
        }
    }

    @Test func aStoppedAppAddsNothingEvenWithASendLeft() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, sent: sentA)])

            #expect(try await hook(state, cwd: "/tmp/one", isAppRunning: false) == nil)
        }
    }

    @Test func noStateFileAddsNothing() async throws {
        try await withStateFolder { state in
            let output = try await hook(state, cwd: "/tmp/one")

            #expect(output == nil)
        }
    }

    @Test func aSessionFolderOutsideAWorkTreeAddsNothing() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, sent: sentA)])

            #expect(try await hook(state, cwd: "/tmp/elsewhere") == nil)
        }
    }

    @Test func aWindowWithoutACommonDirNeverMatches() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", report: current, sent: sentA)])

            #expect(try await hook(state, cwd: "/tmp/one") == nil)
        }
    }

    @Test func aSendAlreadyTakenAddsNothingAndRunsNoGit() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, sent: sentA)])
            #expect(try CLI.takeSend(sentA.id, folder: state.delivered))
            try storedRecord(cwd: "/tmp/one").write(in: AgentSession.folder(besides: state.file))

            let result = try await CLI.hookOutput(input: input(cwd: "/tmp/one"), fileURL: state.file, isAppRunning: true, now: sentA.at) {
                (_) throws(GitError) in throw .failed(exitCode: 128, stderr: "git ran")
            }

            #expect(result == HookResult(output: nil, recordingFailure: nil))
        }
    }

    @Test func twoMatchingWindowsAreBothDeliveredInFileOrder() async throws {
        try await withStateFolder { state in
            try state.write([
                WindowSelection(repo: "/tmp/one-side", commonDir: "/tmp/one/.git", report: current, sent: sentB),
                WindowSelection(repo: "/tmp/two", commonDir: "/tmp/two/.git", report: current, sent: sentC),
                WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, sent: sentA),
            ])

            let output = try await hook(state, cwd: "/tmp/one")

            #expect(try snapshot(in: additionalContext(#require(output))) == SelectionSnapshot(windows: [
                WindowSelection(repo: "/tmp/one-side", report: sentB.report), WindowSelection(repo: "/tmp/one", report: sentA.report),
            ]))
        }
    }

    @Test func aSendOverTheBudgetKeepsItsFirstLinesWithin9000Characters() async throws {
        let lines = (1...400).map { number in
            JSONValue.object(["kind": .string("+"), "old": .null, "new": .number(Double(number)), "text": .string("\(number) " + String(repeating: "x", count: 60))])
        }
        let large = try SelectionReport(params: ["commit": .string(hashA), "parent": .string(hashB), "lines": .array(lines), "truncated": .bool(false)])
        let sent = SentSelection(id: UUID(), at: sentA.at, report: large)
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, sent: sent)])

            let context = try additionalContext(#require(try await hook(state, cwd: "/tmp/one")))

            #expect(context.utf16.count <= 9_000)
            let windows = try snapshot(in: context).windows
            let kept = windows.first?.report.lines.count ?? 0
            #expect(kept > 0 && kept < 400)
            #expect(windows == [WindowSelection(repo: "/tmp/one", report: large.prefix(lines: kept))])
        }
    }

    @Test func withThePromptHookOffAPendingSendAddsNothingTakesNothingAndRunsNoGit() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, sent: sentA)])
            try storedRecord(cwd: "/tmp/one").write(in: AgentSession.folder(besides: state.file))
            var settings = AgentSettings.defaults
            settings.promptHook = false

            var ranGit = false
            let result = try await CLI.hookOutput(input: input(cwd: "/tmp/one"), fileURL: state.file, isAppRunning: true, now: sentA.at, settings: settings) {
                (_) throws(GitError) in
                ranGit = true
                return (root: "/tmp/one", commonDir: "/tmp/one/.git")
            }

            #expect(result == HookResult(output: nil, recordingFailure: nil))
            #expect(!ranGit)
            #expect(!FileManager.default.fileExists(atPath: CLI.deliveredMarker(sentA.id, folder: state.delivered).path))
        }
    }

    @Test func atA6000SizeLimitALargeSendKeepsItsFirstLinesWithin6000Characters() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, sent: largeSend)])
            var settings = AgentSettings.defaults
            settings.sizeLimit = 6_000

            let context = try additionalContext(#require(try await hook(state, cwd: "/tmp/one", settings: settings)))

            #expect(context.utf16.count <= 6_000)
            #expect(context.utf16.count > 5_000)
            let kept = try snapshot(in: context).windows.first?.report.lines.count ?? 0
            #expect(kept > 0 && kept < 400)
        }
    }

    @Test func withQuotedLinesOffAReviewThatWouldFitWithThemIsAddedWithout() async throws {
        let review = try sentReview([reviewComment(1, quoting: 2)], carrying: [1], at: sentA.at)
        var settings = AgentSettings.defaults
        settings.quotedLines = false

        let context = try await reviewContext(review, settings: settings)

        #expect(try context == reviewIntroduction + "\n" + CLI.reviewsJSON([entry(review)], quotingLines: false))
        #expect(!context.contains("diffLines"))
    }

    @Test func aNewSendReviewOfTheSessionsRepoIsAddedOnceAsAReviewWithTheCommentsItCarried() async throws {
        let review = try sentReview([reviewComment(1, quoting: 2), reviewComment(2)], carrying: [2], at: sentA.at)
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, review: review)])

            let first = try await hook(state, cwd: "/tmp/one/src")
            let second = try await hook(state, cwd: "/tmp/one/src")

            let entry = ReviewEntry(repo: "/tmp/one", review: review.id, sentID: review.sent?.id, comments: [review.comments[1]])
            #expect(try additionalContext(#require(first)) == reviewIntroduction + "\n" + CLI.reviewsJSON([entry]))
            #expect(second == nil)
        }
    }

    @Test(arguments: [("product", productInstructions), ("engineering", nil)] as [(String, String?)])
    func aSendReviewCarriesTheInstructionsOfItsRepositorysMode(mode: String, instructions: String?) async throws {
        let review = try sentReview([reviewComment(1)], carrying: [1], at: sentA.at)
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, review: review)])
            try state.writeModes(#"{"version":1,"defaultMode":"\#(mode)"}"#)

            let output = try await hook(state, cwd: "/tmp/one")

            #expect(try additionalContext(#require(output)) == reviewIntroduction + "\n" + CLI.reviewsJSON([entry(review)], instructions: instructions))
        }
    }

    @Test func anUnreadableModesFileStillDeliversTheReviewWithoutInstructionsAndReportsTheFailure() async throws {
        let review = try sentReview([reviewComment(1)], carrying: [1], at: sentA.at)
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, review: review)])
            try state.writeModes(#"{"version":2,"defaultMode":"product"}"#)

            let result = try await CLI.hookOutput(input: input(cwd: "/tmp/one"), fileURL: state.file, isAppRunning: true, now: sentA.at) { _ in
                (root: "/tmp/one", commonDir: "/tmp/one/.git")
            }

            #expect(try additionalContext(#require(result.output)) == reviewIntroduction + "\n" + CLI.reviewsJSON([entry(review)]))
            #expect(try #require(result.modesFailure).message.hasPrefix("Invalid version in \(ModeSettings.fileURL(besides: state.file).path): "))
        }
    }

    @Test(arguments: [input(cwd: "/tmp/one"), eventInput("Stop")])
    func aSelectionSendOrAnotherEventIgnoresAnUnreadableModesFile(input: Data) async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, sent: sentA)])
            try state.writeModes(#"{"version":2,"defaultMode":"product"}"#)

            let result = try await CLI.hookOutput(input: input, fileURL: state.file, isAppRunning: true, now: sentA.at) { _ in
                (root: "/tmp/one", commonDir: "/tmp/one/.git")
            }

            #expect(result.modesFailure == nil)
        }
    }

    @Test(arguments: ["startup", "clear", "compact"])
    func aNewClearedOrCompactedSessionInAProductRepositoryGetsBothSessionInstructions(source: String) async throws {
        try await withStateFolder { state in
            try state.writeModes(#"{"version":1,"defaultMode":"product"}"#)

            let result = try await sessionStart(state, source: source)

            #expect(result == HookResult(output: sessionStartOutput, recordingFailure: nil))
        }
    }

    @Test func withOnlyVersionNotesOnASessionGetsItsInstruction() async throws {
        try await withStateFolder { state in
            try state.writeModes(#"{"version":1,"defaultMode":"product","tools":{"product":{"taskCommits":false}}}"#)

            let result = try await sessionStart(state, source: "startup")

            #expect(result == HookResult(output: sessionStartJSON(versionNotesText), recordingFailure: nil))
        }
    }

    @Test func withOnlyTaskCommitsOnASessionGetsItsInstruction() async throws {
        try await withStateFolder { state in
            try state.writeModes(#"{"version":1,"defaultMode":"product","tools":{"product":{"versionNotes":false}}}"#)

            let result = try await sessionStart(state, source: "startup")

            #expect(result == HookResult(output: sessionStartJSON(taskCommitsText), recordingFailure: nil))
        }
    }

    @Test(arguments: ["resume", "fork"])
    func aResumedOrForkedSessionGetsNothingAndReadsNoModesFile(source: String) async throws {
        try await withStateFolder { state in
            try state.writeModes(#"{"version":2,"defaultMode":"product"}"#)

            #expect(try await sessionStart(state, source: source) == HookResult(output: nil, recordingFailure: nil))
        }
    }

    @Test func aSessionInARepositoryInEngineeringModeGetsNothing() async throws {
        try await withStateFolder { state in
            try state.writeModes(#"{"version":1,"defaultMode":"engineering"}"#)

            #expect(try await sessionStart(state, source: "startup") == HookResult(output: nil, recordingFailure: nil))
        }
    }

    @Test func withAgentStatusOffTheSessionGetsTheInstructionFromOneLookup() async throws {
        var off = AgentSettings.defaults
        off.agentStatus = false
        try await withStateFolder { state in
            try state.writeModes(#"{"version":1,"defaultMode":"product"}"#)
            var lookups = 0

            let result = try await CLI.hookOutput(
                input: eventInput("SessionStart", #","source":"startup""#), fileURL: state.file, isAppRunning: true, now: sentA.at, settings: off
            ) { _ in
                lookups += 1
                return (root: "/tmp/one", commonDir: "/tmp/one/.git")
            }

            #expect(result.output == sessionStartOutput)
            #expect(lookups == 1)
        }
    }

    @Test func withHeresStoppedAndThePromptHookOffTheSessionStillGetsTheInstruction() async throws {
        var off = AgentSettings.defaults
        off.promptHook = false
        try await withStateFolder { state in
            try state.writeModes(#"{"version":1,"defaultMode":"product"}"#)

            let result = try await sessionStart(state, source: "startup", isAppRunning: false, settings: off)

            #expect(result.output == sessionStartOutput)
        }
    }

    @Test func aSessionOutsideAWorkTreeGetsNothing() async throws {
        try await withStateFolder { state in
            try state.writeModes(#"{"version":1,"defaultMode":"product"}"#)

            let result = try await CLI.hookOutput(
                input: eventInput("SessionStart", #","source":"startup""#), fileURL: state.file, isAppRunning: true, now: sentA.at
            ) { _ in nil }

            #expect(result == HookResult(output: nil, recordingFailure: nil))
        }
    }

    @Test func anUnreadableModesFileAtSessionStartPrintsNothingReportsTheFailureAndStillRecordsTheSession() async throws {
        try await withStateFolder { state in
            try state.writeModes(#"{"version":2,"defaultMode":"product"}"#)

            let result = try await sessionStart(state, source: "startup")

            #expect(result.output == nil)
            #expect(try #require(result.modesFailure).message.hasPrefix("Invalid version in \(ModeSettings.fileURL(besides: state.file).path): "))
            #expect(try AgentSession.read("s", in: AgentSession.folder(besides: state.file))?.state == .idle)
        }
    }

    @Test func aSendReviewOver30MinutesOldOrOfAnotherRepoIsLeftOut() async throws {
        let old = try sentReview([reviewComment(1)], carrying: [1], at: sentA.at.addingTimeInterval(-1801))
        let other = try sentReview([reviewComment(1)], carrying: [1], at: sentA.at)
        try await withStateFolder { state in
            try state.write([
                WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, review: old),
                WindowSelection(repo: "/tmp/two", commonDir: "/tmp/two/.git", report: current, review: other),
            ])

            #expect(try await hook(state, cwd: "/tmp/one") == nil)
            #expect(try CLI.takeSend(#require(other.sent?.id), folder: state.delivered))
        }
    }

    @Test func anExpiredSendBesideANewSendReviewLeavesOnlyTheReview() async throws {
        let review = try sentReview([reviewComment(1)], carrying: [1], at: sentA.at.addingTimeInterval(1801))
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, sent: sentA, review: review)])

            let output = try await hook(state, cwd: "/tmp/one", now: review.sent!.at)

            #expect(try additionalContext(#require(output)) == reviewIntroduction + "\n" + CLI.reviewsJSON([entry(review)]))
        }
    }

    @Test func aSendReviewTakenByHeresReviewIsntAddedAgain() async throws {
        try await withStateFolder { state in
            try state.write([
                WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, review: try sentReview([reviewComment(1)], carrying: [1])),
            ])
            let entries = CLI.reviews(in: try CLI.readSnapshot(fileURL: state.file), commonDir: "/tmp/one/.git", comments: \.comments)
            try CLI.takeReviewSends(entries, folder: state.delivered)

            #expect(try await hook(state, cwd: "/tmp/one") == nil)
        }
    }

    @Test func aReviewKeepsItsQuotedLinesUpTo9000CharactersAndDropsThemPastIt() async throws {
        let measured = try await reviewContext(lineReview(length: 1)).utf16.count
        let fitting = try lineReview(length: 1 + 9_000 - measured), over = try lineReview(length: 2 + 9_000 - measured)

        let atLimit = try await reviewContext(fitting), pastLimit = try await reviewContext(over)

        #expect(atLimit.utf16.count == 9_000)
        #expect(try atLimit == reviewIntroduction + "\n" + CLI.reviewsJSON([entry(fitting)]))
        #expect(try pastLimit == reviewIntroduction + "\n" + CLI.reviewsJSON([entry(over)], quotingLines: false))
    }

    @Test func aReviewTooLongWithoutItsQuotedLinesIsAddedAsAPointerToHeresReview() async throws {
        let comments = try (1...10).map { try reviewComment($0, quoting: 1, text: String(repeating: "x", count: 2_000)) }
        let review = try sentReview(comments, carrying: Array(1...10), at: sentA.at)

        let context = try await reviewContext(review)

        #expect(context == "The user sent a review from Heres with 10 comments, too long to include here. "
            + "Run `heres review` in /tmp/one to read it, then fix what each comment asks, as the heres skill describes.")
    }

    @Test func renderedCommentsAtTheirLimitsThatFitOnlyCompactAreAddedWithoutTheirElementsHTMLWithin9000Characters() async throws {
        let review = try sentReview((1...3).map { try renderedComment($0) }, carrying: [1, 2, 3], at: sentA.at)

        let context = try await reviewContext(review)

        #expect(try (reviewIntroduction + "\n" + CLI.reviewsJSON([entry(review)])).utf16.count > 9_000)
        #expect(context.utf16.count <= 9_000)
        #expect(try context == reviewIntroduction + "\n" + CLI.reviewsJSON([entry(review)], quotingLines: false))
    }

    @Test func commentsOnCellsAtTheirLimitsThatFitOnlyCompactAreAddedWithoutTheirValuesWithin9000Characters() async throws {
        let review = try sentReview((1...3).map { try cellsComment($0) }, carrying: [1, 2, 3], at: sentA.at)

        let context = try await reviewContext(review)

        #expect(try (reviewIntroduction + "\n" + CLI.reviewsJSON([entry(review)])).utf16.count > 9_000)
        #expect(context.utf16.count <= 9_000)
        #expect(try context == reviewIntroduction + "\n" + CLI.reviewsJSON([entry(review)], quotingLines: false))
        #expect(!context.contains(#""values""#) && context.contains(#""range":"A1:E10""#))
    }

    @Test func tenRenderedCommentsAtEveryLimitAreAddedAsAPointerToHeresReview() async throws {
        let comments = try (1...10).map { number in
            try renderedComment(number, page: "/" + String(repeating: "p", count: 4_095), text: String(repeating: "x", count: 2_000))
        }
        let review = try sentReview(comments, carrying: Array(1...10), at: sentA.at)

        let context = try await reviewContext(review)

        #expect(context == "The user sent a review from Heres with 10 comments, too long to include here. "
            + "Run `heres review` in /tmp/one to read it, then fix what each comment asks, as the heres skill describes.")
    }

    @Test func aReviewBesideASendComesFirstAndTheSendDropsLinesToFit() async throws {
        let review = try sentReview([reviewComment(1, quoting: 3)], carrying: [1], at: sentA.at)

        let context = try await reviewContext(review, beside: largeSend)

        #expect(context.utf16.count <= 9_000)
        let parts = context.components(separatedBy: "\n\n")
        #expect(parts.count == 2)
        #expect(parts.first == reviewIntroduction + "\n" + (try CLI.reviewsJSON([entry(review)])))
        let windows = try snapshot(in: parts.last ?? "").windows
        let kept = windows.first?.report.lines.count ?? 0
        #expect(kept > 0 && kept < 400)
        #expect(windows == [WindowSelection(repo: "/tmp/one", report: largeSend.report.prefix(lines: kept))])
    }

    @Test func aReviewThatFitsOnlyAloneDropsItsQuotedLinesBesideASend() async throws {
        let measured = try await reviewContext(lineReview(length: 1)).utf16.count
        let fitting = try lineReview(length: 1 + 9_000 - measured)

        let context = try await reviewContext(fitting, beside: sentA)

        let parts = context.components(separatedBy: "\n\n")
        #expect(parts.first == reviewIntroduction + "\n" + (try CLI.reviewsJSON([entry(fitting)], quotingLines: false)))
        #expect(try snapshot(in: parts.last ?? "") == SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: sentA.report)]))
    }

    @Test func aPointerBesideALargeSendStaysWithin9000Characters() async throws {
        let comments = try (1...10).map { try reviewComment($0, text: String(repeating: "x", count: 2_000)) }
        let review = try sentReview(comments, carrying: Array(1...10), at: sentA.at)

        let context = try await reviewContext(review, beside: largeSend)

        #expect(context.utf16.count <= 9_000)
        #expect(context.hasPrefix("The user sent a review from Heres with 10 comments, too long to include here."))
        #expect(try snapshot(in: context.components(separatedBy: "\n\n").last ?? "").windows.first?.report.lines.isEmpty == false)
    }

    @Test func aSendFromTheSessionsWorktreeIsTakenBesideAnotherLiveSessionThere() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one-side", commonDir: "/tmp/one/.git", report: current, sent: sentA)])
            try session("t", in: "/tmp/one-side", process: running).write(in: AgentSession.folder(besides: state.file))

            let output = try await prompt(state, cwd: "/tmp/one-side")

            #expect(try snapshot(in: additionalContext(#require(output))).windows.map(\.report) == [sentA.report])
        }
    }

    @Test func aSendFromAnotherWorktreeWithALiveSessionIsLeftForThatSessionsPrompt() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one-side", commonDir: "/tmp/one/.git", report: current, sent: sentA)])
            try session("t", in: "/tmp/one-side", process: running).write(in: AgentSession.folder(besides: state.file))

            let ours = try await prompt(state, cwd: "/tmp/one")
            let theirs = try await prompt(state, session: "t", cwd: "/tmp/one-side")

            #expect(ours == nil)
            #expect(try snapshot(in: additionalContext(#require(theirs))).windows.map(\.report) == [sentA.report])
        }
    }

    @Test(arguments: [[], [session("t", in: "/tmp/one-side", process: stopped)]])
    func aSendFromAWorktreeWithoutALiveSessionIsTaken(records: [AgentSession]) async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one-side", commonDir: "/tmp/one/.git", report: current, sent: sentA)])
            for record in records { try record.write(in: AgentSession.folder(besides: state.file)) }

            let output = try await prompt(state, cwd: "/tmp/one")

            #expect(try snapshot(in: additionalContext(#require(output))).windows.map(\.report) == [sentA.report])
        }
    }

    @Test func withAgentStatusOffSendsFromEveryWorktreeOfTheRepositoryAreTaken() async throws {
        var off = AgentSettings.defaults
        off.agentStatus = false
        try await withStateFolder { state in
            try state.write([
                WindowSelection(repo: "/tmp/one-side", commonDir: "/tmp/one/.git", report: current, sent: sentB),
                WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, sent: sentA),
            ])
            try session("t", in: "/tmp/one-side", process: running).write(in: AgentSession.folder(besides: state.file))

            let output = try await prompt(state, cwd: "/tmp/one", settings: off)

            #expect(try snapshot(in: additionalContext(#require(output))).windows.map(\.report) == [sentB.report, sentA.report])
        }
    }

    @Test func aPromptWithoutAPendingSendChecksNoSessionsProcess() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one-side", commonDir: "/tmp/one/.git", report: current, sent: sentA)])
            #expect(try CLI.takeSend(sentA.id, folder: state.delivered))
            try session("t", in: "/tmp/one-side", process: running).write(in: AgentSession.folder(besides: state.file))
            var checks = 0

            let output = try await prompt(state, cwd: "/tmp/one") { _ in
                checks += 1
                return true
            }

            #expect(output == nil)
            #expect(checks == 0)
        }
    }

    @Test func aPromptReusesTheSessionsRecordForItsRepositoryWithoutRunningGit() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, sent: sentA)])
            try storedRecord(cwd: "/tmp/one").write(in: AgentSession.folder(besides: state.file))

            let result = try await CLI.hookOutput(input: input(cwd: "/tmp/one"), fileURL: state.file, isAppRunning: true, now: sentA.at) {
                (_) throws(GitError) in throw .failed(exitCode: 128, stderr: "git ran")
            }

            #expect(result.recordingFailure == nil)
            #expect(try snapshot(in: additionalContext(#require(result.output))).windows.map(\.report) == [sentA.report])
        }
    }

    @Test func anUnwritableSessionsFolderStillDeliversAPendingSendAndReportsTheRecordingFailure() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, sent: sentA)])
            let sessions = AgentSession.folder(besides: state.file)
            try Data("a file in the folder's place".utf8).write(to: sessions)

            let result = try await CLI.hookOutput(input: input(cwd: "/tmp/one"), fileURL: state.file, isAppRunning: true, now: sentA.at) { _ in
                (root: "/tmp/one", commonDir: "/tmp/one/.git")
            }

            #expect(try snapshot(in: additionalContext(#require(result.output))).windows.map(\.report) == [sentA.report])
            #expect(try #require(result.recordingFailure).message.hasPrefix("Invalid \(sessions.path)/s.json: couldn't be written: "))
        }
    }

    @Test func anEventOtherThanAPromptPrintsNothingAndLeavesAPendingSend() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, sent: sentA)])

            let result = try await CLI.hookOutput(input: eventInput("Stop"), fileURL: state.file, isAppRunning: true, now: sentA.at) { _ in
                (root: "/tmp/one", commonDir: "/tmp/one/.git")
            }

            #expect(result == HookResult(output: nil, recordingFailure: nil))
            #expect(try CLI.takeSend(sentA.id, folder: state.delivered))
        }
    }

    @Test(arguments: [
        (eventInput("SessionStart", #","source":"startup""#), HookEvent.Kind.sessionStart(source: "startup"), nil),
        (eventInput("UserPromptSubmit", #","prompt":"Fix the lanes""#), .userPromptSubmit(prompt: "Fix the lanes"), nil),
        (eventInput("PreToolUse", #","tool_name":"AskUserQuestion","tool_input":{}"#), .preToolUse(tool: "AskUserQuestion"), nil),
        (eventInput("PermissionRequest", #","tool_name":"Bash""#), .permissionRequest, nil),
        (eventInput("PostToolUse", #","tool_name":"Bash""#), .postToolUse, nil),
        (eventInput("PostToolUse", #","tool_name":"Read","agent_id":"agent-7""#), .postToolUse, "agent-7"),
        (eventInput("PostToolUseFailure", #","tool_name":"Bash""#), .postToolUseFailure, nil),
        (eventInput("Notification", #","notification_type":"idle_prompt","message":"waiting""#), .notification(type: "idle_prompt"), nil),
        (eventInput("Stop", #","stop_hook_active":false"#), .stop, nil),
        (eventInput("SessionEnd", #","reason":"other""#), .sessionEnd, nil),
    ] as [(Data, HookEvent.Kind, String?)])
    func eachEventParsesWithItsSessionAndFolder(input: Data, kind: HookEvent.Kind, agentID: String?) throws {
        let event = try CLI.hookEvent(input)

        #expect(event == HookEvent(kind: kind, session: "s", cwd: URL(fileURLWithPath: "/tmp/one", isDirectory: true), agentID: agentID))
    }

    @Test(arguments: [
        ("not json", "the input isn't a JSON object"),
        ("[]", "the input isn't a JSON object"),
        (#"{"session_id":"s","cwd":"/tmp/one"}"#, "hook_event_name is missing"),
        (#"{"hook_event_name":5,"session_id":"s","cwd":"/tmp/one"}"#, "hook_event_name isn't a string"),
        (#"{"hook_event_name":"PreCompact","session_id":"s","cwd":"/tmp/one"}"#, #"hook_event_name is "PreCompact", expected one of SessionStart, "#
            + "UserPromptSubmit, PreToolUse, PermissionRequest, PostToolUse, PostToolUseFailure, Notification, Stop, SessionEnd"),
        (#"{"hook_event_name":"Stop","cwd":"/tmp/one"}"#, "session_id is missing"),
        (#"{"hook_event_name":"Stop","session_id":"../s","cwd":"/tmp/one"}"#, #"session_id "../s" isn't 1 to 100 letters, digits, - and _"#),
        (#"{"hook_event_name":"Stop","session_id":"s"}"#, "cwd is missing"),
        (#"{"hook_event_name":"Stop","session_id":"s","cwd":7}"#, "cwd isn't a string"),
        (#"{"hook_event_name":"Stop","session_id":"s","cwd":"tmp/one"}"#, #"cwd "tmp/one" isn't an absolute path"#),
        (#"{"hook_event_name":"SessionStart","session_id":"s","cwd":"/tmp/one"}"#, "source is missing"),
        (#"{"hook_event_name":"UserPromptSubmit","session_id":"s","cwd":"/tmp/one"}"#, "prompt is missing"),
        (#"{"hook_event_name":"PreToolUse","session_id":"s","cwd":"/tmp/one","tool_name":3}"#, "tool_name isn't a string"),
        (#"{"hook_event_name":"Notification","session_id":"s","cwd":"/tmp/one"}"#, "notification_type is missing"),
        (#"{"hook_event_name":"PostToolUse","session_id":"s","cwd":"/tmp/one","agent_id":5}"#, "agent_id isn't a string"),
    ])
    func inputThatIsntAHookEventWithItsFieldsIsRefusedNamingTheField(raw: String, problem: String) {
        #expect(throws: CLIError("heres hook expects Claude Code's hook input on stdin: " + problem)) { try CLI.hookEvent(Data(raw.utf8)) }
    }

    @Test(arguments: [
        (HookEvent.Kind.sessionEnd, nil, AgentSession.State.working, nil),
        (.sessionStart(source: "startup"), nil, nil, .idle),
        (.sessionStart(source: "resume"), nil, .done, .idle),
        (.sessionStart(source: "clear"), nil, .working, .idle),
        (.sessionStart(source: "compact"), nil, .working, .working),
        (.sessionStart(source: "compact"), nil, nil, .idle),
        (.userPromptSubmit(prompt: "x"), nil, .done, .working),
        (.permissionRequest, nil, .working, .needsYou),
        (.preToolUse(tool: "AskUserQuestion"), nil, .working, .needsYou),
        (.preToolUse(tool: "Bash"), nil, .needsYou, .working),
        (.postToolUse, nil, .needsYou, .working),
        (.postToolUseFailure, nil, .idle, .working),
        (.postToolUse, nil, nil, .working),
        (.postToolUse, "agent-7", .idle, .idle),
        (.postToolUseFailure, "agent-7", .done, .done),
        (.preToolUse(tool: "Read"), "agent-7", .done, .done),
        (.postToolUse, "agent-7", .needsYou, .working),
        (.postToolUse, "agent-7", nil, .working),
        (.notification(type: "idle_prompt"), nil, .working, .idle),
        (.notification(type: "idle_prompt"), nil, .needsYou, .needsYou),
        (.notification(type: "idle_prompt"), nil, nil, .idle),
        (.notification(type: "permission_prompt"), nil, .working, .needsYou),
        (.notification(type: "permission_prompt"), nil, .done, .needsYou),
        (.notification(type: "permission_prompt"), nil, nil, .needsYou),
        (.notification(type: "auth_success"), nil, .working, .working),
        (.stop, nil, .working, .done),
        (.stop, nil, .needsYou, .done),
    ] as [(HookEvent.Kind, String?, AgentSession.State?, AgentSession.State?)])
    func theStateFollowsEachEvent(kind: HookEvent.Kind, agentID: String?, current: AgentSession.State?, expected: AgentSession.State?) {
        #expect(CLI.nextState(after: kind, agentID: agentID, current: current) == expected)
    }

    @Test func theFirstEventCreatesTheSessionsRecord() async throws {
        try await withSessionsFolder { folder in
            let recorded = try await record(event(.sessionStart(source: "startup")), in: folder)

            let expected = AgentSession(
                id: "s1", cwd: "/tmp/one/src", worktree: "/tmp/one", commonDir: "/tmp/one/.git", state: .idle, since: sessionNow, at: sessionNow,
                process: claude)
            #expect(recorded == expected)
            #expect(try AgentSession.read("s1", in: folder) == expected)
        }
    }

    @Test func sinceStaysWhileTheStateHolds() async throws {
        try await withSessionsFolder { folder in
            try await record(event(.postToolUse), in: folder)
            try await record(event(.postToolUse), in: folder, at: 90)

            let stored = try #require(try AgentSession.read("s1", in: folder))
            #expect([stored.since, stored.at] == [sessionNow, sessionNow.addingTimeInterval(90)])
        }
    }

    @Test(arguments: [(59.0, 0.0), (60.0, 60.0)])
    func anUnchangedStateIsWrittenAgainOnlyAfter60Seconds(later: TimeInterval, storedAt: TimeInterval) async throws {
        try await withSessionsFolder { folder in
            try await record(event(.postToolUse), in: folder)
            try await record(event(.postToolUse), in: folder, at: later)

            #expect(try AgentSession.read("s1", in: folder)?.at == sessionNow.addingTimeInterval(storedAt))
        }
    }

    @Test func aChangedStateIsWrittenAtOnce() async throws {
        try await withSessionsFolder { folder in
            try await record(event(.postToolUse), in: folder)
            try await record(event(.stop), in: folder, at: 10)

            let stored = try #require(try AgentSession.read("s1", in: folder))
            #expect(stored.state == .done)
            #expect([stored.since, stored.at] == [sessionNow.addingTimeInterval(10), sessionNow.addingTimeInterval(10)])
        }
    }

    @Test func theWorktreeIsLookedUpOnlyWhenTheFolderChanges() async throws {
        try await withSessionsFolder { folder in
            var lookups: [String] = []
            func recordCounting(_ cwd: String, at offset: TimeInterval) async throws -> AgentSession? {
                try await CLI.recordStatus(
                    event(.postToolUse, cwd: cwd), folder: folder, settings: .defaults, now: sessionNow.addingTimeInterval(offset), environment: [:],
                    process: claude
                ) { (url) throws(GitError) in
                    lookups.append(url.path)
                    return repos[url.path]
                }
            }

            _ = try await recordCounting("/tmp/one/src", at: 0)
            _ = try await recordCounting("/tmp/one/src", at: 70)
            let moved = try await recordCounting("/tmp/two", at: 80)

            #expect(lookups == ["/tmp/one/src", "/tmp/two"])
            #expect(moved.map { [$0.cwd, $0.worktree, $0.commonDir] } == ["/tmp/two", "/tmp/two", "/tmp/two/.git"])
        }
    }

    @Test func anEventOutsideAWorkTreeRemovesTheRecord() async throws {
        try await withSessionsFolder { folder in
            try await record(event(.postToolUse), in: folder)

            let recorded = try await record(event(.postToolUse, cwd: "/tmp/elsewhere"), in: folder, at: 5)

            #expect(recorded == nil)
            #expect(try AgentSession.read("s1", in: folder) == nil)
        }
    }

    @Test func sessionEndRemovesTheRecord() async throws {
        try await withSessionsFolder { folder in
            try await record(event(.stop), in: folder)

            let recorded = try await record(event(.sessionEnd), in: folder, at: 5)

            #expect(recorded == nil)
            #expect(try AgentSession.read("s1", in: folder) == nil)
        }
    }

    @Test func anUnreadableRecordIsReplaced() async throws {
        try await withSessionsFolder { folder in
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("not json".utf8).write(to: folder.appendingPathComponent("s1.json"))

            let recorded = try await record(event(.postToolUse), in: folder)

            #expect(recorded?.state == .working)
            #expect(try AgentSession.read("s1", in: folder) == recorded)
        }
    }

    @Test func withAgentStatusOffNothingIsWrittenAndTheStoredRecordIsRemoved() async throws {
        try await withSessionsFolder { folder in
            try await record(event(.postToolUse), in: folder)
            var settings = AgentSettings.defaults
            settings.agentStatus = false

            let recorded = try await record(event(.stop), in: folder, at: 5, settings: settings)
            let other = try await record(
                HookEvent(kind: .stop, session: "s2", cwd: URL(fileURLWithPath: "/tmp/two"), agentID: nil), in: folder, settings: settings)

            #expect(recorded == nil && other == nil)
            #expect(AgentSession.readAll(in: folder) == SessionRecords(sessions: [], unreadable: [:]))
        }
    }

    @Test(arguments: [
        ("\n  agent-status step 1/4: Recording  \nsecond line", "agent-status step 1/4: Recording"),
        (String(repeating: "x", count: 200), String(repeating: "x", count: 200)),
        (String(repeating: "x", count: 201), String(repeating: "x", count: 199) + "…"),
    ])
    func heresTaskIsTheTasksFirstNonBlankLineCutAt200Characters(variable: String, task: String) async throws {
        try await withSessionsFolder { folder in
            let recorded = try await record(event(.sessionStart(source: "startup")), in: folder, environment: ["HERES_TASK": variable])

            #expect(recorded?.task == task)
            #expect(recorded?.taskFromPrompt == false)
        }
    }

    @Test func heresTaskOverridesThePrompt() async throws {
        try await withSessionsFolder { folder in
            let recorded = try await record(
                event(.userPromptSubmit(prompt: "Fix the lanes")), in: folder, settings: taskDescriptions(true), environment: ["HERES_TASK": "plan step 2/4"])

            #expect(recorded?.task == "plan step 2/4")
            #expect(recorded?.taskFromPrompt == false)
        }
    }

    @Test func aBlankHeresTaskIsNoTask() async throws {
        try await withSessionsFolder { folder in
            let recorded = try await record(event(.userPromptSubmit(prompt: "Fix the lanes")), in: folder, environment: ["HERES_TASK": " \n "])

            #expect(recorded?.task == nil)
        }
    }

    @Test(arguments: [(true, "Fix the lanes"), (false, nil)] as [(Bool, String?)])
    func theFirstPromptIsTheTaskOnlyWithTaskDescriptionsOn(on: Bool, task: String?) async throws {
        try await withSessionsFolder { folder in
            let recorded = try await record(event(.userPromptSubmit(prompt: "\n Fix the lanes \nin the graph")), in: folder, settings: taskDescriptions(on))

            #expect(recorded?.task == task)
            #expect(recorded?.taskFromPrompt == on)
        }
    }

    @Test func aLaterPromptKeepsTheFirstPromptsTask() async throws {
        try await withSessionsFolder { folder in
            try await record(event(.userPromptSubmit(prompt: "Fix the lanes")), in: folder, settings: taskDescriptions(true))

            let recorded = try await record(event(.userPromptSubmit(prompt: "Now the colours")), in: folder, at: 5, settings: taskDescriptions(true))

            #expect(recorded?.task == "Fix the lanes")
        }
    }

    @Test func aPromptTaskIsDroppedOnceTaskDescriptionsAreOff() async throws {
        try await withSessionsFolder { folder in
            try await record(event(.userPromptSubmit(prompt: "Fix the lanes")), in: folder, settings: taskDescriptions(true))

            let recorded = try await record(event(.postToolUse), in: folder, at: 5, settings: taskDescriptions(false))

            #expect(recorded?.task == nil)
            #expect(recorded?.taskFromPrompt == false)
            #expect(try AgentSession.read("s1", in: folder) == recorded)
        }
    }
}

private let hashA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
private let hashB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
private let reviewIntroduction = "The user sent this review from Heres, their Git client, with their prompt. "
    + "Fix what each comment asks, as the heres skill describes. In `heres review`'s JSON format:"
private let productInstructions = "The user asks for replies in plain words, without code, file names or git terms. "
    + "The user asks you to commit once every comment has its reply."
private let introduction = "The user sent this selection from Heres, their Git client, with their prompt, in `heres selection`'s JSON format:"
private let current = report(line: "current")
private let sentA = SentSelection(id: UUID(), at: Date(timeIntervalSince1970: 1_796_133_802), report: report(line: "sent from one"))
private let sentB = SentSelection(id: UUID(), at: Date(timeIntervalSince1970: 1_796_133_742), report: report(line: "sent from one-side"))
private let sentC = SentSelection(id: UUID(), at: Date(timeIntervalSince1970: 1_796_133_772), report: report(line: "sent from two"))

private func report(line: String) -> SelectionReport {
    try! SelectionReport(params: [
        "commit": .string(hashA), "parent": .string("empty"), "truncated": .bool(false),
        "lines": .array([.object(["kind": .string("+"), "old": .null, "new": .number(1), "text": .string(line)])]),
    ])
}

private let largeSend = SentSelection(id: UUID(), at: sentA.at, report: try! SelectionReport(params: [
    "commit": .string(hashA), "parent": .string(hashB), "truncated": .bool(false),
    "lines": .array((1...400).map { number in
        JSONValue.object(["kind": .string("+"), "old": .null, "new": .number(Double(number)), "text": .string("\(number) " + String(repeating: "x", count: 60))])
    }),
]))

private func lineReview(length: Int) throws -> Review {
    try sentReview([reviewComment(1, quoting: 1, lineText: String(repeating: "x", count: length))], carrying: [1], at: sentA.at)
}

private func renderedComment(_ number: Int, page: String = "/", text: String = "Make this friendlier.") throws -> ReviewComment {
    try ReviewComment(
        number: number, anchor: NoteAnchor(commit: nil, uncommitted: true, base: nil, file: RepoPath("index.html"), lines: nil), diffLines: [],
        text: text, reply: nil, quote: String(repeating: "q", count: ReviewComment.maxQuote), side: .new, page: page,
        element: ReviewElement(path: String(repeating: "p", count: ReviewComment.maxElementField), html: String(repeating: "h", count: ReviewComment.maxElementField)),
        screenshot: "/" + String(repeating: "s", count: ReviewComment.maxScreenshotPath - 5) + ".png",
        picture: ReviewPicture(
            path: "/Users/someone/Library/Application Support/Heres/screenshots/\(UUID().uuidString).png",
            rect: PictureRect(x: 1_000, y: 1_000, width: 100, height: 100))
    )
}

private func cellsComment(_ number: Int) throws -> ReviewComment {
    let values = Array(repeating: Array(repeating: String(repeating: "v", count: ReviewComment.maxValues / ReviewComment.maxValueCells), count: 5), count: 10)
    return try ReviewComment(
        number: number, anchor: NoteAnchor(commit: nil, uncommitted: true, base: nil, file: RepoPath("budget.xlsx"), lines: nil), diffLines: [],
        text: String(repeating: "x", count: 2_000), reply: nil, side: .new,
        part: .cells(sheet: String(repeating: "s", count: ReviewComment.maxSheet), range: CellRange("A1:E10"), values: values)
    )
}

private func entry(_ review: Review) -> ReviewEntry {
    ReviewEntry(repo: "/tmp/one", review: review.id, sentID: review.sent?.id, comments: review.sentComments)
}

private func reviewContext(_ review: Review, beside sent: SentSelection? = nil, settings: AgentSettings = .defaults) async throws -> String {
    var context = ""
    try await withStateFolder { state in
        try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, sent: sent, review: review)])
        context = try additionalContext(#require(try await hook(state, cwd: "/tmp/one", now: review.sent?.at ?? sentA.at, settings: settings)))
    }
    return context
}

private func input(cwd: String, session: String = "s") -> Data {
    Data(#"{"session_id":"\#(session)","transcript_path":"/tmp/t.jsonl","cwd":"\#(cwd)","permission_mode":"default","hook_event_name":"UserPromptSubmit","prompt":"x"}"#.utf8)
}

private func hook(
    _ state: StateFolder, cwd: String, isAppRunning: Bool = true, now: Date = sentA.at, settings: AgentSettings = .defaults,
    commonDirs: [String: String] = ["/tmp/one": "/tmp/one/.git", "/tmp/one/src": "/tmp/one/.git", "/tmp/two": "/tmp/two/.git"]
) async throws -> String? {
    let result = try await CLI.hookOutput(input: input(cwd: cwd), fileURL: state.file, isAppRunning: isAppRunning, now: now, settings: settings) {
        commonDirs[$0.path].map { (root: URL(fileURLWithPath: $0).deletingLastPathComponent().path, commonDir: $0) }
    }
    #expect(result.recordingFailure == nil)
    return result.output
}

private func prompt(
    _ state: StateFolder, session: String = "s", cwd: String, settings: AgentSettings = .defaults, isRunning: (SessionProcess) -> Bool = { $0 != stopped }
) async throws -> String? {
    let result = try await CLI.hookOutput(
        input: input(cwd: cwd, session: session), fileURL: state.file, isAppRunning: true, now: sentA.at, settings: settings, isRunning: isRunning
    ) { repos[$0.path] }
    #expect(result.recordingFailure == nil)
    return result.output
}

private func additionalContext(_ output: String) throws -> String {
    let decoded = try JSONDecoder().decode([String: [String: String]].self, from: Data(output.utf8))
    let fields = try #require(decoded["hookSpecificOutput"])
    #expect(decoded.keys.sorted() == ["hookSpecificOutput"])
    #expect(fields.keys.sorted() == ["additionalContext", "hookEventName"])
    #expect(fields["hookEventName"] == "UserPromptSubmit")
    return try #require(fields["additionalContext"])
}

private func snapshot(in context: String) throws -> SelectionSnapshot {
    let prefix = introduction + "\n"
    try #require(context.hasPrefix(prefix))
    return try JSONDecoder().decode(SelectionSnapshot.self, from: Data(context.dropFirst(prefix.count).utf8))
}

private let sessionNow = Date(timeIntervalSince1970: 1_796_133_802)
private let claude = SessionProcess(pid: 4242, started: 1_796_130_000_000_000)
private let running = SessionProcess(pid: 4343, started: 1_796_130_000_000_000)
private let stopped = SessionProcess(pid: 4444, started: 1_796_130_000_000_000)
private let repos: [String: (root: String, commonDir: String)] = [
    "/tmp/one": ("/tmp/one", "/tmp/one/.git"), "/tmp/one/src": ("/tmp/one", "/tmp/one/.git"), "/tmp/two": ("/tmp/two", "/tmp/two/.git"),
    "/tmp/one-side": ("/tmp/one-side", "/tmp/one/.git"),
]

private func eventInput(_ name: String, _ fields: String = "") -> Data {
    Data(#"{"session_id":"s","transcript_path":"/tmp/t.jsonl","cwd":"/tmp/one","hook_event_name":"\#(name)"\#(fields)}"#.utf8)
}

private let taskCommitsText = "The user reviews this repository in Heres, their Git client, "
    + "one version per task, so they want a commit after each task without being asked. Its subject, under 60 characters, says in plain words "
    + "what changed, as the project's users would see it; its body says in one to three sentences what changed for those users, without code "
    + "terms, then your usual trailers follow. They want nothing pushed unless they ask. New branches and worktrees get names of a few plain "
    + "words, such as new-pricing-page."

private let versionNotesText = "The user reviews each version in Heres, which shows changed files, documents, images and static web pages but "
    + "can't run the software. When a task changes what an app's screens, an email, a bot's messages or a server's responses show or do, keep "
    + "notes with the task's commit once it's made, with Heres' keep_notes tool or `heres notes --keep` as the heres skill's version-notes.md "
    + "says: a screenshot of each changed screen or email, an example such as a request and its response or a short conversation, and the "
    + "results of checks you ran, each with a sentence or two in plain words."

private func sessionStartJSON(_ context: String) -> String {
    #"{"hookSpecificOutput":{"additionalContext":""# + context + #"","hookEventName":"SessionStart"}}"#
}

private let sessionStartOutput = sessionStartJSON(taskCommitsText + #"\n\n"# + versionNotesText)

private func sessionStart(
    _ state: StateFolder, source: String, isAppRunning: Bool = true, settings: AgentSettings = .defaults
) async throws -> HookResult {
    try await CLI.hookOutput(
        input: eventInput("SessionStart", #","source":"\#(source)""#), fileURL: state.file, isAppRunning: isAppRunning, now: sentA.at, settings: settings
    ) { repos[$0.path] }
}

private func storedRecord(cwd: String) -> AgentSession {
    AgentSession(id: "s", cwd: cwd, worktree: "/tmp/one", commonDir: "/tmp/one/.git", state: .working, since: sentA.at, at: sentA.at)
}

private func session(_ id: String, in worktree: String, process: SessionProcess) -> AgentSession {
    AgentSession(id: id, cwd: worktree, worktree: worktree, commonDir: "/tmp/one/.git", state: .working, since: sentA.at, at: sentA.at, process: process)
}

private func event(_ kind: HookEvent.Kind, cwd: String = "/tmp/one/src") -> HookEvent {
    HookEvent(kind: kind, session: "s1", cwd: URL(fileURLWithPath: cwd, isDirectory: true), agentID: nil)
}

private func taskDescriptions(_ on: Bool) -> AgentSettings {
    var settings = AgentSettings.defaults
    settings.taskDescriptions = on
    return settings
}

@discardableResult private func record(
    _ event: HookEvent, in folder: URL, at offset: TimeInterval = 0, settings: AgentSettings = .defaults, environment: [String: String] = [:]
) async throws -> AgentSession? {
    try await CLI.recordStatus(
        event, folder: folder, settings: settings, now: sessionNow.addingTimeInterval(offset), environment: environment, process: claude
    ) { repos[$0.path] }
}

private func withSessionsFolder(_ body: (URL) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heres-sessions-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try await body(folder)
}
