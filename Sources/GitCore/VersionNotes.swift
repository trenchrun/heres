import Foundation

/// An image a kept note carries, known by its first bytes.
public enum NoteImage {
    /// PNG or JPEG, with the extension the store names its file with and the MIME type it is served as.
    public enum Kind: String, Sendable {
        case png, jpeg

        public var fileExtension: String { self == .png ? "png" : "jpg" }
        public var mimeType: String { "image/\(rawValue)" }
    }

    /// The most bytes of an image.
    public static let maxBytes = 10 << 20

    private static let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    private static let jpegSignature: [UInt8] = [0xFF, 0xD8, 0xFF]

    /// The kind of `data`: PNG's 8-byte signature, or JPEG's FF D8 FF; nil for anything else.
    public static func kind(of data: Data) -> Kind? {
        if data.starts(with: pngSignature) { return .png }
        if data.starts(with: jpegSignature) { return .jpeg }
        return nil
    }
}

/// A note kept with a commit: its file and lines in the commit's diff, its text, and its image's kind.
public struct VersionNote: Sendable, Equatable {
    public let file: RepoPath?, lines: LineRange?, text: String, image: NoteImage.Kind?

    /// Checks the text as `Note.checkText` does, and that lines come with a file.
    public init(file: RepoPath?, lines: LineRange?, text: String, image: NoteImage.Kind?) throws(GitError) {
        try Note.checkText(text)
        if lines != nil, file == nil { throw .invalidRequest(field: "lines", reason: "requires a file") }
        self.file = file
        self.lines = lines
        self.text = text
        self.image = image
    }
}

/// The notes an agent keeps with one commit of a repository, written once and never changed.
public struct VersionNoteSet: Sendable, Codable, Equatable {
    public static let version = 1, maxImages = 20
    /// The decoder's `userInfo` key for the set's id, which the set file's name carries rather than its content.
    public static let idKey = CodingUserInfoKey(rawValue: "heres.versionNoteSet.id")!

    /// `repository` is the common dir; `time` is in whole seconds.
    public let id: UUID, repository: String, commit: CommitHash, time: Date, title: String?, notes: [VersionNote]

    /// Checks 1 to `NoteSet.maxNotes` notes, at most `maxImages` images, and the title as `NoteSet.checkTitle` does.
    public init(id: UUID, repository: String, commit: CommitHash, time: Date, title: String?, notes: [VersionNote]) throws(GitError) {
        if !repository.hasPrefix("/") || repository.contains("\u{0}") {
            throw .invalidRequest(field: "repository", reason: "expected an absolute folder path")
        }
        if ![40, 64].contains(commit.value.utf8.count) { throw OpenTarget.fullHash("commit") }
        if let title { try NoteSet.checkTitle(title) }
        if notes.isEmpty { throw .invalidRequest(field: "notes", reason: "expected at least one note") }
        if notes.count > NoteSet.maxNotes { throw .invalidRequest(field: "notes", reason: "has more than \(NoteSet.maxNotes) notes") }
        if notes.count(where: { $0.image != nil }) > Self.maxImages {
            throw .invalidRequest(field: "notes", reason: "has more than \(Self.maxImages) images")
        }
        self.id = id
        self.repository = repository
        self.commit = commit
        self.time = Date(timeIntervalSince1970: time.timeIntervalSince1970.rounded(.down))
        self.title = title
        self.notes = notes
    }

    /// `<id>-<index + 1>.<png|jpg>`, or nil when the note at `index` has no image.
    public func imageName(at index: Int) -> String? {
        guard notes.indices.contains(index), let kind = notes[index].image else { return nil }
        return Self.imageName(id: id, index: index, kind: kind)
    }

    fileprivate static func imageName(id: UUID, index: Int, kind: NoteImage.Kind) -> String {
        "\(id.uuidString)-\(index + 1).\(kind.fileExtension)"
    }
}

extension VersionNoteSet {
    private static let keys: Set = ["version", "repository", "commit", "time", "title", "notes"]
    private static let noteKeys: Set = ["file", "lines", "text", "image"]

