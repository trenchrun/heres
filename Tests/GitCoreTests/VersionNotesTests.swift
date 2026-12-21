import Foundation
import Testing
import GitCore

private let hashA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
private let hashB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
private let setID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
private let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + Data(repeating: 1, count: 24)
private let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0]) + Data(repeating: 2, count: 24)

private func caught(_ body: () throws(GitError) -> Void) -> GitError? {
    do {
        try body()
        return nil
    } catch {
        return error
    }
}

private func note(_ text: String = "x", file: String? = nil, lines: LineRange? = nil, image: NoteImage.Kind? = nil) throws(GitError) -> VersionNote {
    try VersionNote(file: file.map { (raw) throws(GitError) in try RepoPath(raw) }, lines: lines, text: text, image: image)
}

private func noteSet(
    id: UUID = setID, repository: String = "/Users/sam/PetCover/.git", commit: String = hashA, time: TimeInterval = 1_766_160_000,
    title: String? = nil, notes: [VersionNote]
) throws(GitError) -> VersionNoteSet {
    try VersionNoteSet(id: id, repository: repository, commit: CommitHash(commit), time: Date(timeIntervalSince1970: time), title: title, notes: notes)
}

@Suite struct NoteImageTests {
    @Test func aPNGSignatureIsAPNG() {
        #expect(NoteImage.kind(of: png) == .png)
    }

    @Test func jpegsFirstThreeBytesAreAJPEG() {
        #expect(NoteImage.kind(of: Data([0xFF, 0xD8, 0xFF])) == .jpeg)
    }

    @Test(arguments: [
        Data("GIF89a......".utf8), Data("Hello, world".utf8), Data(), Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A]), Data([0xFF, 0xD8]),
    ])
    func otherBytesAreNoImage(data: Data) {
        #expect(NoteImage.kind(of: data) == nil)
    }

    @Test func eachKindHasItsExtensionAndMIMEType() {
        #expect([NoteImage.Kind.png, .jpeg].map(\.fileExtension) == ["png", "jpg"])
        #expect([NoteImage.Kind.png, .jpeg].map(\.mimeType) == ["image/png", "image/jpeg"])
    }
}

@Suite struct VersionNoteSetTests {
    @Test func blankTextIsRejected() {
        #expect(throws: GitError.invalidRequest(field: "text", reason: "is blank")) { try VersionNote(file: nil, lines: nil, text: " \n", image: nil) }
    }

    @Test func linesWithoutAFileAreRejected() throws {
        let lines = try LineRange(side: .new, start: 1, end: 2)

        #expect(throws: GitError.invalidRequest(field: "lines", reason: "requires a file")) { try VersionNote(file: nil, lines: lines, text: "x", image: nil) }
    }

    @Test func aSetWithoutNotesIsRejected() {
        #expect(throws: GitError.invalidRequest(field: "notes", reason: "expected at least one note")) { try noteSet(notes: []) }
    }

    @Test func aSetOf100NotesIsKeptAnd101Rejected() throws {
        let hundred = try Array(repeating: note(), count: 100)

        #expect(try noteSet(notes: hundred).notes.count == 100)
        #expect(throws: GitError.invalidRequest(field: "notes", reason: "has more than 100 notes")) { try noteSet(notes: hundred + [note()]) }
    }

    @Test func aSetOf20ImagesIsKeptAnd21Rejected() throws {
        let twenty = try Array(repeating: note(image: .png), count: 20)

        #expect(try noteSet(notes: twenty + [note()]).notes.count == 21)
        #expect(throws: GitError.invalidRequest(field: "notes", reason: "has more than 20 images")) { try noteSet(notes: twenty + [note(image: .jpeg)]) }
    }

    @Test func aTitleIsCheckedAsANoteSetsIs() throws {
        let notes = [try note()]

        #expect(throws: GitError.invalidRequest(field: "title", reason: "contains a line break")) { try noteSet(title: "Two\nlines", notes: notes) }
    }

