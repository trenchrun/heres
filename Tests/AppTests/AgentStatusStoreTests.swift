import Foundation
import GitCore
import Testing
@testable import Heres

private let now = Date(timeIntervalSince1970: 1_796_133_802)
private let one = "/repos/one/.git"
private let two = "/repos/two/.git"
private let running = SessionProcess(pid: 4_242, started: 1_796_000_000_000_000)
private let stopped = SessionProcess(pid: 4_343, started: 1_796_000_000_000_000)

private func session(
    _ id: String, in commonDir: String = one, worktree: String? = nil, state: AgentSession.State = .working, process: SessionProcess? = running,
    at: Date = now, task: String? = nil, fromPrompt: Bool = false
) -> AgentSession {
    let root = (commonDir as NSString).deletingLastPathComponent
    return AgentSession(
        id: id, cwd: root, worktree: worktree ?? root, commonDir: commonDir, state: state, since: at - 300, at: at, process: process, task: task,
        taskFromPrompt: fromPrompt)
}

private func sessions(_ reply: [String: JSONValue]) -> [JSONValue] {
    guard case .array(let sessions) = reply["sessions"] else { return [] }
    return sessions
}

private func tasks(_ reply: [String: JSONValue]) -> [JSONValue?] {
    sessions(reply).map { session in
        guard case .object(let fields) = session else { return nil }
        return fields["task"]
    }
}

private final class Calls {
    var keys: [Set<RepoKey>] = []
    var turns: [Set<String>] = []
}

private struct Folders {
    let root: URL
    var sessions: URL { root.appendingPathComponent("sessions", isDirectory: true) }
    var settingsFile: URL { root.appendingPathComponent("settings.json", isDirectory: false) }

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("heres-agent-status-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    @MainActor func store() -> AgentStatusStore {
        AgentStatusStore(folder: sessions, settingsFile: settingsFile, isRunning: { $0 == running }, now: { now })
    }

    func record(_ session: AgentSession) throws {
        try session.write(in: sessions)
    }

    func settings(_ text: String) throws {
        try Data(text.utf8).write(to: settingsFile)
    }

    func hasRecord(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: sessions.appendingPathComponent(name, isDirectory: false).path)
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

@Suite @MainActor struct AgentStatusStoreTests {
    @Test func aLiveRecordIsKeptAndAStoppedProcesssRecordDeleted() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("live"))
        try folders.record(session("gone", process: stopped))
        let store = folders.store()

        store.refresh()

