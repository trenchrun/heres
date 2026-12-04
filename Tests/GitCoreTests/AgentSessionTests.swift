import Foundation
import GitCore
import Testing

private let now = Date(timeIntervalSince1970: 1_796_133_802)
private let process = SessionProcess(pid: 4242, started: 1_796_130_000_123_456)

private func session(
    id: String = "s1", state: AgentSession.State = .working, at: Date = now, process: SessionProcess? = process,
    task: String? = "agent-status step 1/4: Recording"
) -> AgentSession {
    AgentSession(
        id: id, cwd: "/tmp/one/src", worktree: "/tmp/one", commonDir: "/tmp/one/.git", state: state, since: now.addingTimeInterval(-60), at: at,
        process: process, task: task, taskFromPrompt: false)
}

private func withFolder(_ body: (URL) throws -> Void) throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heres-sessions-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try body(folder)
}

private func store(_ text: String, as name: String, in folder: URL) throws -> URL {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appendingPathComponent(name)
    try Data(text.utf8).write(to: url)
    return url
}

private func record(id: String = "s1", version: String = "1", state: String = #""working""#, process: String = #","process":{"pid":7,"started":9}"#) -> String {
    #"{"at":"2026-12-01T14:03:22Z","commonDir":"/tmp/one/.git","cwd":"/tmp/one","id":"\#(id)","since":"2026-12-01T14:02:22Z","state":\#(state),"#
        + #""taskFromPrompt":false,"version":\#(version),"worktree":"/tmp/one"\#(process)}"#
}

@Suite struct AgentSessionTests {
    @Test func theFolderIsSessionsBesideTheStateFile() {
        let folder = AgentSession.folder(besides: URL(fileURLWithPath: "/tmp/heres/selection.json"))

        #expect(folder == URL(fileURLWithPath: "/tmp/heres/sessions", isDirectory: true))
    }

    @Test func aRecordRoundTripsThroughItsFile() throws {
        try withFolder { folder in
            let written = session()

            try written.write(in: folder)

            #expect(try AgentSession.read("s1", in: folder) == written)
        }
    }

    @Test func aRecordsFileHoldsItsFieldsWithISO8601TimesAndLeavesOutAMissingProcessAndTask() throws {
        try withFolder { folder in
            try session(state: .needsYou, process: nil, task: nil).write(in: folder)

            let text = try String(contentsOf: folder.appendingPathComponent("s1.json"), encoding: .utf8)

            #expect(text == #"{"at":"2026-12-01T14:03:22Z","commonDir":"/tmp/one/.git","cwd":"/tmp/one/src","id":"s1","#
                + #""since":"2026-12-01T14:02:22Z","state":"needsYou","taskFromPrompt":false,"version":1,"worktree":"/tmp/one"}"#)
        }
    }

    @Test func aSessionWithoutARecordReadsAsNil() throws {
        try withFolder { folder in
            let read = try AgentSession.read("s1", in: folder)

            #expect(read == nil)
        }
    }

    @Test(arguments: [
        (record(version: "2"), "version", "2 isn't one this version of Heres reads"),
        (record(state: #""busy""#), "state", #"expected idle, working, needsYou or done, got "busy""#),
        (record(state: "3"), "state", "expected a string"),
        (record(id: "s2"), "id", "expected s1, the file's name, got s2"),
        (record(process: #","process":{"pid":7}"#), "process.started", "is missing"),
        (#"{"version":1}"#, "id", "is missing"),
        ("not json", nil, "expected a JSON object"),
    ] as [(String, String?, String)])
    func anInvalidRecordIsRefusedNamingTheFieldAndTheFile(text: String, field: String?, reason: String) throws {
        try withFolder { folder in
            let url = try store(text, as: "s1.json", in: folder)

            let named = field.map { "\($0) in \(url.path)" } ?? url.path
            #expect(throws: GitError.invalidRequest(field: named, reason: reason)) { try AgentSession.read("s1", in: folder) }
        }
    }

    @Test(arguments: ["", "a/b", "../s1", "s 1", "é", String(repeating: "a", count: 101)])
    func anInvalidIDIsRefused(id: String) throws {
        try withFolder { folder in
            #expect(!AgentSession.isValidID(id))
            #expect(throws: GitError.self) { try AgentSession.read(id, in: folder) }
            #expect(throws: GitError.self) { try session(id: id).write(in: folder) }
            #expect(throws: GitError.self) { try AgentSession.remove(id, in: folder) }
        }
    }

    @Test(arguments: ["a", "0b0e6c1e-5f4a-4c43-9e7a-3a1d2f6b8c90", "A_b-9", String(repeating: "a", count: 100)])
    func anIDOfAtMost100LettersDigitsDashesAndUnderscoresIsValid(id: String) {
        #expect(AgentSession.isValidID(id))
    }

    @Test func aStoredRecordWithAnInvalidIDIsRefused() throws {
        try withFolder { folder in
            let url = try store(record(id: "a b"), as: "a b.json", in: folder)

            let records = AgentSession.readAll(in: folder)

            #expect(records.sessions.isEmpty)
            #expect(records.unreadable.keys.map(\.lastPathComponent) == [url.lastPathComponent])
        }
    }

    @Test func readAllListsAnUnreadableFileWithItsReasonBesideTheGoodRecords() throws {
        try withFolder { folder in
            let one = session(id: "s1"), two = session(id: "s2", state: .done, process: nil)
            try one.write(in: folder)
            try two.write(in: folder)
            let bad = try store(record(id: "s3", version: "2"), as: "s3.json", in: folder)
            _ = try store("ignored", as: "notes.txt", in: folder)

            let records = AgentSession.readAll(in: folder)

            #expect(records.sessions.sorted { $0.id < $1.id } == [one, two])
            #expect(records.unreadable == [bad: "Invalid version in \(bad.path): 2 isn't one this version of Heres reads."])
        }
    }

    @Test func aMissingFolderHasNoRecords() throws {
        try withFolder { folder in
            let records = AgentSession.readAll(in: folder)

            #expect(records == SessionRecords(sessions: [], unreadable: [:]))
        }
    }

    @Test func removingARecordLeavesTheOthersAndRemovingAMissingOneIsNoError() throws {
        try withFolder { folder in
            try session(id: "s1").write(in: folder)
            try session(id: "s2").write(in: folder)

            try AgentSession.remove("s1", in: folder)
            try AgentSession.remove("s1", in: folder)
            try AgentSession.remove("s3", in: folder.appendingPathComponent("missing"))

            #expect(AgentSession.readAll(in: folder).sessions.map(\.id) == ["s2"])
        }
    }

    @Test(arguments: [true, false])
    func aRecordWithAProcessIsLiveWhileItRuns(running: Bool) {
        var asked: [SessionProcess] = []

        let live = session(at: now.addingTimeInterval(-86_400)).isLive(now: now) { checked in
            asked.append(checked)
            return running
        }

        #expect(live == running)
        #expect(asked == [process])
    }

    @Test(arguments: [(43_140.0, true), (43_200.0, false)])
    func aRecordWithoutAProcessIsLiveUntil12HoursAfterItsLastEvent(age: TimeInterval, live: Bool) {
        let record = session(at: now.addingTimeInterval(-age), process: nil)

        #expect(record.isLive(now: now) { _ in true } == live)
    }
}