    /// Reads the coded form strictly, with the id from `userInfo[idKey]`; throws `DecodingError` with the message of the rule the input breaks.
    public init(from decoder: any Decoder) throws {
        guard let id = decoder.userInfo[Self.idKey] as? UUID else {
            throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "expected the set's id in userInfo"))
        }
        let values = try decoder.singleValueContainer().decode([String: JSONValue].self)
        do throws(GitError) {
            try self.init(coded: values, id: id)
        } catch {
            guard case .failure(_, let message) = BridgeReply(error) else { throw error }
            throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: decoder.codingPath, debugDescription: message))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        try coded.encode(to: encoder)
    }

    /// The set file's content: everything but the id, `time` in seconds, and each note's image as its file name.
    var coded: JSONValue {
        var object: [String: JSONValue] = [
            "version": .number(Double(Self.version)), "repository": .string(repository), "commit": .string(commit.value),
            "time": .number(time.timeIntervalSince1970),
            "notes": .array(notes.indices.map { index in
                let note = notes[index]
                var coded = BridgeReply.place(commit: nil, uncommitted: false, base: nil, file: note.file, lines: note.lines)
                coded["text"] = .string(note.text)
                if let name = imageName(at: index) { coded["image"] = .string(name) }
                return .object(coded)
            }),
        ]
        if let title { object["title"] = .string(title) }
        return .object(object)
    }

    /// Reads the coded form, rejecting unknown keys, another version and broken rules, naming fields as `notes[<index>].<field>`.
    init(coded values: [String: JSONValue], id: UUID) throws(GitError) {
        let params = Params(values: values)
        let version = try params.integer("version")
        guard version == Self.version else { throw .invalidRequest(field: "version", reason: "\(version) isn't one this version of Heres reads") }
        try params.rejectingUnknownKeys(Self.keys)
        let repository = try params.string("repository"), commit = try params.hash("commit"), time = try params.integer("time")
        let title = params.isPresent("title") ? try params.string("title") : nil
        guard params.isPresent("notes") else { throw .invalidRequest(field: "notes", reason: "is missing") }
        guard case .array(let items) = values["notes"] else { throw .invalidRequest(field: "notes", reason: "expected an array of notes") }
        var notes: [VersionNote] = []
        for (index, item) in items.enumerated() {
            guard case .object(let object) = item else { throw .invalidRequest(field: "notes[\(index)]", reason: "expected an object") }
            notes.append(try Self.note(Params(values: object, prefix: "notes[\(index)]."), id: id, index: index))
        }
        try self.init(
            id: id, repository: repository, commit: commit, time: Date(timeIntervalSince1970: TimeInterval(time)), title: title, notes: notes)
    }

    private static func note(_ params: Params, id: UUID, index: Int) throws(GitError) -> VersionNote {
        try params.rejectingUnknownKeys(noteKeys)
        let file = params.isPresent("file") ? try params.path("file") : nil
        let lines = try params.optionalObject("lines").map { (object) throws(GitError) in
            try params.lineRange(Params(values: object, prefix: params.field("lines.")))
        }
        let text = try params.string("text")
        var image: NoteImage.Kind?
        if params.isPresent("image") {
            let name = try params.string("image")
            let names = [NoteImage.Kind.png, .jpeg].map { (kind: $0, name: imageName(id: id, index: index, kind: $0)) }
            guard let found = names.first(where: { $0.name == name }) else {
                throw .invalidRequest(field: params.field("image"), reason: "expected \(names[0].name) or \(names[1].name)")
            }
            image = found.kind
        }
        return try params.prefixingFields { () throws(GitError) in try VersionNote(file: file, lines: lines, text: text, image: image) }
    }
}

/// Notes agents keep with commits, in one folder per repository and per commit.
public enum VersionNotes {
    /// The most bytes a repository's folder holds once pruned.
    public static let repositoryLimit = 500 << 20

    /// `version-notes/` beside the state file.
    public static func folder(besides stateFile: URL) -> URL {
        stateFile.deletingLastPathComponent().appendingPathComponent("version-notes", isDirectory: true)
    }

    /// The folder of a repository's sets, named by `KeptVersions.folderID` of its common dir.
    public static func repositoryFolder(commonDir: String, in folder: URL) -> URL {
        folder.appendingPathComponent(KeptVersions.folderID(RepoKey(root: commonDir)), isDirectory: true)
    }

