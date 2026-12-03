import Foundation

/// The selection in every open window, most recently focused first, as the app writes it for the CLI.
public struct SelectionSnapshot: Sendable, Codable, Equatable {
    public static let version = 1

    public let version: Int
    public let windows: [WindowSelection]

    /// The state file, `selection.json` in a folder named by the bundle ID in the user's Application Support folder.
    public static var fileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(AppIdentity.bundleID, isDirectory: true)
            .appendingPathComponent("selection.json", isDirectory: false)
    }

    public init(windows: [WindowSelection]) {
        version = Self.version
        self.windows = windows
    }

    private enum CodingKeys: String, CodingKey {
        case version, windows
    }

    /// Reads a snapshot; throws `DecodingError` for a version other than 1 or a window that fails validation.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        guard version == Self.version else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: container, debugDescription: "expected version \(Self.version), got \(version)")
        }
        windows = try container.decode([WindowSelection].self, forKey: .windows)
    }

    /// The folder of delivered-Send markers beside a state file.
    public static func deliveredFolder(besides fileURL: URL) -> URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("delivered", isDirectory: true)
    }

    /// The snapshot as the CLI prints it: each window's repo and report, without `commonDir`, `sent` and `review`.
    public var printed: SelectionSnapshot {
        SelectionSnapshot(windows: windows.map { WindowSelection(repo: $0.repo, report: $0.report) })
    }
}

/// One window's selection: its repo's top level, the page's report, the repo's common dir, and the window's latest Send and review.
/// It is coded as one object, the report's fields beside `repo`.
public struct WindowSelection: Sendable, Codable, Equatable {
    public let repo: String
    /// The repo's git common dir, shared by its worktrees; nil in older files and in printed output.
    public let commonDir: String?
    public let report: SelectionReport
    /// The window's latest Send; nil without one and in printed output.
    public let sent: SentSelection?
    /// The window's review, once it has sent comments; nil otherwise, in older files and in printed output.
    public let review: Review?

    public init(repo: String, commonDir: String? = nil, report: SelectionReport, sent: SentSelection? = nil, review: Review? = nil) {
        self.repo = repo
        self.commonDir = commonDir
        self.report = report
        self.sent = sent
        self.review = review
    }

    private enum CodingKeys: String, CodingKey {
        case repo, commonDir, sent, review
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        repo = try container.decode(String.self, forKey: .repo)
        commonDir = try container.decodeIfPresent(String.self, forKey: .commonDir)
        report = try SelectionReport(from: decoder)
        sent = try container.decodeIfPresent(SentSelection.self, forKey: .sent)
        review = try container.decodeIfPresent(Review.self, forKey: .review)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(repo, forKey: .repo)
        try container.encodeIfPresent(commonDir, forKey: .commonDir)
        try report.encode(to: encoder)
        try container.encodeIfPresent(sent, forKey: .sent)
        try container.encodeIfPresent(review, forKey: .review)
    }
}

/// A selection the user sent to agents: its id, when it was sent, and the report as sent.
/// It is coded as one object, the report's fields beside `id` and `at`, an ISO 8601 UTC time with whole seconds.
public struct SentSelection: Sendable, Codable, Equatable {
    public let id: UUID
    public let at: Date
    public let report: SelectionReport

    public init(id: UUID, at: Date, report: SelectionReport) {
        self.id = id
        self.at = at
        self.report = report
    }

    private enum CodingKeys: String, CodingKey {
        case id, at
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        let time = try container.decode(String.self, forKey: .at)
        guard let at = try? Date(time, strategy: .iso8601) else {
            throw DecodingError.dataCorruptedError(
                forKey: .at, in: container, debugDescription: "expected an ISO 8601 UTC time such as 2026-12-01T14:03:22Z, got \(time)"
            )
        }
        self.at = at
        report = try SelectionReport(from: decoder)
    }

    // `at` is formatted here, so the encoder's date strategy doesn't change it
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(at.formatted(.iso8601), forKey: .at)
        try report.encode(to: encoder)
    }
}

/// What the page reports: commit or uncommitted changes, compared parent, file, selected lines and the current note, validated.
public struct SelectionReport: Sendable, Codable, Equatable {
    /// The most lines a report carries.
    public static let maxLines = 400
    /// A report without a commit, parent, file or lines.
    public static let empty = SelectionReport(commit: nil, parent: nil, file: nil, lines: [], truncated: false, uncommitted: false, range: false, note: nil)

