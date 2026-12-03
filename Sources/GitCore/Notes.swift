import Foundation

/// What a note is on: a commit or the uncommitted changes, compared with its first parent, HEAD or `base`, and a file and lines in it.
public struct NoteAnchor: Sendable, Equatable {
    public let commit: CommitHash?
    public let uncommitted: Bool
    public let base: CommitHash?
    public let file: RepoPath?
    public let lines: LineRange?

    /// Validates as `OpenTarget` validates the same fields, and requires a commit or uncommitted.
    public init(commit: CommitHash?, uncommitted: Bool, base: CommitHash?, file: RepoPath?, lines: LineRange?) throws(GitError) {
        try OpenTarget.validatePlace(commit: commit, uncommitted: uncommitted, base: base, file: file, lines: lines)
        if commit == nil, !uncommitted { throw .invalidRequest(field: "commit", reason: "or uncommitted is required") }
        self.commit = commit
        self.uncommitted = uncommitted
        self.base = base
        self.file = file
        self.lines = lines
    }
}

/// A note an agent posts: what it is on, and its text in a Markdown subset.
public struct Note: Sendable, Equatable {
    /// The most UTF-16 code units a note's text has.
    public static let maxText = 2_000

    public let anchor: NoteAnchor
    public let text: String

    /// Validates the text with `checkText`.
    public init(anchor: NoteAnchor, text: String) throws(GitError) {
        try Self.checkText(text)
        self.anchor = anchor
        self.text = text
    }

    /// Rejects text that is blank or longer than `maxText` UTF-16 code units, naming the field `text`.
    public static func checkText(_ text: String) throws(GitError) {
        if text.allSatisfy(\.isWhitespace) { throw .invalidRequest(field: "text", reason: "is blank") }
        if text.utf16.count > maxText { throw .invalidRequest(field: "text", reason: "is longer than \(maxText) UTF-16 code units") }
    }
}

/// An agent's notes for a window, in the order the user steps through them, with an optional title.
public struct NoteSet: Sendable, Codable, Equatable {
    public static let version = 1
    public static let maxNotes = 100
    /// The most UTF-16 code units a title has.
    public static let maxTitle = 200

    public let title: String?
    public let notes: [Note]

    /// Validates 1 to `maxNotes` notes, and the title with `checkTitle`.
    public init(title: String?, notes: [Note]) throws(GitError) {
        if let title { try Self.checkTitle(title) }
        if notes.isEmpty { throw .invalidRequest(field: "notes", reason: "expected at least one note") }
        if notes.count > Self.maxNotes { throw .invalidRequest(field: "notes", reason: "has more than \(Self.maxNotes) notes") }
        self.title = title
        self.notes = notes
    }

    /// Rejects a title that is blank, holds a line break or another control character, or is longer than `maxTitle` UTF-16 code units.
    public static func checkTitle(_ title: String) throws(GitError) {
        func reject(_ reason: String) -> GitError { .invalidRequest(field: "title", reason: reason) }
        if title.allSatisfy(\.isWhitespace) { throw reject("is blank") }
        if title.contains(where: \.isNewline) { throw reject("contains a line break") }
        if title.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) { throw reject("contains a control character") }
        if title.utf16.count > maxTitle { throw reject("is longer than \(maxTitle) UTF-16 code units") }
    }

    /// The folder of note sets handed to the app, beside a state file.
    public static func folder(besides fileURL: URL) -> URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("notes", isDirectory: true)
    }

    /// Writes the set to `<UUID>.json` under a new UUID in `folder`, creating the folder, and returns the UUID.
    public func write(to folder: URL) throws(GitError) -> UUID {
        let id = UUID()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        do {
            let data = try encoder.encode(self)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: Self.fileURL(id, in: folder), options: .atomic)
        } catch {
            throw .invalidRequest(field: "notes", reason: "the note set couldn't be written to \(folder.path): \(error.localizedDescription)")
        }
        return id
    }

    /// Reads the set written under `id` and deletes its file, valid or not; throws when it is missing, unreadable, of another version or invalid.
    public static func take(_ id: UUID, from folder: URL) throws(GitError) -> NoteSet {
        let url = fileURL(id, in: folder)
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            throw .invalidRequest(field: "notes", reason: "no note set was handed over as \(id.uuidString); it may have been shown already")
        } catch {
            throw .invalidRequest(field: "notes", reason: "the note set \(url.path) couldn't be read: \(error.localizedDescription)")
        }
        try discard(id, from: folder)
        guard let values = try? JSONDecoder().decode([String: JSONValue].self, from: data) else {
            throw .invalidRequest(field: "notes", reason: "the note set isn't a JSON object")
        }
        return try NoteSet(coded: values)
    }

    /// Deletes the file written under `id`, when there is one.
    public static func discard(_ id: UUID, from folder: URL) throws(GitError) {
        try remove(fileURL(id, in: folder))
    }

    /// Removes `folder` and the sets in it; a missing folder is fine.
    public static func removeFolder(_ folder: URL) throws(GitError) {
        try remove(folder)
    }

    private static func fileURL(_ id: UUID, in folder: URL) -> URL {
        folder.appendingPathComponent("\(id.uuidString).json", isDirectory: false)
    }

    private static func remove(_ url: URL) throws(GitError) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        } catch {
            throw .invalidRequest(field: "notes", reason: "\(url.path) couldn't be deleted: \(error.localizedDescription)")
        }
    }
}