    /// Writes each image, keyed by note index, then the set file; throws when an image is missing, extra or of another kind.
    public static func keep(_ set: VersionNoteSet, images: [Int: Data], in folder: URL) throws(GitError) {
        if let extra = images.keys.sorted().first(where: { set.imageName(at: $0) == nil }) {
            throw .invalidRequest(field: "notes[\(extra)].image", reason: "is given, but the note has no image")
        }
        var files: [(name: String, data: Data)] = []
        for (index, note) in set.notes.enumerated() {
            guard let kind = note.image, let name = set.imageName(at: index) else { continue }
            let field = "notes[\(index)].image"
            guard let data = images[index] else { throw .invalidRequest(field: field, reason: "is missing") }
            guard NoteImage.kind(of: data) == kind else { throw .invalidRequest(field: field, reason: "isn't a \(kind == .png ? "PNG" : "JPEG") image") }
            guard data.count <= NoteImage.maxBytes else { throw .invalidRequest(field: field, reason: "is over 10 MiB") }
            files.append((name, data))
        }

        let commitFolder = commitFolder(set.commit, in: repositoryFolder(commonDir: set.repository, in: folder))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var written: [URL] = []
        do {
            let data = try encoder.encode(set)
            try FileManager.default.createDirectory(at: commitFolder, withIntermediateDirectories: true)
            for file in files {
                let url = commitFolder.appendingPathComponent(file.name, isDirectory: false)
                try file.data.write(to: url, options: .atomic)
                written.append(url)
            }
            try data.write(to: setFile(set.id, in: commitFolder), options: .atomic)
        } catch {
            // the write's error is the one reported; images left behind would only count against the cap
            for url in written { try? FileManager.default.removeItem(at: url) }
            throw .invalidRequest(field: "notes", reason: "the note set couldn't be written to \(commitFolder.path): \(error.localizedDescription)")
        }
    }

    /// Deletes the repository's oldest sets with their images until it's within `limit`, never `keeping`; returns how many.
    public static func prune(commonDir: String, in folder: URL, keeping: UUID, limit: Int = repositoryLimit) throws(GitError) -> Int {
        let repository = repositoryFolder(commonDir: commonDir, in: folder)
        var total = size(of: repository)
        guard total > limit else { return 0 }
        let candidates = commitFolders(in: repository).flatMap { commit, commitFolder in
            setFiles(in: commitFolder).filter { $0.id != keeping }.map { file in
                let modified = (try? file.url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                return (commit: commit, folder: commitFolder, id: file.id, url: file.url, modified: modified ?? .distantPast)
            }
        }.sorted { ($0.modified, $0.id.uuidString) < ($1.modified, $1.id.uuidString) }

        var deleted = 0
        for candidate in candidates {
            guard total > limit else { break }
            var urls = [candidate.url]
            if case .set(let set) = read(candidate.url, id: candidate.id, commit: candidate.commit) {
                urls += set.notes.indices.compactMap(set.imageName(at:)).map { candidate.folder.appendingPathComponent($0, isDirectory: false) }
            }
            for url in urls { total -= try remove(url) }
            deleted += 1
            if (try? FileManager.default.contentsOfDirectory(atPath: candidate.folder.path))?.isEmpty == true {
                _ = try remove(candidate.folder)
            }
        }
        return deleted
    }

    private static func commitFolder(_ commit: CommitHash, in repository: URL) -> URL {
        repository.appendingPathComponent(commit.value, isDirectory: true)
    }

    private static func setFile(_ id: UUID, in commitFolder: URL) -> URL {
        commitFolder.appendingPathComponent("\(id.uuidString).json", isDirectory: false)
    }

    // folders named by a full hash; anything else in the repository's folder is ignored
    private static func commitFolders(in repository: URL) -> [(commit: CommitHash, url: URL)] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: repository.path)) ?? []
        return names.sorted().compactMap { name in
            guard [40, 64].contains(name.utf8.count), let commit = try? CommitHash(name) else { return nil }
            return (commit, commitFolder(commit, in: repository))
        }
    }

    // files named `<UUID>.json` with the UUID in its canonical form, so the images a set names match its file's name
    private static func setFiles(in commitFolder: URL) -> [(id: UUID, url: URL)] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: commitFolder.path)) ?? []
        return names.sorted().compactMap { name in
            guard name.hasSuffix(".json"), let id = UUID(uuidString: String(name.dropLast(5))), id.uuidString == name.dropLast(5) else { return nil }
            return (id, setFile(id, in: commitFolder))
        }
    }

    private static func read(_ url: URL, id: UUID, commit: CommitHash) -> VersionNoteRead {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            return .unreadable(id: id.uuidString, message: "\(url.path) couldn't be read: \(error.localizedDescription)")
        }
        guard let values = try? JSONDecoder().decode([String: JSONValue].self, from: data) else {
            return .unreadable(id: id.uuidString, message: "\(url.path) isn't a JSON object")
        }
        do throws(GitError) {
            let set = try VersionNoteSet(coded: values, id: id)
            guard set.commit == commit else {
                return .unreadable(id: id.uuidString, message: "\(url.path) holds notes on \(set.commit.value), not on \(commit.value) as its folder says")
            }
            return .set(set)
        } catch {
            guard case .failure(_, let message) = BridgeReply(error) else { preconditionFailure("BridgeReply(GitError) is always a failure") }
            return .unreadable(id: id.uuidString, message: "\(url.path): \(message)")
        }
    }

    private static func size(of folder: URL) -> Int {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { return 0 }
        var total = 0
        for case let url as URL in files {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            total += values.fileSize ?? 0
        }
        return total
    }

    // returns the bytes of the file it deleted, 0 for a missing file or a folder
    private static func remove(_ url: URL) throws(GitError) -> Int {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return 0
        } catch {
            throw .invalidRequest(field: "notes", reason: "\(url.path) couldn't be deleted: \(error.localizedDescription)")
        }
        return size
    }
}

