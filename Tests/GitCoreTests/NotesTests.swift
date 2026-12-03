import Foundation
import Testing
import GitCore

private let hashA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
private let hashB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
private let repo = URL(fileURLWithPath: "/tmp/repo")

private func caught(_ body: () throws(GitError) -> Void) -> GitError? {
    do {
        try body()
        return nil
    } catch {
        return error
    }
}

struct AnchorPlace: Sendable, CustomTestStringConvertible {
    let commit: String?
    var uncommitted = false
    var base: String?
    var file: String?
    var lines: String?
    var side = LineRange.Side.new

    var testDescription: String {
        "commit \(commit ?? "-"), uncommitted \(uncommitted), base \(base ?? "-"), file \(file ?? "-"), lines \(lines ?? "-") \(side)"
    }

    func anchor() throws(GitError) -> NoteAnchor {
        try NoteAnchor(commit: hash(commit), uncommitted: uncommitted, base: hash(base), file: path(), lines: range())
    }

    func target() throws(GitError) -> OpenTarget {
        try OpenTarget(folder: repo, commit: hash(commit), uncommitted: uncommitted, base: hash(base), file: path(), lines: range())
    }

    private func hash(_ raw: String?) throws(GitError) -> CommitHash? {
        try raw.map { (raw) throws(GitError) in try CommitHash(raw) }
    }

    private func path() throws(GitError) -> RepoPath? {
        try file.map { (raw) throws(GitError) in try RepoPath(raw) }
    }

    private func range() throws(GitError) -> LineRange? {
        try lines.map { (raw) throws(GitError) in try LineRange(raw, side: side) }
    }
}

@Suite struct NoteAnchorTests {
    @Test(arguments: [
        AnchorPlace(commit: hashA),
        AnchorPlace(commit: hashA, file: "src/a.js", lines: "40-58"),
        AnchorPlace(commit: nil, uncommitted: true),
        AnchorPlace(commit: hashA, base: hashB, file: "README.md"),
        AnchorPlace(commit: nil, uncommitted: true, base: hashB, file: "a.txt", lines: "12", side: .old),
    ])
    func eachKindOfPlaceIsAccepted(place: AnchorPlace) throws {
        let anchor = try place.anchor()

        #expect(anchor.commit?.value == place.commit)
        #expect(anchor.uncommitted == place.uncommitted)
        #expect(anchor.base?.value == place.base)
        #expect(anchor.file?.value == place.file)
        #expect(anchor.lines?.text == place.lines)
        #expect(anchor.lines.map { $0.side == place.side } ?? true)
    }

    @Test(arguments: [
        AnchorPlace(commit: "0123456"),
        AnchorPlace(commit: hashA, base: "0123456"),
        AnchorPlace(commit: hashA, uncommitted: true),
        AnchorPlace(commit: nil, base: hashB),
        AnchorPlace(commit: nil, file: "a.txt"),
        AnchorPlace(commit: hashA, lines: "40-58"),
        AnchorPlace(commit: nil, uncommitted: true, lines: "3", side: .old),
    ])
    func aRejectionCarriesOpenTargetsFieldAndReason(place: AnchorPlace) {
        let error = caught { () throws(GitError) in _ = try place.anchor() }

        #expect(error != nil)
        #expect(error == caught { () throws(GitError) in _ = try place.target() })
    }

    @Test func neitherACommitNorUncommittedIsRejected() {
        #expect(throws: GitError.invalidRequest(field: "commit", reason: "or uncommitted is required")) {
            try NoteAnchor(commit: nil, uncommitted: false, base: nil, file: nil, lines: nil)
        }
    }
}

private func note(_ text: String = "x") throws -> Note {
    try Note(anchor: NoteAnchor(commit: CommitHash(hashA), uncommitted: false, base: nil, file: nil, lines: nil), text: text)
}

@Suite struct NoteLimitsTests {
    @Test func textOf2000UTF16CodeUnitsEndingOutsideTheBMPIsAccepted() throws {
        let text = String(repeating: "a", count: 1_998) + "😀"

        #expect(try note(text).text == text)
    }

    @Test func textOf2001UTF16CodeUnitsIsRejectedThoughItHas2000Characters() {
        let text = String(repeating: "a", count: 1_999) + "😀"

        #expect(text.count == 2_000)
        #expect(throws: GitError.invalidRequest(field: "text", reason: "is longer than 2000 UTF-16 code units")) { try note(text) }
    }

    @Test(arguments: ["", " ", "\n", " \t\r\n "])
    func blankTextIsRejected(text: String) {
        #expect(throws: GitError.invalidRequest(field: "text", reason: "is blank")) { try note(text) }
    }