        #expect(sessions(store.replyData(commonDir: one)).count == 1)
        #expect(folders.hasRecord("live.json"))
        #expect(!folders.hasRecord("gone.json"))
    }

    @Test func anExpiredRecordWithoutAProcessIsDeleted() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("recent", process: nil, at: now - 60))
        try folders.record(session("expired", process: nil, at: now - AgentSession.expiry))
        let store = folders.store()

        store.refresh()

        #expect(sessions(store.replyData(commonDir: one)).count == 1)
        #expect(folders.hasRecord("recent.json"))
        #expect(!folders.hasRecord("expired.json"))
    }

    @Test func anUnreadableRecordIsDeleted() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("live"))
        try Data("not json".utf8).write(to: folders.sessions.appendingPathComponent("broken.json"))
        let store = folders.store()

        store.refresh()

        #expect(!folders.hasRecord("broken.json"))
        #expect(sessions(store.replyData(commonDir: one)).count == 1)
    }

    @Test func aReplyHoldsTheRepositorysSessionsOnlyWithTheirTimes() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("a", worktree: "/repos/one-feature", state: .needsYou, task: "agent-status step 4/4: The app"))
        try folders.record(session("b", in: two))
        let store = folders.store()

        store.refresh()

        #expect(store.replyData(commonDir: "/repos/one/x/../.git/") == [
            "sessions": .array([.object([
                "worktree": .string("/repos/one-feature"), "state": .string("needsYou"), "since": .string("2026-12-01T13:58:22Z"),
                "at": .string("2026-12-01T14:03:22Z"), "task": .string("agent-status step 4/4: The app"),
            ])]),
        ])
    }

    @Test func aRepositoryWithoutSessionsHasAnEmptyReply() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("b", in: two))
        let store = folders.store()

        store.refresh()

        #expect(store.replyData(commonDir: one) == ["sessions": .array([])])
    }

    @Test func aPromptTaskIsHiddenWhileTaskDescriptionsIsOff() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("prompt", task: "Fix the lanes", fromPrompt: true))
        let store = folders.store()

        store.refresh()

        #expect(tasks(store.replyData(commonDir: one)) == [.null])
    }

    @Test func aPromptTaskShowsWithTaskDescriptionsOn() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.settings(#"{"version": 1, "taskDescriptions": true}"#)
        try folders.record(session("prompt", task: "Fix the lanes", fromPrompt: true))
        let store = folders.store()

        store.refresh()

        #expect(tasks(store.replyData(commonDir: one)) == [.string("Fix the lanes")])
    }

    @Test func aNamedTaskShowsWithTaskDescriptionsOff() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("named", task: "Fix the lanes"))
        let store = folders.store()

        store.refresh()

        #expect(tasks(store.replyData(commonDir: one)) == [.string("Fix the lanes")])
    }

    @Test func onChangeNamesOnlyTheRepositoryThatChanged() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("a"))
        try folders.record(session("b", in: two))
        let store = folders.store()
        let calls = Calls()
        store.onChange = { calls.keys.append($0) }
        store.refresh()
        calls.keys = []

        try folders.record(session("b", in: two, state: .done))
        store.refresh()

        #expect(calls.keys == [[RepoKey(root: two)]])
    }

    @Test func onChangeNamesARepositoryWhoseLastSessionWentAway() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("a"))
        let store = folders.store()
        let calls = Calls()
        store.onChange = { calls.keys.append($0) }
        store.refresh()
        calls.keys = []

        try AgentSession.remove("a", in: folders.sessions)
        store.refresh()

        #expect(calls.keys == [[RepoKey(root: one)]])
    }

    @Test func onChangeIsNotCalledWhenNothingChanged() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("a"))
        let store = folders.store()
        let calls = Calls()
        store.onChange = { calls.keys.append($0) }
        store.refresh()
        calls.keys = []

        store.refresh()

        #expect(calls.keys.isEmpty)
    }

    @Test func aSettingsChangeCallsOnChangeOnceWithTheRepositoriesItAffects() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("prompt", task: "Fix the lanes", fromPrompt: true))
        try folders.record(session("b", in: two))
        let store = folders.store()
        let calls = Calls()
        store.onChange = { calls.keys.append($0) }
        store.refresh()
        calls.keys = []

        try folders.settings(#"{"version": 1, "taskDescriptions": true}"#)
        store.refresh()

        #expect(calls.keys == [[RepoKey(root: one)]])
    }

    @Test func aDockBadgeChangeCallsOnChangeWithoutRepositories() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("a"))
        let store = folders.store()
        let calls = Calls()
        store.onChange = { calls.keys.append($0) }
        store.refresh()
        calls.keys = []

        try folders.settings(#"{"version": 1, "dockBadge": true}"#)
        store.refresh()

        #expect(calls.keys == [[]])
    }

    @Test func needsYouCountCountsEveryRepository() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("a", state: .needsYou))
        try folders.record(session("b", state: .working))
        try folders.record(session("c", in: two, state: .needsYou))
        try folders.record(session("d", in: two, state: .needsYou, process: stopped))
        let store = folders.store()

        store.refresh()

        #expect(store.needsYouCount == 2)
    }

    @Test func withAgentStatusOffNoSessionIsKept() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.settings(#"{"version": 1, "agentStatus": false}"#)
        try folders.record(session("a", state: .needsYou))
        let store = folders.store()

        store.refresh()

        #expect(store.replyData(commonDir: one) == ["sessions": .array([])])
        #expect(store.needsYouCount == 0)
    }

    @Test func anUnreadableSettingsFileCountsAsAgentStatusOff() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.settings("not json")
        try folders.record(session("a", state: .needsYou))
        let store = folders.store()

        store.refresh()

        #expect(store.replyData(commonDir: one) == ["sessions": .array([])])
        #expect(store.needsYouCount == 0)
    }

    @Test func theBadgeCountsTheSessionsNeedingYouWithDockBadgeOn() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.settings(#"{"version": 1, "dockBadge": true}"#)
        try folders.record(session("a", state: .needsYou))
        try folders.record(session("b", in: two, state: .needsYou))
        let store = folders.store()

        store.refresh()

        #expect(store.badgeLabel == "2")
    }

    @Test func theBadgeIsClearWithoutSessionsNeedingYou() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.settings(#"{"version": 1, "dockBadge": true}"#)
        try folders.record(session("a", state: .done))
        let store = folders.store()

        store.refresh()

        #expect(store.badgeLabel == nil)
    }

    @Test func theBadgeIsClearWithDockBadgeOff() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("a", state: .needsYou))
        let store = folders.store()

        store.refresh()

        #expect(store.badgeLabel == nil)
    }

    @Test(arguments: [AgentSession.State.done, .needsYou, .idle])
    func aWorkingSessionLeavingTheWorkingStateEndsATurnInItsWorktree(state: AgentSession.State) throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("a", worktree: "/repos/one-feature"))
        let store = folders.store()
        let calls = Calls()
        store.onTurnEnded = { calls.turns.append($0) }
        store.refresh()

        try folders.record(session("a", worktree: "/repos/one-feature", state: state))
        store.refresh()

        #expect(calls.turns == [["/repos/one-feature"]])
    }

    @Test func aWorkingSessionsRecordRemovedEndsATurn() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("a"))
        let store = folders.store()
        let calls = Calls()
        store.onTurnEnded = { calls.turns.append($0) }
        store.refresh()

        try AgentSession.remove("a", in: folders.sessions)
        store.refresh()

        #expect(calls.turns == [["/repos/one"]])
    }

    @Test func aSessionGoingFromIdleToDoneEndsNoTurn() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("a", state: .idle))
        let store = folders.store()
        let calls = Calls()
        store.onTurnEnded = { calls.turns.append($0) }
        store.refresh()

        try folders.record(session("a", state: .done))
        store.refresh()

        #expect(calls.turns.isEmpty)
    }

    @Test func aSessionStillWorkingEndsNoTurn() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("a"))
        let store = folders.store()
        let calls = Calls()
        store.onTurnEnded = { calls.turns.append($0) }
        store.refresh()

        try folders.record(session("a", at: now + 1))
        store.refresh()

        #expect(calls.turns.isEmpty)
    }

    @Test func turningAgentStatusOffEndsNoTurn() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("a"))
        let store = folders.store()
        let calls = Calls()
        store.onTurnEnded = { calls.turns.append($0) }
        store.refresh()

        try folders.settings(#"{"version": 1, "agentStatus": false}"#)
        store.refresh()

        #expect(calls.turns.isEmpty)
        #expect(!store.isWorking(worktree: "/repos/one"))
    }

    @Test func isWorkingFollowsTheWorktreesWorkingSessions() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(session("a", worktree: "/repos/one-feature"))
        try folders.record(session("b", state: .needsYou))
        let store = folders.store()

        store.refresh()
        let before = (feature: store.isWorking(worktree: "/repos/one-feature/"), main: store.isWorking(worktree: "/repos/one"))
        try folders.record(session("a", worktree: "/repos/one-feature", state: .done))
        store.refresh()

        #expect(before.feature && !before.main)
        #expect(!store.isWorking(worktree: "/repos/one-feature"))
    }
}
