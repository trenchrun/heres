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

private func input(cwd: String) -> Data {
    Data(#"{"session_id":"s","transcript_path":"/tmp/t.jsonl","cwd":"\#(cwd)","permission_mode":"default","hook_event_name":"UserPromptSubmit","prompt":"x"}"#.utf8)
}

private func hook(
    _ state: StateFolder, cwd: String, isAppRunning: Bool = true, now: Date = sentA.at,
    commonDirs: [String: String] = ["/tmp/one": "/tmp/one/.git", "/tmp/one/src": "/tmp/one/.git", "/tmp/two": "/tmp/two/.git"]
) async throws -> String? {
    try await CLI.hookOutput(input: input(cwd: cwd), fileURL: state.file, isAppRunning: isAppRunning, now: now) { commonDirs[$0.path] }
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