    public let commit: CommitHash?
    public let parent: Parent?
    public let file: File?
    public let lines: [Line]
    public let truncated: Bool
    /// Whether the report is of the uncommitted changes, compared with `parent`; false for a commit.
    public let uncommitted: Bool
    /// Whether the report is of a range's combined changes: from `parent` to `commit`, or to the working tree when `uncommitted`.
    public let range: Bool
    /// The current note, while the window shows what it is on; nil otherwise and in older files.
    public let note: CurrentNote?

    /// The shown file's path, and its path before a rename or copy.
    public struct File: Sendable, Encodable, Equatable {
        public let path: RepoPath
        public let oldPath: RepoPath?

        private enum CodingKeys: String, CodingKey {
            case path, oldPath
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(path.value, forKey: .path)
            try container.encode(oldPath?.value, forKey: .oldPath)
        }
    }

    /// A selected diff line with its old and new line numbers, null on the side that lacks it.
    public struct Line: Sendable, Encodable, Equatable {
        public let kind: Kind
        public let old: Int?
        public let new: Int?
        public let text: String

        private enum CodingKeys: String, CodingKey {
            case kind, old, new, text
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(kind.rawValue, forKey: .kind)
            try container.encode(old, forKey: .old)
            try container.encode(new, forKey: .new)
            try container.encode(text, forKey: .text)
        }
    }

    /// The note the user is on: its number from 1, the set's note count, and its text.
    public struct CurrentNote: Sendable, Encodable, Equatable {
        public let number: Int
        public let count: Int
        public let text: String
    }

    /// A diff line's kind, as its prefix in a patch.
    public enum Kind: String, Sendable {
        case context = " ", removed = "-", added = "+"
    }

    /// Validates the page's `setSelection` or `sendSelection` params; throws `invalidRequest` naming the field at fault.
    public init(params values: [String: JSONValue]) throws(GitError) {
        let params = Params(values: values)
        commit = params.isPresent("commit") ? try params.hash("commit") : nil
        parent = params.isPresent("parent") ? try params.parent("parent") : nil
        if let object = try params.optionalObject("file") {
            let file = Params(values: object, prefix: "file.")
            self.file = File(path: try file.path("path"), oldPath: file.isPresent("oldPath") ? try file.path("oldPath") : nil)
        } else {
            file = nil
        }
        lines = try params.lines("lines")
        truncated = try params.bool("truncated")
        // files an older app wrote lack them
        uncommitted = params.isPresent("uncommitted") ? try params.bool("uncommitted") : false
        range = params.isPresent("range") ? try params.bool("range") : false
        note = try params.optionalObject("note").map { (object) throws(GitError) in try Params(values: object, prefix: "note.").currentNote() }
        if uncommitted, commit != nil { throw .invalidRequest(field: "uncommitted", reason: "can't be true with a commit") }
        if range {
            guard case .commit = parent else { throw .invalidRequest(field: "range", reason: "needs a commit as parent") }
            guard commit != nil || uncommitted else { throw .invalidRequest(field: "range", reason: "needs a commit, or uncommitted true") }
        }
        if note != nil, commit == nil, !uncommitted { throw .invalidRequest(field: "note", reason: "needs a commit, or uncommitted true") }
    }

    private init(
        commit: CommitHash?, parent: Parent?, file: File?, lines: [Line], truncated: Bool, uncommitted: Bool, range: Bool, note: CurrentNote?
    ) {
        self.commit = commit
        self.parent = parent
        self.file = file
        self.lines = lines
        self.truncated = truncated
        self.uncommitted = uncommitted
        self.range = range
        self.note = note
    }

    private enum CodingKeys: String, CodingKey {
        case commit, parent, file, lines, truncated, uncommitted, range, note
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.singleValueContainer().decode([String: JSONValue].self)
        do throws(GitError) {
            try self.init(params: values)
        } catch {
            guard case .failure(_, let message) = BridgeReply(error) else { throw error }
            throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: decoder.codingPath, debugDescription: message))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(commit?.value, forKey: .commit)
        let parentValue: String? = switch parent {
        case .commit(let hash): hash.value
        case .emptyTree: "empty"
        case nil: nil
        }
        try container.encode(parentValue, forKey: .parent)
        try container.encode(file, forKey: .file)
        try container.encode(lines, forKey: .lines)
        try container.encode(truncated, forKey: .truncated)
        try container.encode(uncommitted, forKey: .uncommitted)
        try container.encode(range, forKey: .range)
        try container.encode(note, forKey: .note)
    }
}

