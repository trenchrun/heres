import Foundation
import GitCore
import os
import Testing
@testable import heres_cli

@Suite struct ChannelNoticesTests {
    @Test func aSendAndASendReviewOfTheWorktreesWindowGiveNoticesMatchedThroughASymlink() async throws {
        let review = try sentReview([reviewComment(1), reviewComment(2)], carrying: [1, 2], at: started)
        try await withStateFolder { state in
            let root = state.folder.appendingPathComponent("repo", isDirectory: true), link = state.folder.appendingPathComponent("link")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root)
            let window = WindowSelection(repo: link.path, commonDir: link.path + "/.git", report: .empty, sent: sent(), review: review)
            var known: Set<UUID> = []

            let notices = CLI.channelNotices(in: SelectionSnapshot(windows: [window]), root: root.path, since: started, known: &known) { _ in false }

            #expect(notices == [
                ChannelNotice(kind: .selection, id: try #require(window.sent?.id), repo: link.path, comments: nil),
                ChannelNotice(kind: .review, id: try #require(review.sent?.id), repo: link.path, comments: 2),
            ])
            #expect(known == Set(notices.map(\.id)))
        }
    }

    @Test func windowsOfAnotherWorktreeOfTheRepositoryOrOfAnotherRepositoryGiveNone() throws {
        let review = try sentReview([reviewComment(1)], carrying: [1], at: started)
        let snapshot = SelectionSnapshot(windows: [
            WindowSelection(repo: "/tmp/one-side", commonDir: "/tmp/one/.git", report: .empty, sent: sent(), review: review),
            WindowSelection(repo: "/tmp/two", commonDir: "/tmp/two/.git", report: .empty, sent: sent(), review: review),
        ])
        var known: Set<UUID> = []

        #expect(CLI.channelNotices(in: snapshot, root: "/tmp/one", since: started, known: &known) { _ in false }.isEmpty)
        #expect(known.isEmpty)
    }

    @Test func aSendMadeBeforeTheStartGivesNoneAndOneMadeAtItDoes() throws {
        let before = sent(at: started.addingTimeInterval(-1)), at = sent(at: started)
        let snapshot = SelectionSnapshot(windows: [window(sent: before), window(sent: at)])
        var known: Set<UUID> = []

        let notices = CLI.channelNotices(in: snapshot, root: "/tmp/one", since: started, known: &known) { _ in false }

        #expect(notices.map(\.id) == [at.id])
    }

    @Test func eachSendGivesOneNoticeThroughKnown() throws {
        let first = sent(), second = sent()
        var known: Set<UUID> = []

        let once = CLI.channelNotices(in: SelectionSnapshot(windows: [window(sent: first)]), root: "/tmp/one", since: started, known: &known) { _ in false }
        let again = CLI.channelNotices(
            in: SelectionSnapshot(windows: [window(sent: first), window(sent: second)]), root: "/tmp/one", since: started, known: &known) { _ in false }

        #expect(once.map(\.id) == [first.id])
        #expect(again.map(\.id) == [second.id])
    }

    @Test func aDeliveredSendGivesNone() throws {
        let taken = sent(), pending = sent()
        var known: Set<UUID> = []

        let notices = CLI.channelNotices(
            in: SelectionSnapshot(windows: [window(sent: taken), window(sent: pending)]), root: "/tmp/one", since: started, known: &known) { $0 == taken.id }

        #expect(notices.map(\.id) == [pending.id])
    }

    @Test func noticesFollowTheWindowsOrderWithASelectionBeforeItsWindowsReview() throws {
        let review = try sentReview([reviewComment(1)], carrying: [1], at: started), later = try sentReview([reviewComment(1)], carrying: [1], at: started)
        let first = sent(), second = sent()
        let snapshot = SelectionSnapshot(windows: [
            WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: .empty, review: review), window(sent: first),
            WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: .empty, sent: second, review: later),
        ])
        var known: Set<UUID> = []

        let notices = CLI.channelNotices(in: snapshot, root: "/tmp/one", since: started, known: &known) { _ in false }

        #expect(notices.map(\.id) == [try #require(review.sent?.id), first.id, second.id, try #require(later.sent?.id)])
        #expect(notices.map(\.kind) == [.review, .selection, .selection, .review])
    }

    @Test func aSelectionsParamsNameTakeSendAndTheIDWithStringMeta() {
        let id = UUID()

        let params = ChannelNotice(kind: .selection, id: id, repo: "/tmp/one", comments: nil).params

        #expect(params == .object([
            "content": .string(
                "The user sent a selection from Heres, from the window of /tmp/one. Call the take_send tool with id \(id.uuidString) to read it, "
                    + "and use it as the selection they mean."),
            "meta": .object(["kind": "selection", "id": .string(id.uuidString), "repo": "/tmp/one"]),
        ]))
    }

    @Test(arguments: [(1, "1 comment"), (3, "3 comments")])
    func aReviewsParamsCountItsCommentsAndAskForFixesAndReplies(count: Int, comments: String) {
        let id = UUID()

        let params = ChannelNotice(kind: .review, id: id, repo: "/tmp/one", comments: count).params

        #expect(params == .object([
            "content": .string(
                "The user sent a review with \(comments) from Heres, from the window of /tmp/one. Call the take_send tool with id \(id.uuidString) "
                    + "to read it, then fix what each comment asks and reply to each with reply_to_review."),
            "meta": .object(["kind": "review", "id": .string(id.uuidString), "repo": "/tmp/one"]),
        ]))
    }

    @Test func metaKeysHoldOnlyLettersAndItsValuesAreStrings() {
        let params = ChannelNotice(kind: .review, id: UUID(), repo: "/tmp/one", comments: 2).params

        guard case .object(let fields) = params, case .object(let meta) = fields["meta"] else { Issue.record("meta isn't an object"); return }
        #expect(meta.keys.allSatisfy { key in key.allSatisfy(\.isLetter) })
        #expect(meta.values.allSatisfy { if case .string = $0 { true } else { false } })
    }
}

