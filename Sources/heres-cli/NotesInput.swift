import Foundation
import GitCore

/// A note set as `heres notes` reads it: revisions as typed, every other field checked.
struct NotesInput: Equatable {
    let title: String?
    let notes: [NoteInput]
}

/// One note as typed: what it is on, its file and lines, its text, and a kept note's image path.
struct NoteInput: Equatable {
    let place: NotePlace
    let file: RepoPath?
    let lines: LineRange?
    let text: String
    let image: String?

    init(place: NotePlace, file: RepoPath?, lines: LineRange?, text: String, image: String? = nil) {
        self.place = place
        self.file = file
        self.lines = lines
        self.text = text
        self.image = image
    }
}

/// What a note, `open` or a `link` target is on, as typed; a nil place is the repository itself.
struct PlaceInput: Equatable {
    let place: NotePlace?
    let file: RepoPath?
    let lines: LineRange?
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

    /// Decodes `heres notes`' input, a kept set's with `keep`; throws naming the place of the first mistake, such as `notes[2].lines`.
    static func decodeNotes(_ data: Data, keep: Bool = false) throws(NotesInputError) -> NotesInput {
        try decodeNotes(try inputObject(data), keep: keep)
    }

    /// Decodes `heres notes`' input object, as `decodeNotes(_:keep:)` does after reading it.
    static func decodeNotes(_ object: [String: JSONValue], keep: Bool = false) throws(NotesInputError) -> NotesInput {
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
            notes.append(try decodeNote(InputFields(values: note, prefix: "notes[\(index)]."), keep: keep))
        }
        let images = notes.count { $0.image != nil }
        if images > VersionNoteSet.maxImages {
            throw set.mistake("notes", "expected at most \(VersionNoteSet.maxImages) images, not \(images)")
        }
        return NotesInput(title: title, notes: notes)
    }

    /// Decodes a place's keys (commit, uncommitted, base, mergeBase, file, lines, side); mistakes are named by the fields' prefix.
    static func decodePlace(_ fields: InputFields) throws(NotesInputError) -> PlaceInput {
        let input = try placeFields(fields)
        if input.place == nil, fields.isPresent("base") { throw fields.mistake("base", "requires commit or uncommitted") }
        if input.place == nil, input.file != nil { throw fields.mistake("file", "requires commit or uncommitted") }
        return input
    }

    /// Resolves the input's revisions, each distinct revision and range once, and builds the set to hand over.
    static func resolveNotes(
        _ input: NotesInput, repoName: String,
        resolve: @escaping (String) async throws(CLIError) -> CommitHash?,
        mergeBases: @escaping (CommitHash, CommitHash) async throws(CLIError) -> [CommitHash],
        warn: @escaping (String) -> Void
    ) async throws(CLIError) -> NoteSet {
        var resolver = PlaceResolver(repoName: repoName, resolve: resolve, mergeBases: mergeBases, warn: warn)
        var notes: [Note] = []
        for note in input.notes {
            let (commit, uncommitted, base) = try await resolver.resolve(note.place)
            notes.append(try reportingGitErrors { () throws(GitError) in
                try Note(anchor: NoteAnchor(commit: commit, uncommitted: uncommitted, base: base, file: note.file, lines: note.lines), text: note.text)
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

    private static func decodeNote(_ fields: InputFields, keep: Bool) throws(NotesInputError) -> NoteInput {
        var note = fields
        if keep {
            let refused = ["uncommitted", "base", "mergeBase"]
            if let field = refused.first(where: note.isPresent) { throw note.mistake(field, "kept notes are on a commit") }
            // what is left of them is null, which reads as absent
            note = InputFields(values: note.values.filter { !refused.contains($0.key) }, prefix: note.prefix)
            try note.rejectUnknownKeys(["commit", "file", "lines", "side", "text", "image"], of: "a kept note")
        } else {
            if note.isPresent("image") { throw note.mistake("image", "only kept notes take an image (--keep)") }
            try note.rejectUnknownKeys(["commit", "uncommitted", "base", "mergeBase", "file", "lines", "side", "text"], of: "a note")
        }
        let input = try placeFields(note)
        guard let text = try note.string("text") else { throw note.mistake("text", "is missing") }
        try note.checking("text") { () throws(GitError) in try Note.checkText(text) }
        guard let place = input.place else {
            throw note.mistake(nil, keep ? "expected commit; kept notes are on a commit" : "expected commit or uncommitted")
        }
        let image = try note.string("image")
        if image?.isEmpty == true { throw note.mistake("image", "is empty") }
        return NoteInput(place: place, file: input.file, lines: input.lines, text: text, image: image)
    }

    // the rules every place follows; a nil place drops base, which callers check
    private static func placeFields(_ fields: InputFields) throws(NotesInputError) -> PlaceInput {
        let commit = try fields.revision("commit"), uncommitted = try fields.isTrue("uncommitted")
        let base = try fields.revision("base"), mergeBase = try fields.isTrue("mergeBase")
        let file = try fields.string("file").map { (raw) throws(NotesInputError) in
            try fields.checking("file") { () throws(GitError) in try RepoPath(raw) }
        }
        let side = try fields.side("side")
        let lines = try fields.string("lines").map { (raw) throws(NotesInputError) in
            guard let lines = try? LineRange(raw, side: side ?? .new) else { throw fields.mistake("lines", "expected \(linesSyntax)") }
            return lines
        }

        if commit != nil, uncommitted { throw fields.mistake(nil, "expected commit or uncommitted, not both") }
        if mergeBase, base == nil { throw fields.mistake("mergeBase", "requires base") }
        if lines != nil, file == nil { throw fields.mistake("lines", "requires file") }
        if side != nil, lines == nil { throw fields.mistake("side", "requires lines") }
        let place: NotePlace?
        if let commit {
            place = base.map { .range(.commits(base: $0, head: commit, mergeBase: mergeBase)) } ?? .commit(commit)
        } else if uncommitted {
            place = base.map { .range(.workingTree(base: $0, mergeBase: mergeBase)) } ?? .uncommitted
        } else {
            place = nil
        }
        return PlaceInput(place: place, file: file, lines: lines)
    }
}

/// Resolves places' revisions in a repo, each distinct revision and range once, reporting merge-base choices through `warn`.
struct PlaceResolver {
    private let repoName: String
    private let resolveRevision: (String) async throws(CLIError) -> CommitHash?
    private let mergeBases: (CommitHash, CommitHash) async throws(CLIError) -> [CommitHash]
    private let warn: (String) -> Void
    private var commits: [String: CommitHash] = [:], ranges: [DiffRevisions: DiffEnds] = [:], warnings: Set<String> = []

    init(
        repoName: String, resolve: @escaping (String) async throws(CLIError) -> CommitHash?,
        mergeBases: @escaping (CommitHash, CommitHash) async throws(CLIError) -> [CommitHash], warn: @escaping (String) -> Void
    ) {
        self.repoName = repoName
        resolveRevision = resolve
        self.mergeBases = mergeBases
        self.warn = warn
    }

    /// The commit, uncommitted flag and base an `OpenTarget` or `NoteAnchor` takes for a place; nil place gives none of them.
    mutating func resolve(_ place: NotePlace?) async throws(CLIError) -> (commit: CommitHash?, uncommitted: Bool, base: CommitHash?) {
        switch place {
        case nil:
            return (nil, false, nil)
        case .commit(let revision):
            guard let hash = try await commit(revision) else { throw CLIError("\(revision) doesn't name a commit in \(repoName).") }
            return (hash, false, nil)
        case .uncommitted:
            return (nil, true, nil)
        case .range(let revisions):
            let found = try await ends(revisions)
            return (found?.head, found?.head == nil, found?.base)
        }
    }

    private mutating func commit(_ revision: String) async throws(CLIError) -> CommitHash? {
        if let known = commits[revision] { return known }
        let hash = try await resolveRevision(revision)
        commits[revision] = hash
        return hash
    }

    private mutating func ends(_ revisions: DiffRevisions) async throws(CLIError) -> DiffEnds? {
        if let known = ranges[revisions] { return known }
        var found: [String] = []
        let ends = try await CLI.resolveEnds(
            revisions, repoName: repoName, resolve: { (revision) async throws(CLIError) in try await commit(revision) }, mergeBases: mergeBases
        ) { found.append($0) }
        for warning in found where warnings.insert(warning).inserted { warn(warning) }
        ranges[revisions] = ends
        return ends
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
        return NotesInputError(message: place.isEmpty ? problem : "\(place): \(problem)")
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