    @Test func aShortCommitIsRejected() throws {
        let notes = [try note()]

        #expect(caught { () throws(GitError) in _ = try noteSet(commit: "abcdef1", notes: notes) } == .invalidRequest(
            field: "commit", reason: "expected a full hash of 40 or 64 lowercase hexadecimal characters"))
    }

    @Test func aRelativeRepositoryIsRejected() throws {
        let notes = [try note()]

        #expect(caught { () throws(GitError) in _ = try noteSet(repository: "PetCover/.git", notes: notes) } == .invalidRequest(
            field: "repository", reason: "expected an absolute folder path"))
    }

    @Test func theTimeIsKeptInWholeSeconds() throws {
        #expect(try noteSet(time: 1_766_160_000.75, notes: [note()]).time == Date(timeIntervalSince1970: 1_766_160_000))
    }

    @Test func anImageIsNamedByTheSetAndTheNotesPlaceWithItsKindsExtension() throws {
        let set = try noteSet(notes: [note(image: .png), note(), note(image: .jpeg)])

        #expect((0..<4).map(set.imageName(at:)) == [
            "11111111-2222-3333-4444-555555555555-1.png", nil, "11111111-2222-3333-4444-555555555555-3.jpg", nil,
        ])
    }
}

private func encoded(_ set: VersionNoteSet) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(set))
}

private func decoded(_ text: String, id: UUID = setID) throws -> VersionNoteSet {
    let decoder = JSONDecoder()
    decoder.userInfo[VersionNoteSet.idKey] = id
    return try decoder.decode(VersionNoteSet.self, from: Data(text.utf8))
}

private func decodingMessage(_ text: String) -> String? {
    do {
        _ = try decoded(text)
        return nil
    } catch DecodingError.dataCorrupted(let context) {
        return context.debugDescription
    } catch {
        return "\(error)"
    }
}

private let setHead = #""version":1,"repository":"/r/.git","commit":"\#(hashA)","time":5"#

@Suite struct VersionNoteSetCodingTests {
    @Test func aSetWithATitleFilesLinesAndImagesRoundTrips() throws {
        let set = try noteSet(title: "Renewal reminder", notes: [
            note("The reminder now asks before renewing.", image: .png),
            note("**Checks**: `pytest` passed", file: "server/reminders.py", lines: LineRange(side: .old, start: 40, end: 52), image: .jpeg),
            note("On a file.", file: "README.md"),
        ])

        #expect(try decoded(String(decoding: JSONEncoder().encode(set), as: UTF8.self)) == set)
    }