    @Test func aSetOfOneAndOf100NotesIsAccepted() throws {
        #expect(try NoteSet(title: nil, notes: [note()]).notes.count == 1)
        #expect(try NoteSet(title: nil, notes: Array(repeating: note(), count: 100)).notes.count == 100)
    }

    @Test func aSetWithoutNotesIsRejected() {
        #expect(throws: GitError.invalidRequest(field: "notes", reason: "expected at least one note")) { try NoteSet(title: nil, notes: []) }
    }

    @Test func aSetOf101NotesIsRejected() throws {
        let notes = Array(repeating: try note(), count: 101)

        #expect(throws: GitError.invalidRequest(field: "notes", reason: "has more than 100 notes")) { try NoteSet(title: nil, notes: notes) }
    }

    @Test func aTitleOf200UTF16CodeUnitsIsAccepted() throws {
        let title = String(repeating: "t", count: 198) + "😀"

        #expect(try NoteSet(title: title, notes: [note()]).title == title)
    }

    @Test(arguments: [
        (String(repeating: "t", count: 199) + "😀", "is longer than 200 UTF-16 code units"),
        ("", "is blank"),
        ("  ", "is blank"),
        ("How renames\nare parsed", "contains a line break"),
        ("How renames\r\nare parsed", "contains a line break"),
        ("How renames\u{2028}are parsed", "contains a line break"),
        ("How\trenames are parsed", "contains a control character"),
    ])
    func aTitleThatIsLongBlankOrHoldsALineBreakOrControlCharacterIsRejected(title: String, reason: String) throws {
        let notes = [try note()]

        #expect(throws: GitError.invalidRequest(field: "title", reason: reason)) { try NoteSet(title: title, notes: notes) }
    }
}

private let places = [
    AnchorPlace(commit: hashA),
    AnchorPlace(commit: hashA, file: "src/a.js", lines: "40-58"),
    AnchorPlace(commit: nil, uncommitted: true),
    AnchorPlace(commit: nil, uncommitted: true, file: "web/js/main.js", lines: "12", side: .old),
    AnchorPlace(commit: hashA, base: hashB, file: "README.md"),
    AnchorPlace(commit: nil, uncommitted: true, base: hashB, file: "a.txt", lines: "3-4", side: .old),
]

private func json(_ value: some Encodable) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value))
}

private func decodingMessage(_ text: String) -> String? {
    do {
        _ = try JSONDecoder().decode(NoteSet.self, from: Data(text.utf8))
        return nil
    } catch DecodingError.dataCorrupted(let context) {
        return context.debugDescription
    } catch {
        return "\(error)"
    }
}

private let validNote = #"{"commit":"\#(hashA)","text":"x"}"#

@Suite struct NoteSetCodingTests {
    @Test func aSetWithEachKindOfPlaceATitleAndOldLinesRoundTrips() throws {
        let set = try NoteSet(title: "How renames are parsed", notes: places.enumerated().map { index, place in
            try Note(anchor: place.anchor(), text: "Note \(index + 1): `code`, **bold**\n- item")
        })

        #expect(try JSONDecoder().decode(NoteSet.self, from: JSONEncoder().encode(set)) == set)
    }

