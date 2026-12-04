import Foundation

/// A Claude Code session's status as `heres hook` records it: one `<id>.json` per session in the sessions folder.
/// Times are ISO 8601 UTC with whole seconds; errors name the field and the file as `<field> in <path>`.
public struct AgentSession: Sendable, Codable, Equatable {
    public enum State: String, Sendable, Codable { case idle, working, needsYou, done }
    public static let version = 1
    /// How long a record without a process stays live after its last event: 12 hours.
    public static let expiry: TimeInterval = 12 * 60 * 60

    public let id: String
    public var cwd: String
    /// The top level of the worktree containing `cwd`.
    public var worktree: String
    public var commonDir: String
    public var state: State
    /// When `state` began.
    public var since: Date
    /// The last recorded event.
    public var at: Date
    public var process: SessionProcess?
    public var task: String?
    /// Whether `task` is the session's first prompt rather than `HERES_TASK`.
    public var taskFromPrompt: Bool

    public init(
        id: String, cwd: String, worktree: String, commonDir: String, state: State, since: Date, at: Date, process: SessionProcess? = nil,
        task: String? = nil, taskFromPrompt: Bool = false
    ) {
        self.id = id
        self.cwd = cwd
        self.worktree = worktree
        self.commonDir = commonDir
        self.state = state
        self.since = since
        self.at = at
        self.process = process
        self.task = task
        self.taskFromPrompt = taskFromPrompt
    }

    private enum CodingKeys: String, CodingKey {
        case version, id, cwd, worktree, commonDir, state, since, at, process, task, taskFromPrompt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decode(Int.self, forKey: .version)
        guard version == Self.version else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: container, debugDescription: "\(version) isn't one this version of Heres reads")
        }
        id = try container.decode(String.self, forKey: .id)
        guard Self.isValidID(id) else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: container, debugDescription: "expected 1 to 100 letters, digits, - and _, got \(id)")
        }
        cwd = try container.decode(String.self, forKey: .cwd)
        worktree = try container.decode(String.self, forKey: .worktree)
        commonDir = try container.decode(String.self, forKey: .commonDir)
        let state = try container.decode(String.self, forKey: .state)
        guard let known = State(rawValue: state) else {
            throw DecodingError.dataCorruptedError(
                forKey: .state, in: container, debugDescription: "expected idle, working, needsYou or done, got \"\(state)\"")
        }
        self.state = known
        func date(_ key: CodingKeys) throws -> Date {
            let time = try container.decode(String.self, forKey: key)
            guard let date = try? Date(time, strategy: .iso8601) else {
                throw DecodingError.dataCorruptedError(forKey: key, in: container, debugDescription: "expected an ISO 8601 UTC time, got \(time)")
            }
            return date
        }
        since = try date(.since)
        at = try date(.at)
        process = try container.decodeIfPresent(SessionProcess.self, forKey: .process)
        task = try container.decodeIfPresent(String.self, forKey: .task)
        taskFromPrompt = try container.decode(Bool.self, forKey: .taskFromPrompt)
    }

    // the times are formatted here, so the encoder's date strategy doesn't change them
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.version, forKey: .version)
        try container.encode(id, forKey: .id)
        try container.encode(cwd, forKey: .cwd)
        try container.encode(worktree, forKey: .worktree)
        try container.encode(commonDir, forKey: .commonDir)
        try container.encode(state, forKey: .state)
        try container.encode(since.formatted(.iso8601), forKey: .since)
        try container.encode(at.formatted(.iso8601), forKey: .at)
        try container.encodeIfPresent(process, forKey: .process)
        try container.encodeIfPresent(task, forKey: .task)
        try container.encode(taskFromPrompt, forKey: .taskFromPrompt)
    }
}

/// A recorded process: its PID and start time, in microseconds since 1970.
public struct SessionProcess: Sendable, Codable, Equatable, Hashable {
    public let pid: Int32
    public let started: Int64

    public init(pid: Int32, started: Int64) {
        self.pid = pid
        self.started = started
    }
}

/// The sessions folder's records, and the files that couldn't be read with the reason.
public struct SessionRecords: Sendable, Equatable {
    public let sessions: [AgentSession]
    public let unreadable: [URL: String]

    public init(sessions: [AgentSession], unreadable: [URL: String]) {
        self.sessions = sessions
        self.unreadable = unreadable
    }
}

extension AgentSession {
    private static let idCharacters = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")