    @Test func theCodedFormIsTheSetFileWithTimeInSecondsAndEachImagesName() throws {
        let set = try noteSet(notes: [
            note("Shot.", image: .png), note("Lines.", file: "server/reminders.py", lines: LineRange(side: .new, start: 40, end: 52)),
        ])

        #expect(try encoded(set) == .object([
            "version": .number(1), "repository": .string("/Users/sam/PetCover/.git"), "commit": .string(hashA), "time": .number(1_766_160_000),
            "notes": .array([
                .object(["text": .string("Shot."), "image": .string("11111111-2222-3333-4444-555555555555-1.png")]),
                .object([
                    "file": .string("server/reminders.py"), "lines": .object(["side": .string("new"), "start": .number(40), "end": .number(52)]),
                    "text": .string("Lines."),
                ]),
            ]),
        ]))
    }

    @Test func decodingWithoutTheSetsIDFails() {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(VersionNoteSet.self, from: Data(#"{\#(setHead),"notes":[{"text":"x"}]}"#.utf8))
        }
    }

    @Test(arguments: [
        (#"{\#(setHead),"notes":[{"text":"x"}],"author":"me"}"#, "Invalid author: isn't a field Heres knows."),
        (#"{\#(setHead),"notes":[{"text":"x","colour":"red"}]}"#, "Invalid notes[0].colour: isn't a field Heres knows."),
        (
            #"{"version":2,"repository":"/r/.git","commit":"\#(hashA)","time":5,"notes":[{"text":"x"}],"tags":[]}"#,
            "Invalid version: 2 isn't one this version of Heres reads."
        ),
        (
            #"{"version":1,"repository":"/r/.git","commit":"abcdef1","time":5,"notes":[{"text":"x"}]}"#,
            "Invalid commit: expected a full hash of 40 or 64 lowercase hexadecimal characters."
        ),
        (#"{"version":1,"repository":"/r/.git","commit":"\#(hashA)","time":5.5,"notes":[{"text":"x"}]}"#, "Invalid time: expected a whole number."),
        (#"{"version":1,"repository":"r/.git","commit":"\#(hashA)","time":5,"notes":[{"text":"x"}]}"#, "Invalid repository: expected an absolute folder path."),
        (
            #"{\#(setHead),"notes":[{"text":"x","image":"11111111-2222-3333-4444-555555555555-2.png"}]}"#,
            "Invalid notes[0].image: expected 11111111-2222-3333-4444-555555555555-1.png or 11111111-2222-3333-4444-555555555555-1.jpg."
        ),
        (
            #"{\#(setHead),"notes":[{"text":"x","image":"../../secret.png"}]}"#,
            "Invalid notes[0].image: expected 11111111-2222-3333-4444-555555555555-1.png or 11111111-2222-3333-4444-555555555555-1.jpg."
        ),
        (#"{\#(setHead),"notes":[{"text":"x","lines":{"side":"new","start":1,"end":2}}]}"#, "Invalid notes[0].lines: requires a file."),
        (#"{\#(setHead),"notes":[{"text":" "}]}"#, "Invalid notes[0].text: is blank."),
        (#"{\#(setHead),"notes":[]}"#, "Invalid notes: expected at least one note."),
        (#"{\#(setHead),"title":"a\nb","notes":[{"text":"x"}]}"#, "Invalid title: contains a line break."),
    ])
    func decodingRejectsABrokenRuleNamingTheField(text: String, message: String) {
        #expect(decodingMessage(text) == message)
    }
}

private struct Store {
    static let commonDir = "/tmp/heres-version-notes-tests/PetCover/.git"

    let directory: URL, folder: URL

    init() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-version-notes-\(UUID().uuidString)", isDirectory: true)
        folder = VersionNotes.folder(besides: directory.appendingPathComponent("selection.json"))
    }

    func remove() {
        try? FileManager.default.removeItem(at: directory)
    }

    var repositoryFolder: URL { VersionNotes.repositoryFolder(commonDir: Self.commonDir, in: folder) }

    func commitFolder(_ commit: String, commonDir: String = commonDir) -> URL {
        VersionNotes.repositoryFolder(commonDir: commonDir, in: folder).appendingPathComponent(commit, isDirectory: true)
    }

    func write(_ text: String, as name: String, in commit: String) throws {
        let folder = commitFolder(commit)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: folder.appendingPathComponent(name))
    }

    @discardableResult
    func keep(
        _ notes: [VersionNote], images: [Int: Data] = [:], id: UUID = UUID(), commit: String = hashA, commonDir: String = commonDir, time: TimeInterval = 100,
        modified: TimeInterval? = nil
    ) throws -> VersionNoteSet {
        let set = try noteSet(id: id, repository: commonDir, commit: commit, time: time, notes: notes)
        try VersionNotes.keep(set, images: images, in: folder)
        if let modified {
            let file = commitFolder(commit, commonDir: commonDir).appendingPathComponent("\(id.uuidString).json")
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: modified)], ofItemAtPath: file.path)
        }
        return set
    }

    func files(in commit: String, commonDir: String = commonDir) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: commitFolder(commit, commonDir: commonDir).path)) ?? []).sorted()
    }

    func exists(_ commit: String) -> Bool {
        FileManager.default.fileExists(atPath: commitFolder(commit).path)
    }
}