extension VersionNotes {
    /// The repository's commits with set files, by hash.
    public static func marks(commonDir: String, in folder: URL) -> [VersionNoteMark] {
        commitFolders(in: repositoryFolder(commonDir: commonDir, in: folder)).compactMap { commit, url in
            let reads = setFiles(in: url).map { read($0.url, id: $0.id, commit: commit) }
            guard !reads.isEmpty else { return nil }
            var notes = 0, images = 0, unreadable = 0
            for read in reads {
                switch read {
                case .set(let set):
                    notes += set.notes.count
                    images += set.notes.count { $0.image != nil }
                case .unreadable:
                    unreadable += 1
                }
            }
            return VersionNoteMark(commit: commit, notes: notes, images: images, unreadable: unreadable)
        }
    }

    /// The commit's set files: readable sets by time, then by id, and unreadable ones after them, by id.
    public static func sets(commit: CommitHash, commonDir: String, in folder: URL) -> [VersionNoteRead] {
        let reads = setFiles(in: commitFolder(commit, in: repositoryFolder(commonDir: commonDir, in: folder))).map { read($0.url, id: $0.id, commit: commit) }
        var sets: [VersionNoteSet] = [], unreadable: [VersionNoteRead] = []
        for read in reads {
            if case .set(let set) = read { sets.append(set) } else { unreadable.append(read) }
        }
        // set files are listed by name, so unreadable ones are already by id
        return sets.sorted { ($0.time, $0.id.uuidString) < ($1.time, $1.id.uuidString) }.map(VersionNoteRead.set) + unreadable
    }

    /// Throws `imageGone` when the file is missing, `invalidRequest` when it can't be read or no set of the commit names it.
    public static func image(
        commit: CommitHash, set id: UUID, name: String, commonDir: String, in folder: URL
    ) throws(GitError) -> (kind: NoteImage.Kind, data: Data) {
        // the name is checked before it reaches a path: one a set of `id` could give
        let names = (0..<NoteSet.maxNotes).flatMap { index in [NoteImage.Kind.png, .jpeg].map { VersionNoteSet.imageName(id: id, index: index, kind: $0) } }
        guard names.contains(name) else { throw .invalidRequest(field: "name", reason: "expected <set>-<n>.png or <set>-<n>.jpg of set \(id.uuidString)") }
        let commitFolder = commitFolder(commit, in: repositoryFolder(commonDir: commonDir, in: folder))
        let setURL = setFile(id, in: commitFolder), imageURL = commitFolder.appendingPathComponent(name, isDirectory: false)
        guard FileManager.default.fileExists(atPath: setURL.path) else { throw .imageGone(path: imageURL.path) }
        let set: VersionNoteSet
        switch read(setURL, id: id, commit: commit) {
        case .set(let found): set = found
        case .unreadable(_, let message): throw .invalidRequest(field: "set", reason: message)
        }
        guard let index = set.notes.indices.first(where: { set.imageName(at: $0) == name }), let kind = set.notes[index].image else {
            throw .invalidRequest(field: "name", reason: "isn't an image of note set \(id.uuidString)")
        }
        do {
            return (kind, try Data(contentsOf: imageURL))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            throw .imageGone(path: imageURL.path)
        } catch {
            throw .invalidRequest(field: "name", reason: "\(imageURL.path) couldn't be read: \(error.localizedDescription)")
        }
    }
}

/// A commit with set files: its readable notes and images, and its unreadable sets.
public struct VersionNoteMark: Sendable, Equatable {
    public let commit: CommitHash
    public let notes, images, unreadable: Int

    public init(commit: CommitHash, notes: Int, images: Int, unreadable: Int) {
        self.commit = commit
        self.notes = notes
        self.images = images
        self.unreadable = unreadable
    }
}

/// A set file as read: the set, or its id (the file name without `.json`) and why it couldn't be read.
public enum VersionNoteRead: Sendable, Equatable {
    case set(VersionNoteSet)
    case unreadable(id: String, message: String)
}
