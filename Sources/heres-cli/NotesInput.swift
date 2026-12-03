import Foundation
import GitCore

/// A note set as `heres notes` reads it: revisions as typed, every other field checked.
struct NotesInput: Equatable {
    let title: String?
    let notes: [NoteInput]
}

/// One note as typed: what it is on, its file and lines, and its text.
struct NoteInput: Equatable {
    let place: NotePlace
    let file: RepoPath?
    let lines: LineRange?
    let text: String
}

/// What a note is on, as typed: a commit, the uncommitted changes, or a range in `heres diff`'s terms.
enum NotePlace: Equatable {
    case commit(String)
    case uncommitted
    /// `.commits` or `.workingTree`.
    case range(DiffRevisions)
}

/// A mistake in `heres notes`' input, reported on stderr with exit code 2 and without the usage.
struct NotesInputError: Error, Equatable {
    let message: String
}

extension CLI {
    /// The most bytes `heres notes` reads.
    static let notesInputLimit = 1 << 20

    /// Decodes `heres notes`' input; throws naming the place of the first mistake, such as `notes[2].lines`.
    static func decodeNotes(_ data: Data) throws(NotesInputError) -> NotesInput {
        let object = try inputObject(data)
        let set = InputFields(values: object, prefix: "")
        try set.rejectUnknownKeys(["title", "notes"], of: "a note set")
        let title = try set.string("title")
        if let title { try set.checking("title") { () throws(GitError) in try NoteSet.checkTitle(title) } }
        guard set.isPresent("notes") else { throw set.mistake("notes", "is missing") }
        guard case .array(let items) = object["notes"] else { throw set.mistake("notes", "expected an array of notes") }
        guard (1...NoteSet.maxNotes).contains(items.count) else {
            throw set.mistake("notes", "expected 1 to \(NoteSet.maxNotes) notes, not \(items.count)")
        }
        var notes: [NoteInput] = []
        for (index, item) in items.enumerated() {
            guard case .object(let note) = item else { throw NotesInputError(message: "notes[\(index)]: expected an object") }
            notes.append(try decodeNote(InputFields(values: note, prefix: "notes[\(index)].")))
        }
        return NotesInput(title: title, notes: notes)
    }

    /// Resolves the input's revisions, each distinct revision and range once, and builds the set to hand over.
    static func resolveNotes(
        _ input: NotesInput, repoName: String,
        resolve: (String) async throws(CLIError) -> CommitHash?,
        mergeBases: (CommitHash, CommitHash) async throws(CLIError) -> [CommitHash],
        warn: (String) -> Void
    ) async throws(CLIError) -> NoteSet {
        var commits: [String: CommitHash] = [:], ranges: [DiffRevisions: DiffEnds] = [:], warnings: Set<String> = []
        func commit(_ revision: String) async throws(CLIError) -> CommitHash? {
            if let known = commits[revision] { return known }
            let hash = try await resolve(revision)
            commits[revision] = hash
            return hash
        }
        func ends(_ revisions: DiffRevisions) async throws(CLIError) -> DiffEnds? {
            if let known = ranges[revisions] { return known }
            let found = try await resolveEnds(revisions, repoName: repoName, resolve: commit, mergeBases: mergeBases) { warning in
                if warnings.insert(warning).inserted { warn(warning) }
            }
            ranges[revisions] = found
            return found
        }

        var notes: [Note] = []
        for note in input.notes {
            let head: CommitHash?, base: CommitHash?
            switch note.place {
            case .commit(let revision):
                guard let hash = try await commit(revision) else { throw CLIError("\(revision) doesn't name a commit in \(repoName).") }
                (head, base) = (hash, nil)
            case .uncommitted:
                (head, base) = (nil, nil)
            case .range(let revisions):
                let found = try await ends(revisions)
                (head, base) = (found?.head, found?.base)
            }
            notes.append(try reportingGitErrors { () throws(GitError) in
                try Note(anchor: NoteAnchor(commit: head, uncommitted: head == nil, base: base, file: note.file, lines: note.lines), text: note.text)
            })
        }
        return try reportingGitErrors { () throws(GitError) in try NoteSet(title: input.title, notes: notes) }
    }