@Suite struct VersionNotesStoreTests {
    @Test func theStoreIsBesideTheStateFileWithAFolderPerRepositoryNamedByItsCommonDir() {
        let folder = VersionNotes.folder(besides: URL(fileURLWithPath: "/tmp/heres/selection.json"))

        #expect(folder == URL(fileURLWithPath: "/tmp/heres/version-notes", isDirectory: true))
        #expect(VersionNotes.repositoryFolder(commonDir: "/tmp/r/.git", in: folder) == folder.appendingPathComponent(
            KeptVersions.folderID(RepoKey(root: "/tmp/r/.git")), isDirectory: true))
    }

    @Test func keepWritesEachImageAndTheSetInTheCommitsFolder() throws {
        let store = Store()
        defer { store.remove() }

        let set = try store.keep([note(image: .png), note(), note(image: .jpeg)], images: [0: png, 2: jpeg], id: setID)

        #expect(store.files(in: hashA) == [
            "11111111-2222-3333-4444-555555555555-1.png", "11111111-2222-3333-4444-555555555555-3.jpg", "11111111-2222-3333-4444-555555555555.json",
        ])
        #expect(VersionNotes.sets(commit: try CommitHash(hashA), commonDir: Store.commonDir, in: store.folder) == [.set(set)])
        #expect(try Data(contentsOf: store.commitFolder(hashA).appendingPathComponent("11111111-2222-3333-4444-555555555555-3.jpg")) == jpeg)
    }

    @Test(arguments: [
        ([0: png, 1: png], GitError.invalidRequest(field: "notes[1].image", reason: "is given, but the note has no image")),
        ([:], .invalidRequest(field: "notes[0].image", reason: "is missing")),
        ([0: jpeg], .invalidRequest(field: "notes[0].image", reason: "isn't a PNG image")),
    ])
    func keepRefusesAMissingExtraOrMismatchedImageWritingNothing(images: [Int: Data], error: GitError) throws {
        let store = Store()
        defer { store.remove() }
        let set = try noteSet(repository: Store.commonDir, notes: [note(image: .png), note()])

        #expect(caught { () throws(GitError) in try VersionNotes.keep(set, images: images, in: store.folder) } == error)
        #expect(!store.exists(hashA))
    }

    @Test func marksCountEachCommitsNotesImagesAndUnreadableSets() throws {
        let store = Store()
        defer { store.remove() }
        try store.keep([note(image: .png), note()], images: [0: png])
        try store.keep([note(image: .jpeg)], images: [0: jpeg])
        try store.keep([note()], commit: hashB)
        try store.write("{", as: "\(UUID().uuidString).json", in: hashB)
        try store.write("{}", as: ".DS_Store", in: hashB)
        try store.write("{}", as: "notes.json", in: hashB)
        try store.write("{}", as: "\(UUID().uuidString).json", in: "not-a-commit")

        let marks = VersionNotes.marks(commonDir: Store.commonDir, in: store.folder)

        #expect(marks == [
            VersionNoteMark(commit: try CommitHash(hashA), notes: 3, images: 2, unreadable: 0),
            VersionNoteMark(commit: try CommitHash(hashB), notes: 1, images: 0, unreadable: 1),
        ])
    }

    @Test func aRepositoryWithoutAStoreHasNoMarksOrSets() throws {
        let store = Store()
        defer { store.remove() }

        #expect(VersionNotes.marks(commonDir: Store.commonDir, in: store.folder).isEmpty)
        #expect(VersionNotes.sets(commit: try CommitHash(hashA), commonDir: Store.commonDir, in: store.folder).isEmpty)
    }

    @Test func setsAreOldestFirstThenByIDWithUnreadableOnesAfterByID() throws {
        let store = Store()
        defer { store.remove() }
        let ids = (1...5).map { UUID(uuidString: "00000000-0000-0000-0000-00000000000\($0)")! }
        let late = try store.keep([note("late")], id: ids[0], time: 300)
        let tiedSecond = try store.keep([note("tied")], id: ids[2], time: 200)
        let tiedFirst = try store.keep([note("tied")], id: ids[1], time: 200)
        try store.write("{", as: "\(ids[4].uuidString).json", in: hashA)
        try store.write("{}", as: "\(ids[3].uuidString).json", in: hashA)

        let reads = VersionNotes.sets(commit: try CommitHash(hashA), commonDir: Store.commonDir, in: store.folder)

        #expect(reads.map(readID) == [ids[1], ids[2], ids[0], ids[3], ids[4]].map(\.uuidString))
        #expect(Array(reads.prefix(3)) == [.set(tiedFirst), .set(tiedSecond), .set(late)])
    }

    @Test func anInvalidSetIsUnreadableNamingItsFileAndIsntDeleted() throws {
        let store = Store()
        defer { store.remove() }
        let id = UUID()
        try store.write("{", as: "\(id.uuidString).json", in: hashA)
        let file = store.commitFolder(hashA).appendingPathComponent("\(id.uuidString).json").path

        let reads = VersionNotes.sets(commit: try CommitHash(hashA), commonDir: Store.commonDir, in: store.folder)

        #expect(reads == [.unreadable(id: id.uuidString, message: "\(file) isn't a JSON object")])
        #expect(FileManager.default.fileExists(atPath: file))
    }

    @Test func aSetOfAnotherVersionIsUnreadableNamingTheVersion() throws {
        let store = Store()
        defer { store.remove() }
        let id = UUID()
        try store.write(#"{"version":2,"notes":[]}"#, as: "\(id.uuidString).json", in: hashA)
        let file = store.commitFolder(hashA).appendingPathComponent("\(id.uuidString).json").path

        #expect(VersionNotes.sets(commit: try CommitHash(hashA), commonDir: Store.commonDir, in: store.folder) == [
            .unreadable(id: id.uuidString, message: "\(file): Invalid version: 2 isn't one this version of Heres reads."),
        ])
    }

    @Test func aSetInAnotherCommitsFolderIsUnreadableNamingBoth() throws {
        let store = Store()
        defer { store.remove() }
        let id = UUID()
        try store.write(
            #"{"version":1,"repository":"\#(Store.commonDir)","commit":"\#(hashB)","time":5,"notes":[{"text":"x"}]}"#, as: "\(id.uuidString).json",
            in: hashA)
        let file = store.commitFolder(hashA).appendingPathComponent("\(id.uuidString).json").path

        #expect(VersionNotes.sets(commit: try CommitHash(hashA), commonDir: Store.commonDir, in: store.folder) == [
            .unreadable(id: id.uuidString, message: "\(file) holds notes on \(hashB), not on \(hashA) as its folder says"),
        ])
    }

    @Test func anImageIsReadWithItsKind() throws {
        let store = Store()
        defer { store.remove() }
        try store.keep([note(), note(image: .jpeg)], images: [1: jpeg], id: setID)

        let image = try VersionNotes.image(
            commit: CommitHash(hashA), set: setID, name: "11111111-2222-3333-4444-555555555555-2.jpg", commonDir: Store.commonDir, in: store.folder)

        #expect(image.kind == .jpeg)
        #expect(image.data == jpeg)
    }

    @Test func aDeletedImageIsGone() throws {
        let store = Store()
        defer { store.remove() }
        try store.keep([note(image: .png)], images: [0: png], id: setID)
        let file = store.commitFolder(hashA).appendingPathComponent("11111111-2222-3333-4444-555555555555-1.png")
        try FileManager.default.removeItem(at: file)

        #expect(caught { () throws(GitError) in
            _ = try VersionNotes.image(
                commit: CommitHash(hashA), set: setID, name: "11111111-2222-3333-4444-555555555555-1.png", commonDir: Store.commonDir, in: store.folder)
        } == .imageGone(path: file.path))
    }

    @Test func anImageOfADeletedSetIsGone() throws {
        let store = Store()
        defer { store.remove() }
        let file = store.commitFolder(hashA).appendingPathComponent("11111111-2222-3333-4444-555555555555-1.png")

        #expect(caught { () throws(GitError) in
            _ = try VersionNotes.image(
                commit: CommitHash(hashA), set: setID, name: "11111111-2222-3333-4444-555555555555-1.png", commonDir: Store.commonDir, in: store.folder)
        } == .imageGone(path: file.path))
    }

    @Test(arguments: [
        "11111111-2222-3333-4444-555555555555-2.png", "11111111-2222-3333-4444-555555555555-1.jpg", "../11111111-2222-3333-4444-555555555555.json",
        "00000000-0000-0000-0000-000000000000-1.png",
    ])
    func aNameNoSetGivesIsRefused(name: String) throws {
        let store = Store()
        defer { store.remove() }
        try store.keep([note(image: .png), note()], images: [0: png], id: setID)

        let error = caught { () throws(GitError) in
            _ = try VersionNotes.image(commit: CommitHash(hashA), set: setID, name: name, commonDir: Store.commonDir, in: store.folder)
        }

        guard case .invalidRequest = error else { Issue.record("expected invalidRequest, not \(String(describing: error))"); return }
    }

    @Test func pruneDeletesTheOldestModifiedSetsWithTheirImagesUntilWithinTheLimit() throws {
        let store = Store()
        defer { store.remove() }
        let big = png + Data(repeating: 0, count: 4_000)
        // the oldest file holds the latest time, so only the modification time can order them
        try store.keep([note(image: .png)], images: [0: big], commit: hashB, time: 900, modified: 1_000)
        let middle = try store.keep([note(image: .png)], images: [0: big], time: 100, modified: 2_000)
        let newest = try store.keep([note(image: .png)], images: [0: big], time: 100, modified: 3_000)

        let deleted = try VersionNotes.prune(commonDir: Store.commonDir, in: store.folder, keeping: newest.id, limit: 10_000)

        #expect(deleted == 1)
        #expect(!store.exists(hashB))
        #expect(store.files(in: hashA) == [middle, newest].flatMap { ["\($0.id.uuidString)-1.png", "\($0.id.uuidString).json"] }.sorted())
    }

    @Test func pruneNeverDeletesTheKeptSetEvenWhenItAlonePassesTheLimit() throws {
        let store = Store()
        defer { store.remove() }
        try store.keep([note()], modified: 1_000)
        let kept = try store.keep([note(image: .png)], images: [0: png], modified: 500)

        let deleted = try VersionNotes.prune(commonDir: Store.commonDir, in: store.folder, keeping: kept.id, limit: 10)

        #expect(deleted == 1)
        #expect(store.files(in: hashA) == ["\(kept.id.uuidString)-1.png", "\(kept.id.uuidString).json"])
    }

    @Test func pruneWithinTheLimitDeletesNothing() throws {
        let store = Store()
        defer { store.remove() }
        try store.keep([note()], modified: 1_000)
        let kept = try store.keep([note()], modified: 2_000)

        #expect(try VersionNotes.prune(commonDir: Store.commonDir, in: store.folder, keeping: kept.id, limit: 10_000) == 0)
        #expect(store.files(in: hashA).count == 2)
    }

    @Test func pruneDeletesAnUnreadableSetAloneAndLeavesAnotherRepositoryAlone() throws {
        let store = Store()
        defer { store.remove() }
        let other = "/tmp/heres-version-notes-tests/Other/.git"
        try store.keep([note()], commonDir: other, modified: 1)
        let unreadable = UUID()
        try store.write("{", as: "\(unreadable.uuidString).json", in: hashB)
        try store.write("x", as: "\(unreadable.uuidString)-1.png", in: hashB)
        let unreadableFile = store.commitFolder(hashB).appendingPathComponent("\(unreadable.uuidString).json")
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 10)], ofItemAtPath: unreadableFile.path)
        let kept = try store.keep([note()], modified: 2_000)

        let deleted = try VersionNotes.prune(commonDir: Store.commonDir, in: store.folder, keeping: kept.id, limit: 10)

        #expect(deleted == 1)
        #expect(store.files(in: hashB) == ["\(unreadable.uuidString)-1.png"])
        #expect(store.files(in: hashA, commonDir: other).count == 1)
    }

    @Test func pruneOfARepositoryWithoutAStoreDeletesNothing() throws {
        let store = Store()
        defer { store.remove() }

        #expect(try VersionNotes.prune(commonDir: Store.commonDir, in: store.folder, keeping: UUID(), limit: 0) == 0)
    }
}

private func readID(_ read: VersionNoteRead) -> String {
    switch read {
    case .set(let set): set.id.uuidString
    case .unreadable(let id, _): id
    }
}