    @Test func absentFieldsAreLeftOutAndUncommittedAppearsOnlyWhenTrue() throws {
        let set = try NoteSet(title: nil, notes: [
            Note(anchor: AnchorPlace(commit: hashA).anchor(), text: "On a commit."),
            Note(anchor: AnchorPlace(commit: nil, uncommitted: true, file: "a.txt", lines: "40-58", side: .old).anchor(), text: "Old lines."),
        ])

        #expect(try json(set) == .object([
            "version": .number(1),
            "notes": .array([
                .object(["commit": .string(hashA), "text": .string("On a commit.")]),
                .object([
                    "uncommitted": .bool(true), "file": .string("a.txt"),
                    "lines": .object(["side": .string("old"), "start": .number(40), "end": .number(58)]), "text": .string("Old lines."),
                ]),
            ]),
        ]))
    }

    @Test func aTitleIsWrittenBesideTheNotes() throws {
        let set = try NoteSet(title: "Tour", notes: [Note(anchor: AnchorPlace(commit: hashA).anchor(), text: "x")])

        #expect(try json(set) == .object([
            "version": .number(1), "title": .string("Tour"), "notes": .array([.object(["commit": .string(hashA), "text": .string("x")])]),
        ]))
    }

    @Test(arguments: places)
    func aNotesKeysAreTheNavigationKeysOfATargetWithTheSameFieldsPlusText(place: AnchorPlace) throws {
        let set = try NoteSet(title: nil, notes: [Note(anchor: place.anchor(), text: "x")])
        guard case .success(var navigation) = BridgeReply.navigation(try place.target()) else {
            Issue.record("expected a navigation")
            return
        }

        navigation["text"] = .string("x")
        #expect(try json(set) == .object(["version": .number(1), "notes": .array([.object(navigation)])]))
    }

    @Test(arguments: [
        (#"{"version":1,"notes":[{"commit":"\#(hashA)","text":"x","colour":"red"}]}"#, "Invalid notes[0].colour: isn't a field Heres knows."),
        (#"{"version":1,"notes":[\#(validNote),{"commit":"\#(hashA)","text":"x","b":1,"a":2}]}"#, "Invalid notes[1].a: isn't a field Heres knows."),
        (#"{"version":1,"notes":[\#(validNote)],"author":"me"}"#, "Invalid author: isn't a field Heres knows."),
        (
            #"{"version":1,"notes":[{"commit":"0123456","text":"x"}]}"#,
            "Invalid notes[0].commit: expected a full hash of 40 or 64 lowercase hexadecimal characters."
        ),
        (
            #"{"version":1,"notes":[{"commit":"HEAD","text":"x"}]}"#,
            "Invalid notes[0].commit: expected a full hash of 40 or 64 lowercase hexadecimal characters."
        ),
        (
            #"{"version":1,"notes":[{"commit":"\#(hashA)","lines":{"side":"new","start":1,"end":2},"text":"x"}]}"#,
            "Invalid notes[0].lines: requires a file."
        ),
        (
            #"{"version":1,"notes":[{"commit":"\#(hashA)","file":"a.txt","lines":{"side":"both","start":1,"end":2},"text":"x"}]}"#,
            "Invalid notes[0].lines.side: expected old or new."
        ),
        (
            #"{"version":1,"notes":[{"commit":"\#(hashA)","file":"a.txt","lines":{"side":"new","start":5,"end":2},"text":"x"}]}"#,
            "Invalid notes[0].lines: expected a start line no later than the end line."
        ),
        (
            #"{"version":1,"notes":[{"commit":"\#(hashA)","file":"a.txt","lines":{"side":"new","start":1,"end":2,"width":3},"text":"x"}]}"#,
            "Invalid notes[0].lines.width: isn't a field Heres knows."
        ),
        (
            #"{"version":1,"notes":[{"commit":"\#(hashA)","file":"/etc/passwd","text":"x"}]}"#,
            "Invalid notes[0].file: expected a path relative to the repository root."
        ),
        (#"{"version":1,"notes":[{"text":"x"}]}"#, "Invalid notes[0].commit: or uncommitted is required."),
        (#"{"version":1,"notes":[{"commit":"\#(hashA)","text":" "}]}"#, "Invalid notes[0].text: is blank."),
        (#"{"version":1,"notes":[{"commit":"\#(hashA)"}]}"#, "Invalid notes[0].text: is missing."),
        (#"{"version":1,"notes":[{"uncommitted":"yes","text":"x"}]}"#, "Invalid notes[0].uncommitted: expected a boolean."),
        (#"{"version":1,"notes":["x"]}"#, "Invalid notes[0]: expected an object."),
        (#"{"version":1,"notes":{"0":\#(validNote)}}"#, "Invalid notes: expected an array of notes."),
        (#"{"version":1}"#, "Invalid notes: is missing."),
        (#"{"version":1,"notes":[]}"#, "Invalid notes: expected at least one note."),
        (#"{"version":1,"title":"a\nb","notes":[\#(validNote)]}"#, "Invalid title: contains a line break."),
        (#"{"version":1,"title":7,"notes":[\#(validNote)]}"#, "Invalid title: expected a string."),
        (#"{"version":2,"notes":[\#(validNote)],"tags":[]}"#, "Invalid version: 2 isn't one this version of Heres reads."),
        (#"{"version":"1","notes":[\#(validNote)]}"#, "Invalid version: expected a whole number."),
        (#"{"notes":[\#(validNote)]}"#, "Invalid version: is missing."),
    ])
    func decodingRejectsABrokenRuleNamingTheField(text: String, message: String) {
        #expect(decodingMessage(text) == message)
    }
}

private func withFolder(_ body: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-notes-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(directory.appendingPathComponent("notes", isDirectory: true))
}

private func sampleSet() throws -> NoteSet {
    try NoteSet(title: "Tour", notes: places.map { place in try Note(anchor: place.anchor(), text: "On \(place.testDescription).") })
}

private func notHandedOver(_ id: UUID) -> GitError {
    .invalidRequest(field: "notes", reason: "no note set was handed over as \(id.uuidString); it may have been shown already")
}

@Suite struct NoteSetHandoffTests {
    @Test func theFolderIsBesideTheStateFile() {
        let folder = NoteSet.folder(besides: URL(fileURLWithPath: "/tmp/heres/selection.json"))

        #expect(folder == URL(fileURLWithPath: "/tmp/heres/notes", isDirectory: true))
    }

    @Test func aWrittenSetIsTakenEqualIntoAFolderWriteCreated() throws {
        try withFolder { folder in
            let set = try sampleSet()

            let id = try set.write(to: folder)

            #expect(try NoteSet.take(id, from: folder) == set)
        }
    }

    @Test func aSetIsWrittenAsItsCodedFormWithSortedKeysAndPlainSlashes() throws {
        try withFolder { folder in
            let set = try NoteSet(title: nil, notes: [Note(anchor: AnchorPlace(commit: hashA, file: "src/a.js", lines: "4").anchor(), text: "x")])

            let id = try set.write(to: folder)

            let written = try String(contentsOf: folder.appendingPathComponent("\(id.uuidString).json"), encoding: .utf8)
            #expect(written == #"{"notes":[{"commit":"\#(hashA)","file":"src/a.js","lines":{"end":4,"side":"new","start":4},"text":"x"}],"version":1}"#)
        }
    }

    @Test func aSecondTakeOfTheSameSetFailsNamingItsUUID() throws {
        try withFolder { folder in
            let id = try sampleSet().write(to: folder)
            _ = try NoteSet.take(id, from: folder)

            #expect(throws: notHandedOver(id)) { try NoteSet.take(id, from: folder) }
        }
    }

    @Test func anInvalidFileIsDeletedByTheTakeThatRejectsIt() throws {
        try withFolder { folder in
            let id = UUID()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(#"{"version":1,"notes":[]}"#.utf8).write(to: folder.appendingPathComponent("\(id.uuidString).json"))

            #expect(throws: GitError.invalidRequest(field: "notes", reason: "expected at least one note")) { try NoteSet.take(id, from: folder) }
            #expect(throws: notHandedOver(id)) { try NoteSet.take(id, from: folder) }
        }
    }

    @Test func aFileOfAnotherVersionIsRejectedNamingTheVersion() throws {
        try withFolder { folder in
            let id = UUID()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(#"{"version":2,"sets":[]}"#.utf8).write(to: folder.appendingPathComponent("\(id.uuidString).json"))

            #expect(throws: GitError.invalidRequest(field: "version", reason: "2 isn't one this version of Heres reads")) { try NoteSet.take(id, from: folder) }
        }
    }

    @Test func aFileThatIsntAJSONObjectIsRejectedNamingTheNotes() throws {
        try withFolder { folder in
            let id = UUID()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("[1, 2".utf8).write(to: folder.appendingPathComponent("\(id.uuidString).json"))

            #expect(throws: GitError.invalidRequest(field: "notes", reason: "the note set isn't a JSON object")) { try NoteSet.take(id, from: folder) }
        }
    }

    @Test func aDiscardedSetIsNoLongerHandedOver() throws {
        try withFolder { folder in
            let id = try sampleSet().write(to: folder)

            try NoteSet.discard(id, from: folder)

            #expect(throws: notHandedOver(id)) { try NoteSet.take(id, from: folder) }
        }
    }

    @Test func discardingAMissingSetSucceeds() throws {
        try withFolder { folder in
            #expect(throws: Never.self) { try NoteSet.discard(UUID(), from: folder) }
        }
    }

    @Test func removingTheFolderRemovesItWithItsSets() throws {
        try withFolder { folder in
            _ = try sampleSet().write(to: folder)
            _ = try sampleSet().write(to: folder)

            try NoteSet.removeFolder(folder)

            #expect(!FileManager.default.fileExists(atPath: folder.path))
        }
    }

    @Test func removingAMissingFolderSucceeds() throws {
        try withFolder { folder in
            #expect(throws: Never.self) { try NoteSet.removeFolder(folder) }
        }
    }

    @Test func aSetThatCantBeWrittenFailsNamingTheNotes() throws {
        try withFolder { folder in
            try FileManager.default.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: folder)

            #expect { try sampleSet().write(to: folder) } throws: { error in
                guard case GitError.invalidRequest(let field, let reason) = error else { return false }
                return field == "notes" && reason.hasPrefix("the note set couldn't be written to \(folder.path): ")
            }
        }
    }
}