extension SelectionReport {
    /// The report with only its first `count` lines, marked truncated when any were dropped.
    public func prefix(lines count: Int) -> SelectionReport {
        guard count < lines.count else { return self }
        return SelectionReport(
            commit: commit, parent: parent, file: file, lines: Array(lines.prefix(max(count, 0))), truncated: true, uncommitted: uncommitted,
            range: range, note: note
        )
    }
}

extension SelectionSnapshot {
    /// Compact JSON with sorted keys and plain slashes, within `limit` UTF-16 code units, dropping only lines, from the end of the last window first.
    public func json(within limit: Int) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let whole = String(decoding: try encoder.encode(self), as: UTF8.self)
        var length = whole.utf16.count
        guard length > limit else { return whole }

        var windows = self.windows
        for index in windows.indices.reversed() where length > limit {
            let window = windows[index], lines = window.report.lines
            var kept = lines.count, truncated = window.report.truncated
            while kept > 0, length > limit {
                kept -= 1
                let line = String(decoding: try encoder.encode(lines[kept]), as: UTF8.self)
                // the comma before the line goes with it, the first line has none, and a first drop turns `false` into the shorter `true`
                length -= line.utf16.count + (kept > 0 ? 1 : 0) + (truncated ? 0 : 1)
                truncated = true
            }
            windows[index] = WindowSelection(
                repo: window.repo, commonDir: window.commonDir, report: window.report.prefix(lines: kept), sent: window.sent, review: window.review
            )
        }
        return String(decoding: try encoder.encode(SelectionSnapshot(windows: windows)), as: UTF8.self)
    }
}

extension Params {
    fileprivate func currentNote() throws(GitError) -> SelectionReport.CurrentNote {
        let count = try integer("count")
        guard (1...NoteSet.maxNotes).contains(count) else { throw .invalidRequest(field: field("count"), reason: "expected 1 to \(NoteSet.maxNotes)") }
        let number = try integer("number")
        guard (1...count).contains(number) else { throw .invalidRequest(field: field("number"), reason: "expected 1 to \(count)") }
        let text = try string("text")
        guard (1...Note.maxText).contains(text.utf16.count) else {
            throw .invalidRequest(field: field("text"), reason: "expected 1 to \(Note.maxText) UTF-16 code units")
        }
        return SelectionReport.CurrentNote(number: number, count: count, text: text)
    }

    func lineNumber(_ name: String) throws(GitError) -> Int? {
        guard isPresent(name) else { return nil }
        guard case .number(let number) = values[name], let value = Int(exactly: number), value > 0 else {
            throw .invalidRequest(field: field(name), reason: "expected a positive integer or null")
        }
        return value
    }

    private static let diffLineKeys: Set = ["kind", "old", "new", "text"]

    /// Reads an array of at most `SelectionReport.maxLines` diff lines; `strict` also rejects keys a line doesn't have.
    func lines(_ name: String, strict: Bool = false) throws(GitError) -> [SelectionReport.Line] {
        guard isPresent(name) else { throw .invalidRequest(field: field(name), reason: "is missing") }
        guard case .array(let items) = values[name] else { throw .invalidRequest(field: field(name), reason: "expected an array of lines") }
        guard items.count <= SelectionReport.maxLines else {
            throw .invalidRequest(field: field(name), reason: "has more than \(SelectionReport.maxLines) lines")
        }
        var lines: [SelectionReport.Line] = []
        for (index, item) in items.enumerated() {
            guard case .object(let object) = item else { throw .invalidRequest(field: field("\(name)[\(index)]"), reason: "expected an object") }
            let line = Params(values: object, prefix: field("\(name)[\(index)]."))
            if strict { try line.rejectingUnknownKeys(Self.diffLineKeys) }
            guard let kind = SelectionReport.Kind(rawValue: try line.string("kind")) else {
                throw .invalidRequest(field: line.field("kind"), reason: #"expected " ", "-" or "+""#)
            }
            lines.append(SelectionReport.Line(kind: kind, old: try line.lineNumber("old"), new: try line.lineNumber("new"), text: try line.string("text")))
        }
        return lines
    }
}
