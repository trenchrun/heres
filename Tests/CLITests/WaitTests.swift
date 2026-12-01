import Foundation
import GitCore
import os
import Testing
@testable import heres_cli

@Suite struct TakeSendTests {
    @Test func onlyTheFirstCallTakesASend() async throws {
        try await withStateFolder { state in
            let id = UUID()

            let takes = try [id, id, UUID()].map { try CLI.takeSend($0, folder: state.delivered) }

            #expect(takes == [true, false, true])
        }
    }

    @Test func aMissingDeliveredFolderIsCreated() async throws {
        try await withStateFolder { state in
            let folder = state.folder.appendingPathComponent("missing/delivered", isDirectory: true)

            let takes = try [sentA.id, sentA.id].map { try CLI.takeSend($0, folder: folder) }

            #expect(takes == [true, false])
        }
    }
}

@Suite struct WaitForSendTests {
    @Test func aSendMadeAfterTheWaitStartsIsReturnedAsSentAndTaken() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current)])

            let window = try await CLI.waitForSend(fileURL: state.file, timeout: .milliseconds(500), isAppRunning: appRunning { call in
                if call == 2 { try? state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: current, sent: sentA)]) }
                return true
            }, pollInterval: .milliseconds(50))

            #expect(window == WindowSelection(repo: "/tmp/one", report: sentA.report))
            #expect(try CLI.takeSend(sentA.id, folder: state.delivered) == false)
        }
    }

    @Test func aSendAlreadyInTheFileIsIgnored() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", report: current, sent: sentA)])

            let window = try await CLI.waitForSend(fileURL: state.file, timeout: .milliseconds(300), isAppRunning: { true }, pollInterval: .milliseconds(50))

            #expect(window == nil)
            #expect(try CLI.takeSend(sentA.id, folder: state.delivered) == true)
        }
    }

    @Test func aNewSendAlreadyTakenIsSkippedForALaterOne() async throws {
        try await withStateFolder { state in
            try state.write([])
            #expect(try CLI.takeSend(sentA.id, folder: state.delivered))

            let window = try await CLI.waitForSend(fileURL: state.file, timeout: .milliseconds(500), isAppRunning: appRunning { call in
                if call == 2 { try? state.write([WindowSelection(repo: "/tmp/one", report: current, sent: sentA)]) }
                if call == 3 { try? state.write([WindowSelection(repo: "/tmp/one", report: current, sent: sentB)]) }
                return true
            }, pollInterval: .milliseconds(50))

            #expect(window == WindowSelection(repo: "/tmp/one", report: sentB.report))
        }
    }

    @Test func anAppThatIsntRunningIsAnError() async throws {
        try await withStateFolder { state in
            await #expect(throws: CLIError("Heres isn't running.")) {
                try await CLI.waitForSend(fileURL: state.file, timeout: .milliseconds(500), isAppRunning: { false }, pollInterval: .milliseconds(50))
            }
        }
    }

    @Test func anAppThatQuitsDuringTheWaitIsAnError() async throws {
        try await withStateFolder { state in
            try state.write([])

            await #expect(throws: CLIError("Heres quit.")) {
                try await CLI.waitForSend(
                    fileURL: state.file, timeout: .milliseconds(500), isAppRunning: appRunning { $0 == 1 }, pollInterval: .milliseconds(50)
                )
            }
        }
    }

    @Test func aMissingStateFolderIsAnErrorNamingIt() async throws {
        try await withStateFolder { state in
            let missing = state.folder.appendingPathComponent("missing", isDirectory: true)

            let error = await #expect(throws: CLIError.self) {
                let file = missing.appendingPathComponent("selection.json")
                return try await CLI.waitForSend(fileURL: file, timeout: .milliseconds(500), isAppRunning: { true }, pollInterval: .milliseconds(50))
            }
            #expect(error?.message.hasPrefix("The selection folder \(missing.path) can't be watched: ") == true)
        }
    }
}

private let hashA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
private let hashB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
private let current = report(commit: hashB, line: "current")
private let sentA = SentSelection(id: UUID(), at: Date(timeIntervalSince1970: 1_796_133_802), report: report(commit: hashA, line: "sent first"))
private let sentB = SentSelection(id: UUID(), at: Date(timeIntervalSince1970: 1_796_133_862), report: report(commit: hashA, line: "sent second"))

private func report(commit: String, line: String) -> SelectionReport {
    try! SelectionReport(params: [
        "commit": .string(commit), "parent": .string("empty"), "truncated": .bool(false),
        "lines": .array([.object(["kind": .string("+"), "old": .null, "new": .number(1), "text": .string(line)])]),
    ])
}

private func appRunning(_ answer: @escaping @Sendable (Int) -> Bool) -> @Sendable () -> Bool {
    let calls = OSAllocatedUnfairLock(initialState: 0)
    return {
        answer(calls.withLock { count in
            count += 1
            return count
        })
    }
}

struct StateFolder {
    let folder: URL

    var file: URL { folder.appendingPathComponent("selection.json") }
    var delivered: URL { SelectionSnapshot.deliveredFolder(besides: file) }

    func write(_ windows: [WindowSelection]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(SelectionSnapshot(windows: windows)).write(to: file, options: .atomic)
    }
}

func withStateFolder(_ body: (StateFolder) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heres-wait-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try await body(StateFolder(folder: folder))
}
