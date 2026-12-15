import Foundation
import GitCore
import ProcessLookup

/// Keeps the live Claude Code sessions from the sessions folder, deletes gone and unreadable records, and reports changes by repository.
@MainActor
final class AgentStatusStore {
    private struct Switches: Equatable {
        static let off = Switches(agentStatus: false, taskDescriptions: false, dockBadge: false)

        let agentStatus: Bool
        let taskDescriptions: Bool
        let dockBadge: Bool
    }

    private static let checkInterval = Duration.seconds(5)

    /// Called with the common dirs, as repo keys, whose sessions changed, and once with every key the settings affect.
    var onChange: (@MainActor (Set<RepoKey>) -> Void)?
    /// Called with the worktree paths whose live sessions left the working state, or whose working session ended; never while Agent status is off.
    var onTurnEnded: (@MainActor (Set<String>) -> Void)?
    /// Live sessions that need you, in every repository; 0 while Agent status is off.
    private(set) var needsYouCount = 0
    private let folder: URL
    private let settingsFile: URL
    private let isRunning: (SessionProcess) -> Bool
    private let now: () -> Date
    // nil before the first refresh, so that it reports the settings
    private var switches: Switches?
    private var replies: [RepoKey: [JSONValue]] = [:]
    // the worktree of each session working at the last refresh, by id
    private var working: [String: String] = [:]
    private var logged: Set<String> = []
    private var isStarted = false
    private var watcher: (any DispatchSourceFileSystemObject)?
    private var checks: Task<Void, Never>?

    init(
        folder: URL, settingsFile: URL, isRunning: @escaping (SessionProcess) -> Bool = ProcessLookup.isRunning,
        now: @escaping () -> Date = Date.init
    ) {
        self.folder = folder
        self.settingsFile = settingsFile
        self.isRunning = isRunning
        self.now = now
    }

    /// The Dock badge: the needs-you count while Dock badge is on and the count is above 0, else nil.
    var badgeLabel: String? {
        switches?.dockBadge == true && needsYouCount > 0 ? String(needsYouCount) : nil
    }

    /// Watches the folder and checks the processes every 5 seconds.
    func start() {
        guard !isStarted else { return }
        isStarted = true
        refresh()
        checks = Task { [weak self] in
            while true {
                do {
                    try await Task.sleep(for: Self.checkInterval)
                } catch {
                    return
                }
                guard let self else { return }
                self.refresh()
            }
        }
    }

    /// Reads the settings and the folder again now.
    func refresh() {
        let switches = readSwitches()
        var live: [AgentSession] = []
        if switches.agentStatus {
            watch()
            let records = AgentSession.readAll(in: folder)
            for (url, reason) in records.unreadable.sorted(by: { $0.key.path < $1.key.path }) {
                logOnce("Heres deletes an unreadable agent session record: \(reason)")
                delete(url)
            }
            let date = now()
            for session in records.sessions {
                if session.isLive(now: date, isRunning: isRunning) {
                    live.append(session)
                } else {
                    delete(folder.appendingPathComponent("\(session.id).json", isDirectory: false))
                }
            }
        } else {
            stopWatching()
        }

        let replies = Self.replies(live, promptTasks: switches.taskDescriptions)
        let changed = Set(replies.keys).union(self.replies.keys).filter { replies[$0] != self.replies[$0] }
        let settingsChanged = switches != self.switches
        self.replies = replies
        self.switches = switches
        needsYouCount = live.count { $0.state == .needsYou }
        let working = Dictionary(live.filter { $0.state == .working }.map { ($0.id, $0.worktree) }) { $1 }
        let ended = switches.agentStatus ? Set(self.working.filter { working[$0.key] == nil }.values) : []
        self.working = working
        if !changed.isEmpty || settingsChanged { onChange?(changed) }
        if !ended.isEmpty { onTurnEnded?(ended) }
    }

    /// Whether a live session works in the worktree, as of the last refresh.
    func isWorking(worktree: String) -> Bool {
        let key = RepoKey(root: worktree)
        return working.values.contains { RepoKey(root: $0) == key }
    }

    /// Stops watching and removes the sessions folder with every record in it.
    func removeRecords() {
        stopWatching()
        delete(folder)
    }

    /// The `agentStatus` reply for the repository with `commonDir`.
    func replyData(commonDir: String) -> [String: JSONValue] {
        ["sessions": .array(replies[RepoKey(root: commonDir)] ?? [])]
    }

    // each repository's sessions as the page reads them, in a stable order so that replies compare
    private static func replies(_ sessions: [AgentSession], promptTasks: Bool) -> [RepoKey: [JSONValue]] {
        Dictionary(grouping: sessions.sorted { $0.id < $1.id }) { RepoKey(root: $0.commonDir) }.mapValues { sessions in
            sessions.map { session in
                let task = session.taskFromPrompt && !promptTasks ? nil : session.task
                return .object([
                    "worktree": .string(session.worktree), "state": .string(session.state.rawValue), "since": .string(session.since.formatted(.iso8601)),
                    "at": .string(session.at.formatted(.iso8601)), "task": task.map(JSONValue.string) ?? .null,
                ])
            }
        }
    }

    private func readSwitches() -> Switches {
        do throws(GitError) {
            let settings = try AgentSettings.read(from: settingsFile) ?? .defaults
            return Switches(agentStatus: settings.agentStatus, taskDescriptions: settings.taskDescriptions, dockBadge: settings.dockBadge)
        } catch {
            if case .failure(_, let message) = BridgeReply(error) { logOnce("Heres couldn't read its settings and shows no agent statuses: \(message)") }
            return .off
        }
    }

    // a folder removed while watched stops the watcher, and the next refresh creates it again
    private func watch() {
        guard isStarted, watcher == nil else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            logOnce("Heres couldn't create \(folder.path): \(error.localizedDescription)")
            return
        }
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else {
            logOnce("Heres couldn't watch \(folder.path): \(String(cString: strerror(errno)))")
            return
        }
        let watcher = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .delete, .rename], queue: .main)
        watcher.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let watcher = self.watcher else { return }
                if !watcher.data.isDisjoint(with: [.delete, .rename]) { self.stopWatching() }
                self.refresh()
            }
        }
        watcher.setCancelHandler { close(descriptor) }
        watcher.resume()
        self.watcher = watcher
    }

    private func stopWatching() {
        watcher?.cancel()
        watcher = nil
    }

    private func delete(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        } catch {
            logOnce("Heres couldn't delete \(url.path): \(error.localizedDescription)")
        }
    }

    private func logOnce(_ message: String) {
        guard logged.insert(message).inserted else { return }
        NSLog("%@", message)
    }
}