    /// Reads the input as a JSON object; throws when it isn't valid JSON or isn't an object.
    static func inputObject(_ data: Data) throws(NotesInputError) -> [String: JSONValue] {
        let value: JSONValue
        do {
            value = try JSONDecoder().decode(JSONValue.self, from: data)
        } catch {
            guard case .dataCorrupted(let context) = error as? DecodingError,
                  let detail = (context.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey] as? String
            else { throw NotesInputError(message: "isn't valid JSON") }
            throw NotesInputError(message: "isn't valid JSON: \(detail)")
        }
        guard case .object(let object) = value else { throw NotesInputError(message: "expected a JSON object") }
        return object
    }

    private static func decodeNote(_ note: InputFields) throws(NotesInputError) -> NoteInput {
        try note.rejectUnknownKeys(["commit", "uncommitted", "base", "mergeBase", "file", "lines", "side", "text"], of: "a note")
        let commit = try note.revision("commit"), uncommitted = try note.isTrue("uncommitted")
        let base = try note.revision("base"), mergeBase = try note.isTrue("mergeBase")
        let file = try note.string("file").map { (raw) throws(NotesInputError) in try note.checking("file") { () throws(GitError) in try RepoPath(raw) } }
        let side = try note.side("side")
        let lines = try note.string("lines").map { (raw) throws(NotesInputError) in
            guard let lines = try? LineRange(raw, side: side ?? .new) else { throw note.mistake("lines", "expected \(linesSyntax)") }
            return lines
        }
        guard let text = try note.string("text") else { throw note.mistake("text", "is missing") }
        try note.checking("text") { () throws(GitError) in try Note.checkText(text) }

        if commit != nil, uncommitted { throw note.mistake(nil, "expected commit or uncommitted, not both") }
        if mergeBase, base == nil { throw note.mistake("mergeBase", "requires base") }
        if lines != nil, file == nil { throw note.mistake("lines", "requires file") }
        if side != nil, lines == nil { throw note.mistake("side", "requires lines") }
        let place: NotePlace
        if let commit {
            place = base.map { .range(.commits(base: $0, head: commit, mergeBase: mergeBase)) } ?? .commit(commit)
        } else if uncommitted {
            place = base.map { .range(.workingTree(base: $0, mergeBase: mergeBase)) } ?? .uncommitted
        } else {
            throw note.mistake(nil, "expected commit or uncommitted")
        }
        return NoteInput(place: place, file: file, lines: lines, text: text)
    }
}

/// A JSON object of the CLI's input, read key by key; mistakes are named by `prefix` and the key.
struct InputFields {
    let values: [String: JSONValue]
    let prefix: String

    // a null value counts as absent, as in the bridge's params
    func isPresent(_ key: String) -> Bool {
        values[key].map { $0 != .null } ?? false
    }

    func mistake(_ key: String?, _ problem: String) -> NotesInputError {
        let place = key.map { prefix + $0 } ?? String(prefix.dropLast())
        return NotesInputError(message: "\(place): \(problem)")
    }

    func rejectUnknownKeys(_ known: [String], of object: String) throws(NotesInputError) {
        guard let key = values.keys.filter({ !known.contains($0) }).min() else { return }
        let list = known.count > 1 ? known.dropLast().joined(separator: ", ") + " and " + known[known.count - 1] : known.joined()
        throw mistake(key, "isn't a key of \(object), which takes \(list)")
    }

    func string(_ key: String) throws(NotesInputError) -> String? {
        guard isPresent(key) else { return nil }
        guard case .string(let string) = values[key] else { throw mistake(key, "expected a string") }
        return string
    }

    func isTrue(_ key: String) throws(NotesInputError) -> Bool {
        guard isPresent(key) else { return false }
        guard values[key] == .bool(true) else { throw mistake(key, "expected true") }
        return true
    }

    func revision(_ key: String) throws(NotesInputError) -> String? {
        try string(key).map { (raw) throws(NotesInputError) in try checking(key) { () throws(GitError) in try Revision(raw).value } }
    }

    func side(_ key: String) throws(NotesInputError) -> LineRange.Side? {
        guard isPresent(key) else { return nil }
        guard case .string(let raw) = values[key], let side = LineRange.Side(rawValue: raw) else { throw mistake(key, "expected old or new") }
        return side
    }

    @discardableResult
    func checking<T>(_ key: String, _ check: () throws(GitError) -> T) throws(NotesInputError) -> T {
        do throws(GitError) {
            return try check()
        } catch .invalidRequest(field: _, let reason) {
            throw mistake(key, reason)
        } catch {
            throw mistake(key, CLIError(error).message)
        }
    }
}
