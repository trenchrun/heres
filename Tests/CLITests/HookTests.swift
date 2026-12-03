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

            let output = try await CLI.hookOutput(input: input(cwd: "/tmp/one"), fileURL: state.file, isAppRunning: true, now: sentA.at) {
                (_) throws(GitError) in throw .failed(exitCode: 128, stderr: "git ran")
            }

            #expect(output == nil)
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
            var settings = AgentSettings.defaults
            settings.promptHook = false

            var ranGit = false
            let output = try await CLI.hookOutput(input: input(cwd: "/tmp/one"), fileURL: state.file, isAppRunning: true, now: sentA.at, settings: settings) {
                (_) throws(GitError) in
                ranGit = true
                return "/tmp/one/.git"
            }

            #expect(output == nil)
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

    @Test(arguments: [
        "not json", "[]", #"{"hook_event_name":"Stop","cwd":"/tmp/one"}"#, #"{"hook_event_name":"UserPromptSubmit","prompt":"x"}"#,
        #"{"hook_event_name":"UserPromptSubmit","cwd":"tmp/one"}"#, #"{"hook_event_name":"UserPromptSubmit","cwd":7}"#,
    ])
    func inputOtherThanAUserPromptSubmitWithAnAbsoluteCwdIsAnError(raw: String) async throws {
        try await withStateFolder { state in
            let error = await #expect(throws: CLIError.self) {
                try await CLI.hookOutput(input: Data(raw.utf8), fileURL: state.file, isAppRunning: true, now: sentA.at) { _ in "/tmp/one/.git" }
            }
            #expect(error?.message.hasPrefix("heres hook expects Claude Code's UserPromptSubmit hook input on stdin: ") == true)
        }
    }
}

private let hashA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
private let hashB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
private let reviewIntroduction = "The user sent this review from Heres, the Git history viewer, with their prompt. "
    + "Fix what each comment asks, as the heres skill describes. In `heres review`'s JSON format:"
private let introduction = "The user sent this selection from Heres, the Git history viewer, with their prompt, in `heres selection`'s JSON format:"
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

private func input(cwd: String) -> Data {
    Data(#"{"session_id":"s","transcript_path":"/tmp/t.jsonl","cwd":"\#(cwd)","permission_mode":"default","hook_event_name":"UserPromptSubmit","prompt":"x"}"#.utf8)
}

private func hook(
    _ state: StateFolder, cwd: String, isAppRunning: Bool = true, now: Date = sentA.at, settings: AgentSettings = .defaults,
    commonDirs: [String: String] = ["/tmp/one": "/tmp/one/.git", "/tmp/one/src": "/tmp/one/.git", "/tmp/two": "/tmp/two/.git"]
) async throws -> String? {
    try await CLI.hookOutput(input: input(cwd: cwd), fileURL: state.file, isAppRunning: isAppRunning, now: now, settings: settings) { commonDirs[$0.path] }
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