    /// `sessions/` beside the state file.
    public static func folder(besides stateFile: URL) -> URL {
        stateFile.deletingLastPathComponent().appendingPathComponent("sessions", isDirectory: true)
    }

    /// Whether an id can name a record: 1 to 100 ASCII letters, digits, `-` and `_`.
    public static func isValidID(_ id: String) -> Bool {
        (1...100).contains(id.count) && id.allSatisfy(idCharacters.contains)
    }

    /// One session's record, nil when it has none; throws for an unreadable file.
    public static func read(_ id: String, in folder: URL) throws(GitError) -> AgentSession? {
        let url = try fileURL(id, in: folder)
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        } catch {
            throw .invalidRequest(field: url.path, reason: "couldn't be read: \(error.localizedDescription)")
        }
        return try decode(data, from: url, id: id)
    }

    /// Every record in the folder; a missing folder has none.
    public static func readAll(in folder: URL) -> SessionRecords {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        var sessions: [AgentSession] = [], unreadable: [URL: String] = [:]
        for name in names where name.hasSuffix(".json") && !name.hasPrefix(".") {
            let url = folder.appendingPathComponent(name, isDirectory: false)
            do throws(GitError) {
                let data: Data
                do {
                    data = try Data(contentsOf: url)
                } catch {
                    throw .invalidRequest(field: url.path, reason: "couldn't be read: \(error.localizedDescription)")
                }
                sessions.append(try decode(data, from: url, id: String(name.dropLast(".json".count))))
            } catch {
                guard case .failure(_, let message) = BridgeReply(error) else { preconditionFailure("BridgeReply(GitError) is always a failure") }
                unreadable[url] = message
            }
        }
        return SessionRecords(sessions: sessions, unreadable: unreadable)
    }

    /// Writes the record atomically, creating the folder.
    public func write(in folder: URL) throws(GitError) {
        let url = try Self.fileURL(id, in: folder)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        do {
            let data = try encoder.encode(self)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            throw .invalidRequest(field: url.path, reason: "couldn't be written: \(error.localizedDescription)")
        }
    }

    /// Removes a session's record; a missing one is no error.
    public static func remove(_ id: String, in folder: URL) throws(GitError) {
        let url = try fileURL(id, in: folder)
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        } catch {
            throw .invalidRequest(field: url.path, reason: "couldn't be deleted: \(error.localizedDescription)")
        }
    }

    /// Live while its process runs, or, without a process, until `expiry` after `at`.
    public func isLive(now: Date, isRunning: (SessionProcess) -> Bool) -> Bool {
        guard let process else { return now.timeIntervalSince(at) < Self.expiry }
        return isRunning(process)
    }

    private static func fileURL(_ id: String, in folder: URL) throws(GitError) -> URL {
        guard isValidID(id) else { throw .invalidRequest(field: "session id", reason: "expected 1 to 100 letters, digits, - and _, got \"\(id)\"") }
        return folder.appendingPathComponent("\(id).json", isDirectory: false)
    }

    private static func decode(_ data: Data, from url: URL, id: String) throws(GitError) -> AgentSession {
        func invalid(_ path: [any CodingKey], _ reason: String) -> GitError {
            let field = path.map(\.stringValue).joined(separator: ".")
            return .invalidRequest(field: field.isEmpty ? url.path : "\(field) in \(url.path)", reason: reason)
        }
        let session: AgentSession
        do {
            session = try JSONDecoder().decode(AgentSession.self, from: data)
        } catch DecodingError.keyNotFound(let key, let context) {
            throw invalid(context.codingPath + [key], "is missing")
        } catch DecodingError.typeMismatch(let type, let context), DecodingError.valueNotFound(let type, let context) {
            throw invalid(context.codingPath, context.codingPath.isEmpty ? "expected a JSON object" : "expected \(expected(type))")
        } catch DecodingError.dataCorrupted(let context) {
            throw invalid(context.codingPath, context.codingPath.isEmpty ? "expected a JSON object" : context.debugDescription)
        } catch {
            throw invalid([], error.localizedDescription)
        }
        guard session.id == id else { throw invalid([CodingKeys.id], "expected \(id), the file's name, got \(session.id)") }
        return session
    }

    private static func expected(_ type: Any.Type) -> String {
        switch type {
        case is String.Type: "a string"
        case is Bool.Type: "true or false"
        case is Int.Type, is Int32.Type, is Int64.Type: "a whole number"
        default: "a JSON object"
        }
    }
}
