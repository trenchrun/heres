import Foundation
import GitCore
import Testing
@testable import heres_cli

@Suite struct DecodeNotesTests {
    @Test(arguments: [
        (#"{"commit": "HEAD~2", "text": "t"}"#, NotePlace.commit("HEAD~2")),
        (#"{"uncommitted": true, "text": "t"}"#, .uncommitted),
        (#"{"base": "main", "commit": "HEAD", "text": "t"}"#, .range(.commits(base: "main", head: "HEAD", mergeBase: false))),
        (#"{"base": "main", "commit": "HEAD", "mergeBase": true, "text": "t"}"#, .range(.commits(base: "main", head: "HEAD", mergeBase: true))),
        (#"{"base": "main", "uncommitted": true, "text": "t"}"#, .range(.workingTree(base: "main", mergeBase: false))),
        (#"{"base": "main", "uncommitted": true, "mergeBase": true, "text": "t"}"#, .range(.workingTree(base: "main", mergeBase: true))),
    ])
    func eachPlaceMapsToItsForm(note: String, place: NotePlace) throws {
        #expect(try decode(notes: note) == NotesInput(title: nil, notes: [NoteInput(place: place, file: nil, lines: nil, text: "t")]))
    }

    @Test func aSetKeepsItsTitleAndItsNotesInOrderWithTheirFilesAndLines() throws {
        let input = try decode(#"""
            {"title": "How renames are parsed", "notes": [
              {"commit": "HEAD~2", "text": "First."},
              {"commit": "HEAD~2", "file": "web/js/parse.js", "lines": "40-58", "text": "Second."},
              {"uncommitted": true, "file": "web/js/main.js", "lines": "12", "side": "old", "text": "Third."}
            ]}
            """#)

        #expect(input == NotesInput(title: "How renames are parsed", notes: [
            NoteInput(place: .commit("HEAD~2"), file: nil, lines: nil, text: "First."),
            NoteInput(place: .commit("HEAD~2"), file: try RepoPath("web/js/parse.js"), lines: try LineRange(side: .new, start: 40, end: 58), text: "Second."),
            NoteInput(place: .uncommitted, file: try RepoPath("web/js/main.js"), lines: try LineRange(side: .old, start: 12, end: 12), text: "Third."),
        ]))
    }

    @Test func linesWithoutASideAreNewLines() throws {
        let input = try decode(notes: #"{"commit": "HEAD", "file": "a.txt", "lines": "7", "text": "t"}"#)

        #expect(input.notes.first?.lines == (try LineRange(side: .new, start: 7, end: 7)))
    }

    @Test func aNullOptionalValueReadsAsAbsent() throws {
        let input = try decode(#"{"title": null, "notes": [{"commit": "HEAD", "uncommitted": null, "base": null, "file": null, "text": "t"}]}"#)

        #expect(input == NotesInput(title: nil, notes: [NoteInput(place: .commit("HEAD"), file: nil, lines: nil, text: "t")]))
    }

    @Test(arguments: [
        ("{", "isn't valid JSON: Unexpected end of file"),
        ("", "isn't valid JSON: Unexpected end of file"),
        (#"[{"commit": "HEAD", "text": "t"}]"#, "expected a JSON object"),
        (#""notes""#, "expected a JSON object"),
        (#"{"notes": [{"commit": "HEAD", "text": "t"}], "colour": "red", "author": "me"}"#,
         "author: isn't a key of a note set, which takes title and notes"),
        (#"{"title": "t"}"#, "notes: is missing"),
        (#"{"notes": null}"#, "notes: is missing"),
        (#"{"notes": {"commit": "HEAD", "text": "t"}}"#, "notes: expected an array of notes"),
        (#"{"notes": []}"#, "notes: expected 1 to 100 notes, not 0"),
        (#"{"notes": ["HEAD"]}"#, "notes[0]: expected an object"),
        (#"{"title": 3, "notes": [{"commit": "HEAD", "text": "t"}]}"#, "title: expected a string"),
        (#"{"title": " ", "notes": [{"commit": "HEAD", "text": "t"}]}"#, "title: is blank"),
        (#"{"title": "Two\nlines", "notes": [{"commit": "HEAD", "text": "t"}]}"#, "title: contains a line break"),
    ])
    func aMistakeInTheSetNamesItsPlace(json: String, message: String) {
        #expect(throws: NotesInputError(message: message)) { try decode(json) }
    }

    @Test func moreThan100NotesAreRejected() {
        let notes = Array(repeating: #"{"commit": "HEAD", "text": "t"}"#, count: 101).joined(separator: ",")

        #expect(throws: NotesInputError(message: "notes: expected 1 to 100 notes, not 101")) { try decode(#"{"notes": [\#(notes)]}"#) }
    }

    @Test func aTitleOver200CodeUnitsIsRejected() {
        let title = String(repeating: "t", count: 201)

        #expect(throws: NotesInputError(message: "title: is longer than 200 UTF-16 code units")) {
            try decode(#"{"title": "\#(title)", "notes": [{"commit": "HEAD", "text": "t"}]}"#)
        }
    }

    @Test func textOf2001CodeUnitsIsRejectedAnd2000IsKept() throws {
        // each emoji is two UTF-16 code units
        let kept = String(repeating: "😀", count: 1_000), rejected = kept + "x"

        #expect(try decode(notes: #"{"commit": "HEAD", "text": "\#(kept)"}"#).notes.first?.text == kept)
        #expect(throws: NotesInputError(message: "notes[0].text: is longer than 2000 UTF-16 code units")) {
            try decode(notes: #"{"commit": "HEAD", "text": "\#(rejected)"}"#)
        }
    }

    @Test(arguments: [
        (#"{"commit": "HEAD", "text": "t", "colour": "red"}"#,
         "notes[1].colour: isn't a key of a note, which takes commit, uncommitted, base, mergeBase, file, lines, side and text"),
        (#"{"commit": "HEAD"}"#, "notes[1].text: is missing"),
        (#"{"commit": "HEAD", "text": 5}"#, "notes[1].text: expected a string"),
        (#"{"commit": "HEAD", "text": " \n "}"#, "notes[1].text: is blank"),
        (#"{"commit": 5, "text": "t"}"#, "notes[1].commit: expected a string"),
        (#"{"commit": "-p", "text": "t"}"#, #"notes[1].commit: starts with "-""#),
        (#"{"commit": "", "text": "t"}"#, "notes[1].commit: is empty"),
        (#"{"commit": "HEAD", "base": "-x", "text": "t"}"#, #"notes[1].base: starts with "-""#),
        (#"{"commit": "HEAD", "base": ["main"], "text": "t"}"#, "notes[1].base: expected a string"),
        (#"{"uncommitted": false, "text": "t"}"#, "notes[1].uncommitted: expected true"),
        (#"{"uncommitted": "yes", "text": "t"}"#, "notes[1].uncommitted: expected true"),
        (#"{"commit": "HEAD", "base": "main", "mergeBase": false, "text": "t"}"#, "notes[1].mergeBase: expected true"),
        (#"{"commit": "HEAD", "file": 5, "text": "t"}"#, "notes[1].file: expected a string"),
        (#"{"commit": "HEAD", "file": "/etc/hosts", "text": "t"}"#, "notes[1].file: expected a path relative to the repository root"),
        (#"{"commit": "HEAD", "file": "./a.txt", "text": "t"}"#, #"notes[1].file: contains a "." component"#),
        (#"{"commit": "HEAD", "file": "a.txt", "lines": "0", "text": "t"}"#,
         "notes[1].lines: expected <n>[-<m>], lines n to m with 1 ≤ n ≤ m, such as 40 or 40-58"),
        (#"{"commit": "HEAD", "file": "a.txt", "lines": "9-3", "text": "t"}"#,
         "notes[1].lines: expected <n>[-<m>], lines n to m with 1 ≤ n ≤ m, such as 40 or 40-58"),
        (#"{"commit": "HEAD", "file": "a.txt", "lines": 12, "text": "t"}"#, "notes[1].lines: expected a string"),
        (#"{"commit": "HEAD", "file": "a.txt", "lines": "3", "side": "both", "text": "t"}"#, "notes[1].side: expected old or new"),
        (#"{"commit": "HEAD", "file": "a.txt", "lines": "3", "side": 1, "text": "t"}"#, "notes[1].side: expected old or new"),
        (#"{"commit": "HEAD", "uncommitted": true, "text": "t"}"#, "notes[1]: expected commit or uncommitted, not both"),
        (#"{"file": "a.txt", "text": "t"}"#, "notes[1]: expected commit or uncommitted"),
        (#"{"commit": "HEAD", "mergeBase": true, "text": "t"}"#, "notes[1].mergeBase: requires base"),
        (#"{"commit": "HEAD", "lines": "3", "text": "t"}"#, "notes[1].lines: requires file"),
        (#"{"commit": "HEAD", "file": "a.txt", "side": "old", "text": "t"}"#, "notes[1].side: requires lines"),
    ])
    func aMistakeInANoteNamesItsPlace(note: String, message: String) {
        #expect(throws: NotesInputError(message: message)) { try decode(notes: #"{"commit": "HEAD", "text": "fine"}"#, note) }
    }
}

@Suite struct DecodeKeptNotesTests {
    @Test func aKeptNoteKeepsItsImageAsTyped() throws {
        let input = try decode(kept: #"{"commit": "HEAD", "file": "a.txt", "image": "shots/reminder.png", "text": "t"}"#)

        #expect(input == NotesInput(title: nil, notes: [
            NoteInput(place: .commit("HEAD"), file: try RepoPath("a.txt"), lines: nil, text: "t", image: "shots/reminder.png"),
        ]))
    }

    @Test func aNullRefusedFieldReadsAsAbsent() throws {
        let input = try decode(kept: #"{"commit": "HEAD", "uncommitted": null, "base": null, "mergeBase": null, "image": null, "text": "t"}"#)

        #expect(input.notes == [NoteInput(place: .commit("HEAD"), file: nil, lines: nil, text: "t")])
    }

    @Test func anImageIsRefusedWithoutKeep() {
        #expect(throws: NotesInputError(message: "notes[0].image: only kept notes take an image (--keep)")) {
            try decode(notes: #"{"commit": "HEAD", "image": "a.png", "text": "t"}"#)
        }
    }

    @Test(arguments: [
        (#"{"file": "a.txt", "text": "t"}"#, "notes[1]: expected commit; kept notes are on a commit"),
        (#"{"uncommitted": true, "text": "t"}"#, "notes[1].uncommitted: kept notes are on a commit"),
        (#"{"commit": "HEAD", "base": "main", "text": "t"}"#, "notes[1].base: kept notes are on a commit"),
        (#"{"commit": "HEAD", "mergeBase": true, "text": "t"}"#, "notes[1].mergeBase: kept notes are on a commit"),
        (#"{"commit": "HEAD", "image": "", "text": "t"}"#, "notes[1].image: is empty"),
        (#"{"commit": "HEAD", "image": 5, "text": "t"}"#, "notes[1].image: expected a string"),
        (#"{"commit": "HEAD", "text": "t", "colour": "red"}"#,
         "notes[1].colour: isn't a key of a kept note, which takes commit, file, lines, side, text and image"),
    ])
    func aMistakeInAKeptNoteNamesItsPlace(note: String, message: String) {
        #expect(throws: NotesInputError(message: message)) { try decode(kept: #"{"commit": "HEAD", "text": "fine"}"#, note) }
    }

    @Test func twentyImagesAreKeptAnd21Refused() throws {
        let images = (1...20).map { #"{"commit": "HEAD", "image": "\#($0).png", "text": "t"}"# }

        #expect(try decode(kept: images + [#"{"commit": "HEAD", "text": "t"}"#]).notes.count == 21)
        #expect(throws: NotesInputError(message: "notes: expected at most 20 images, not 21")) {
            try decode(kept: images + [#"{"commit": "HEAD", "image": "21.png", "text": "t"}"#])
        }
    }
}

@Suite struct DecodePlaceTests {
    @Test func noPlaceKeysAreTheRepositoryItself() throws {
        #expect(try decodePlace("{}") == PlaceInput(place: nil, file: nil, lines: nil))
    }

    @Test func aPlaceKeepsItsFileAndLines() throws {
        let place = try decodePlace(#"{"base": "main", "commit": "HEAD", "file": "a.txt", "lines": "3-4", "side": "old"}"#)

        #expect(place == PlaceInput(
            place: .range(.commits(base: "main", head: "HEAD", mergeBase: false)), file: try RepoPath("a.txt"),
            lines: try LineRange(side: .old, start: 3, end: 4)))
    }

    @Test(arguments: [
        (#"{"file": "a.txt"}"#, "targets[2].file: requires commit or uncommitted"),
        (#"{"base": "main"}"#, "targets[2].base: requires commit or uncommitted"),
        (#"{"base": "main", "mergeBase": true}"#, "targets[2].base: requires commit or uncommitted"),
        (#"{"mergeBase": true}"#, "targets[2].mergeBase: requires base"),
        (#"{"commit": "HEAD", "uncommitted": true}"#, "targets[2]: expected commit or uncommitted, not both"),
        (#"{"commit": "HEAD", "lines": "3"}"#, "targets[2].lines: requires file"),
    ])
    func aMistakeIsNamedByThePrefix(json: String, message: String) {
        #expect(throws: NotesInputError(message: message)) { try decodePlace(json, prefix: "targets[2].") }
    }

    @Test func aMistakeWithoutAPrefixOrKeyIsTheProblemAlone() {
        #expect(throws: NotesInputError(message: "expected commit or uncommitted, not both")) {
            try decodePlace(#"{"commit": "HEAD", "uncommitted": true}"#)
        }
    }

    @Test func aDecodedObjectReadsAsTheSameInputDoes() throws {
        let json = #"{"title": "Tour", "notes": [{"commit": "HEAD", "file": "a.txt", "lines": "2", "text": "t"}]}"#
        let object = try CLI.inputObject(Data(json.utf8))

        #expect(try CLI.decodeNotes(object) == decode(json))
    }
}

private func decodePlace(_ json: String, prefix: String = "") throws(NotesInputError) -> PlaceInput {
    try CLI.decodePlace(InputFields(values: CLI.inputObject(Data(json.utf8)), prefix: prefix))
}

private func decode(_ json: String) throws(NotesInputError) -> NotesInput {
    try CLI.decodeNotes(Data(json.utf8))
}

private func decode(notes: String...) throws(NotesInputError) -> NotesInput {
    try decode(#"{"notes": [\#(notes.joined(separator: ","))]}"#)
}

private func decode(kept notes: String...) throws(NotesInputError) -> NotesInput {
    try decode(kept: notes)
}

private func decode(kept notes: [String]) throws(NotesInputError) -> NotesInput {
    try CLI.decodeNotes(Data(#"{"notes": [\#(notes.joined(separator: ","))]}"#.utf8), keep: true)
}

@Suite struct ResolveNotesTests {
    @Test func aSetWithEveryPlaceBuildsItsNotesInOrder() async throws {
        let lines = try LineRange(side: .old, start: 3, end: 5)
        let input = NotesInput(title: "Tour", notes: [
            NoteInput(place: .commit("HEAD"), file: nil, lines: nil, text: "On HEAD."),
            NoteInput(place: .uncommitted, file: try RepoPath("a.txt"), lines: lines, text: "Uncommitted."),
            NoteInput(place: .range(.commits(base: "main", head: "feature", mergeBase: true)), file: try RepoPath("b.txt"), lines: nil, text: "Branch."),
            NoteInput(place: .range(.workingTree(base: "main", mergeBase: false)), file: nil, lines: nil, text: "Working tree."),
        ])

        let set = try await resolve(input).set

        #expect(set == (try NoteSet(title: "Tour", notes: [
            Note(anchor: NoteAnchor(commit: hash(head), uncommitted: false, base: nil, file: nil, lines: nil), text: "On HEAD."),
            Note(anchor: NoteAnchor(commit: nil, uncommitted: true, base: nil, file: RepoPath("a.txt"), lines: lines), text: "Uncommitted."),
            Note(anchor: NoteAnchor(commit: hash(feature), uncommitted: false, base: hash(base), file: RepoPath("b.txt"), lines: nil), text: "Branch."),
            Note(anchor: NoteAnchor(commit: nil, uncommitted: true, base: hash(main), file: nil, lines: nil), text: "Working tree."),
        ])))
    }

    @Test func aRevisionInFiveNotesResolvesOnce() async throws {
        let notes = [
            NotePlace.commit("HEAD"), .commit("HEAD"), .range(.commits(base: "main", head: "HEAD", mergeBase: false)),
            .range(.workingTree(base: "main", mergeBase: true)), .commit("HEAD"),
        ].map { NoteInput(place: $0, file: nil, lines: nil, text: "t") }

        let resolution = try await resolve(NotesInput(title: nil, notes: notes))

        #expect(resolution.resolved.filter { $0 == "HEAD" }.count == 1)
        #expect(resolution.resolved.filter { $0 == "main" }.count == 1)
    }

    @Test func aRangeInThreeNotesAsksForItsMergeBasesOnceAndWarnsOnce() async throws {
        let range = NotePlace.range(.commits(base: "main", head: "feature", mergeBase: true))
        let notes = (1...3).map { NoteInput(place: range, file: nil, lines: nil, text: "Note \($0).") }

        let resolution = try await resolve(NotesInput(title: nil, notes: notes), mergeBases: [base, other])

        #expect(resolution.asked == [[main, feature]])
        #expect(resolution.warnings == ["warning: main and feature have several merge bases; using \(base)."])
        #expect(resolution.set.notes.map(\.anchor.base) == Array(repeating: try hash(base), count: 3))
    }

    @Test func aRevisionNamingNoCommitFailsAsCommitDoes() async {
        let input = NotesInput(title: nil, notes: [NoteInput(place: .commit("nope"), file: nil, lines: nil, text: "t")])

        await #expect(throws: CLIError("nope doesn't name a commit in repo.")) { try await resolve(input) }
    }

    @Test func aRangeRevisionNamingNoCommitFailsAsHeresDiffDoes() async {
        let input = NotesInput(title: nil, notes: [NoteInput(place: .range(.workingTree(base: "nope", mergeBase: false)), file: nil, lines: nil, text: "t")])

        await #expect(throws: CLIError("nope doesn't name a commit in repo.")) { try await resolve(input) }
    }

    @Test func endsWithoutAMergeBaseFailAsHeresDiffDoes() async {
        let range = NotePlace.range(.commits(base: "main", head: "feature", mergeBase: true))
        let input = NotesInput(title: nil, notes: [NoteInput(place: range, file: nil, lines: nil, text: "t")])

        await #expect(throws: CLIError("main and feature have no merge base.")) { try await resolve(input, mergeBases: []) }
    }
}

@Suite struct PlaceResolverTests {
    @Test(arguments: [
        (nil, nil, false, nil), (NotePlace.commit("HEAD"), head, false, nil), (.uncommitted, nil, true, nil),
        (.range(.commits(base: "main", head: "feature", mergeBase: false)), feature, false, main),
        (.range(.workingTree(base: "main", mergeBase: true)), nil, true, base),
    ])
    func eachPlaceGivesItsCommitUncommittedFlagAndBase(place: NotePlace?, commit: String?, uncommitted: Bool, base: String?) async throws {
        var resolver = try placeResolver()

        let resolved = try await resolver.resolve(place)

        #expect(resolved.commit == (try commit.map(hash)))
        #expect(resolved.uncommitted == uncommitted)
        #expect(resolved.base == (try base.map(hash)))
    }

    @Test func aRevisionNamingNoCommitFails() async throws {
        var resolver = try placeResolver()

        await #expect(throws: CLIError("nope doesn't name a commit in repo.")) { try await resolver.resolve(.commit("nope")) }
    }
}

private func placeResolver() throws -> PlaceResolver {
    let commits = try ["main": main, "feature": feature, "HEAD": head].mapValues(hash)
    let bases = [try hash(base)]
    return PlaceResolver(repoName: "repo", resolve: { commits[$0] }, mergeBases: { _, _ in bases }, warn: { _ in })
}

private let main = String(repeating: "1", count: 40)
private let feature = String(repeating: "2", count: 40)
private let head = String(repeating: "3", count: 40)
private let base = String(repeating: "4", count: 40)
private let other = String(repeating: "5", count: 40)

private func hash(_ value: String) throws -> CommitHash {
    try CommitHash(value)
}

private struct NotesResolution {
    let set: NoteSet
    let resolved: [String]
    let asked: [[String]]
    let warnings: [String]
}

@discardableResult
private func resolve(_ input: NotesInput, mergeBases: [String] = [base]) async throws -> NotesResolution {
    let commits = try ["main": main, "feature": feature, "HEAD": head].mapValues(hash)
    let bases = try mergeBases.map(hash)
    var resolved: [String] = [], asked: [[String]] = [], warnings: [String] = []
    let set = try await CLI.resolveNotes(
        input, repoName: "repo", resolve: { resolved.append($0); return commits[$0] }, mergeBases: { asked.append([$0.value, $1.value]); return bases },
        warn: { warnings.append($0) })
    return NotesResolution(set: set, resolved: resolved, asked: asked, warnings: warnings)
}