@Suite struct WatchSendsTests {
    @Test func aSendWrittenAfterTheWatchStartsGivesOneNotice() async throws {
        try await withStateFolder { state in
            try state.write([])
            let send = Recorded<SentSelection>(), notices = Recorded<ChannelNotice>()
            let isAppRunning = appRunning { call in
                if call == 2 {
                    let sent = SentSelection(id: UUID(), at: Date(), report: .empty)
                    try? state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: .empty, sent: sent)])
                    send.append(sent)
                }
                return true
            }

            try await watching(state, isAppRunning: isAppRunning, notices: notices) {
                try await eventually { !notices.items.isEmpty }
                try await Task.sleep(for: .milliseconds(200))
            }

            let sent = try #require(send.items.first)
            #expect(notices.items == [ChannelNotice(kind: .selection, id: sent.id, repo: "/tmp/one", comments: nil)])
        }
    }

    @Test func noNoticeIsGivenWhileHeresIsntRunning() async throws {
        try await withStateFolder { state in
            try state.write([])
            let checks = Recorded<Int>(), notices = Recorded<ChannelNotice>()
            let isAppRunning = appRunning { call in
                if call == 2 { try? state.write([window(sent: SentSelection(id: UUID(), at: Date(), report: .empty))]) }
                checks.append(call)
                return false
            }

            try await watching(state, isAppRunning: isAppRunning, notices: notices) {
                try await eventually { checks.items.count >= 6 }
            }

            #expect(notices.items.isEmpty)
        }
    }

    @Test func anUnreadableFileIsLoggedOnceAndTheWatchGoesOn() async throws {
        try await withStateFolder { state in
            try Data("{".utf8).write(to: state.file)
            let notices = Recorded<ChannelNotice>(), logs = Recorded<String>()
            let isAppRunning = appRunning { call in
                if call == 6 { try? state.write([window(sent: SentSelection(id: UUID(), at: Date(), report: .empty))]) }
                return true
            }

            try await watching(state, isAppRunning: isAppRunning, notices: notices, logs: logs) {
                try await eventually { !notices.items.isEmpty }
            }

            #expect(logs.items.count == 1)
            #expect(logs.items.first?.hasPrefix("The selection file \(state.file.path) can't be read: ") == true)
            #expect(notices.items.count == 1)
        }
    }
}

private let started = Date(timeIntervalSince1970: 1_796_133_800)

private func sent(at: Date = started.addingTimeInterval(2)) -> SentSelection {
    SentSelection(id: UUID(), at: at, report: .empty)
}

private func window(sent: SentSelection) -> WindowSelection {
    WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: .empty, sent: sent)
}

private func watching(
    _ state: StateFolder, isAppRunning: @escaping @Sendable () -> Bool, notices: Recorded<ChannelNotice>, logs: Recorded<String> = Recorded(),
    while body: () async throws -> Void
) async throws {
    let environment = MCPEnvironment(
        defaultFolder: state.folder, stateFile: state.file, isAppRunning: isAppRunning, openInApp: { _, _ in }, progressInterval: .milliseconds(50),
        version: "test")
    let watch = Task {
        await CLI.watchSends(
            environment: environment, root: "/tmp/one", notify: { notices.append($0) }, log: { logs.append($0) }, pollInterval: .milliseconds(50))
    }
    defer { watch.cancel() }
    try await body()
    watch.cancel()
    await watch.value
}

private func eventually(_ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(5)
    while !condition() {
        try #require(ContinuousClock.now < deadline, "the condition didn't hold within 5 seconds")
        try await Task.sleep(for: .milliseconds(10))
    }
}

final class Recorded<Item: Sendable>: Sendable {
    private let lock = OSAllocatedUnfairLock<[Item]>(initialState: [])

    var items: [Item] { lock.withLock { $0 } }

    func append(_ item: Item) {
        lock.withLock { $0.append(item) }
    }
}