extension NoteSet {
    private static let keys: Set = ["version", "title", "notes"]

    /// Reads the coded form strictly; throws `DecodingError` with the message of the rule the input breaks.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.singleValueContainer().decode([String: JSONValue].self)
        do throws(GitError) {
            try self.init(coded: values)
        } catch {
            guard case .failure(_, let message) = BridgeReply(error) else { throw error }
            throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: decoder.codingPath, debugDescription: message))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        try coded.encode(to: encoder)
    }

    /// The coded form: the version, the title when there is one, and each note's place, as a navigation gives it, with its text.
    var coded: JSONValue {
        var object: [String: JSONValue] = ["version": .number(Double(Self.version)), "notes": .array(notes.map(\.coded))]
        if let title { object["title"] = .string(title) }
        return .object(object)
    }

    /// Reads the coded form, rejecting unknown keys, another version and broken rules, naming fields as `notes[<index>].<field>`.
    init(coded values: [String: JSONValue]) throws(GitError) {
        let params = Params(values: values)
        let version = try params.integer("version")
        guard version == Self.version else { throw .invalidRequest(field: "version", reason: "\(version) isn't one this version of Heres reads") }
        try params.rejectingUnknownKeys(Self.keys)
        let title = params.isPresent("title") ? try params.string("title") : nil
        guard params.isPresent("notes") else { throw .invalidRequest(field: "notes", reason: "is missing") }
        guard case .array(let items) = values["notes"] else { throw .invalidRequest(field: "notes", reason: "expected an array of notes") }
        var notes: [Note] = []
        for (index, item) in items.enumerated() {
            guard case .object(let object) = item else { throw .invalidRequest(field: "notes[\(index)]", reason: "expected an object") }
            notes.append(try Note(coded: Params(values: object, prefix: "notes[\(index)].")))
        }
        try self.init(title: title, notes: notes)
    }
}

private extension Note {
    static let keys: Set = ["commit", "uncommitted", "base", "file", "lines", "text"]

    var coded: JSONValue {
        var object = BridgeReply.place(commit: anchor.commit, uncommitted: anchor.uncommitted, base: anchor.base, file: anchor.file, lines: anchor.lines)
        object["text"] = .string(text)
        return .object(object)
    }

    init(coded params: Params) throws(GitError) {
        try params.rejectingUnknownKeys(Self.keys)
        let commit = try params.fullHash("commit"), base = try params.fullHash("base")
        let uncommitted = params.isPresent("uncommitted") ? try params.bool("uncommitted") : false
        let file = params.isPresent("file") ? try params.path("file") : nil
        let lines = try params.optionalObject("lines").map { (object) throws(GitError) in
            try params.lineRange(Params(values: object, prefix: params.field("lines.")))
        }
        let text = try params.string("text")
        self = try params.prefixingFields { () throws(GitError) in
            try Note(anchor: NoteAnchor(commit: commit, uncommitted: uncommitted, base: base, file: file, lines: lines), text: text)
        }
    }
}

private extension Params {
    static let lineKeys: Set = ["side", "start", "end"]

    func fullHash(_ name: String) throws(GitError) -> CommitHash? {
        guard isPresent(name) else { return nil }
        guard let hash = try? CommitHash(string(name)) else { throw OpenTarget.fullHash(field(name)) }
        return hash
    }

    // the range's own errors name `lines` after this note's prefix
    func lineRange(_ lines: Params) throws(GitError) -> LineRange {
        try lines.rejectingUnknownKeys(Self.lineKeys)
        guard let side = LineRange.Side(rawValue: try lines.string("side")) else {
            throw .invalidRequest(field: lines.field("side"), reason: "expected old or new")
        }
        let start = try lines.integer("start"), end = try lines.integer("end")
        return try prefixingFields { () throws(GitError) in try LineRange(side: side, start: start, end: end) }
    }
}
