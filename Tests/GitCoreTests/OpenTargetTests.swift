import Foundation
import Testing
import GitCore

private let sha1 = "0123456789abcdef0123456789abcdef01234567"
private let sha256 = String(repeating: "ab", count: 32)
private let noteSetID = UUID(uuidString: "8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F")!
private let repliesID = UUID(uuidString: "1C2D3E4F-5A6B-4C7D-8E9F-A0B1C2D3E4F5")!

private func invalidField(_ error: any Error) -> String? {
    guard case GitError.invalidRequest(field: let field, reason: _) = error else { return nil }
    return field
}

private func link(_ string: String) -> URL {
    URL(string: string)!
}

@Suite struct OpenTargetTests {
    @Test func aTargetsURLHasTheDocumentedForm() throws {
        let target = try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo"), commit: CommitHash(sha1), file: RepoPath("src/a.txt"))

        #expect(target.url.absoluteString == "heres://open?repo=/tmp/repo&commit=\(sha1)&file=src/a.txt")
    }

    @Test func theDocumentedFormReads() throws {
        let target = try OpenTarget(url: link("heres://open?repo=/tmp/repo&commit=\(sha1)&file=src/a.txt"))

        #expect(target.folder.path == "/tmp/repo")
        #expect(target.commit == (try CommitHash(sha1)))
        #expect(target.file == (try RepoPath("src/a.txt")))
    }

    @Test func aTargetWithLinesAndBackgroundHasTheDocumentedForm() throws {
        let target = try OpenTarget(
            folder: URL(fileURLWithPath: "/tmp/repo"), commit: CommitHash(sha1), file: RepoPath("src/a.txt"),
            lines: LineRange(side: .new, start: 40, end: 58), background: true)

        #expect(target.url.absoluteString == "heres://open?repo=/tmp/repo&commit=\(sha1)&file=src/a.txt&lines=40-58&side=new&background=1")
    }

    @Test func theDocumentedFormWithLinesSideAndBackgroundReads() throws {
        let target = try OpenTarget(url: link("heres://open?repo=/tmp/repo&commit=\(sha1)&file=src/a.txt&lines=40-58&side=old&background=1"))

        #expect(target.lines == (try LineRange(side: .old, start: 40, end: 58)))
        #expect(target.background)
    }

    @Test func linesWithoutASideAreNewLines() throws {
        let target = try OpenTarget(url: link("heres://open?repo=/tmp/repo&commit=\(sha1)&file=a.txt&lines=7"))

        #expect(target.lines == (try LineRange(side: .new, start: 7, end: 7)))
    }

    @Test func anUncommittedTargetHasTheDocumentedForm() throws {
        let target = try OpenTarget(
            folder: URL(fileURLWithPath: "/tmp/repo"), commit: nil, uncommitted: true, file: RepoPath("src/a.txt"),
            lines: LineRange(side: .new, start: 2, end: 3), background: true)

        #expect(target.url.absoluteString == "heres://open?repo=/tmp/repo&uncommitted=1&file=src/a.txt&lines=2-3&side=new&background=1")
    }

    @Test func theDocumentedUncommittedFormReads() throws {
        let target = try OpenTarget(url: link("heres://open?repo=/tmp/repo&uncommitted=1&file=src/a.txt&lines=2-3&side=old&background=1"))

        #expect(target.uncommitted)
        #expect(target.commit == nil)
        #expect(target.file == (try RepoPath("src/a.txt")))
        #expect(target.lines == (try LineRange(side: .old, start: 2, end: 3)))
        #expect(target.background)
    }

    @Test func aCommitRangeHasTheDocumentedForm() throws {
        let target = try OpenTarget(
            folder: URL(fileURLWithPath: "/tmp/repo"), commit: CommitHash(sha1), base: CommitHash(sha256), file: RepoPath("src/a.txt"),
            lines: LineRange(side: .old, start: 4, end: 6))

        #expect(target.url.absoluteString == "heres://open?repo=/tmp/repo&commit=\(sha1)&base=\(sha256)&file=src/a.txt&lines=4-6&side=old")
    }

    @Test func theDocumentedCommitRangeFormReads() throws {
        let target = try OpenTarget(url: link("heres://open?repo=/tmp/repo&commit=\(sha1)&base=\(sha256)&file=src/a.txt&lines=4-6&side=old"))

        #expect(target.commit == (try CommitHash(sha1)))
        #expect(target.base == (try CommitHash(sha256)))
        #expect(!target.uncommitted)
        #expect(target.file == (try RepoPath("src/a.txt")))
        #expect(target.lines == (try LineRange(side: .old, start: 4, end: 6)))
    }

    @Test func aWorkingTreeRangeHasTheDocumentedForm() throws {
        let target = try OpenTarget(
            folder: URL(fileURLWithPath: "/tmp/repo"), commit: nil, uncommitted: true, base: CommitHash(sha1), file: RepoPath("a.txt"), background: true)

        #expect(target.url.absoluteString == "heres://open?repo=/tmp/repo&uncommitted=1&base=\(sha1)&file=a.txt&background=1")
    }

    @Test func theDocumentedWorkingTreeRangeFormReads() throws {
        let target = try OpenTarget(url: link("heres://open?repo=/tmp/repo&uncommitted=1&base=\(sha1)&file=a.txt&background=1"))

        #expect(target.uncommitted)
        #expect(target.commit == nil)
        #expect(target.base == (try CommitHash(sha1)))
        #expect(target.file == (try RepoPath("a.txt")))
        #expect(target.background)
    }

    @Test(arguments: ["heres://open?repo=/tmp/repo&commit=\(sha1)", "heres://open?repo=/tmp/repo&uncommitted=1"])
    func aTargetWithoutABaseIsntARange(string: String) throws {
        #expect(try OpenTarget(url: link(string)).base == nil)
    }

    @Test func aTargetWithACommitIsntUncommitted() throws {
        #expect(!(try OpenTarget(url: link("heres://open?repo=/tmp/repo&commit=\(sha1)"))).uncommitted)
    }

    @Test func aTargetWithoutLinesOrBackgroundReadsAsSuch() throws {
        let target = try OpenTarget(url: link("heres://open?repo=/tmp/repo&commit=\(sha1)&file=a.txt"))

        #expect(target.lines == nil)
        #expect(!target.background)
    }

    @Test func aFolderAloneReads() throws {
        let target = try OpenTarget(url: link("heres://open?repo=/tmp/repo"))

        #expect(target.folder.path == "/tmp/repo")
        #expect(target.commit == nil)
        #expect(target.file == nil)
    }

    @Test func aStrayAmpersandIsIgnored() throws {
        #expect(try OpenTarget(url: link("heres://open?&repo=/tmp/repo&")).folder.path == "/tmp/repo")
    }

    @Test func aPlusSignReadsAsAPlusSign() throws {
        let target = try OpenTarget(url: link("heres://open?repo=/tmp/c++&commit=\(sha1)&file=a+b.txt"))

        #expect(target.folder.path == "/tmp/c++")
        #expect(target.file == (try RepoPath("a+b.txt")))
    }

    @Test(arguments: [
        ("/tmp/my repo", "src/a b.txt"),
        ("/tmp/a&b=c", "x&y=z.txt"),
        ("/tmp/#1?", "notes/#2?.md"),
        ("/tmp/c++", "a+b.txt"),
        ("/tmp/100%", "50%20off.txt"),
        ("/Users/me/données", "dossier/naïve 日本.txt"),
    ])
    func aTargetRoundTripsThroughItsURL(folder: String, file: String) throws {
        let target = try OpenTarget(folder: URL(fileURLWithPath: folder, isDirectory: true), commit: CommitHash(sha1), file: RepoPath(file))

        let read = try OpenTarget(url: target.url)

        #expect(read == target)
        #expect(read.folder.path == folder)
        #expect(read.file?.value == file)
    }

    @Test func aTargetWithoutAFileRoundTrips() throws {
        let target = try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo", isDirectory: true), commit: CommitHash(sha256), file: nil)

        #expect(try OpenTarget(url: target.url) == target)
    }

    @Test(arguments: [
        (LineRange.Side.old, 40, 58, false),
        (.new, 40, 58, false),
        (.new, 7, 7, false),
        (.old, 1, 1, true),
    ])
    func aTargetWithLinesRoundTrips(side: LineRange.Side, start: Int, end: Int, background: Bool) throws {
        let target = try OpenTarget(
            folder: URL(fileURLWithPath: "/tmp/repo", isDirectory: true), commit: CommitHash(sha1), file: RepoPath("a.txt"),
            lines: LineRange(side: side, start: start, end: end), background: background)

        #expect(try OpenTarget(url: target.url) == target)
    }

    @Test func aBackgroundFolderRoundTrips() throws {
        let target = try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo", isDirectory: true), commit: nil, file: nil, background: true)

        #expect(try OpenTarget(url: target.url) == target)
    }

    @Test(arguments: [nil, "a.txt"])
    func anUncommittedTargetRoundTrips(file: String?) throws {
        let target = try OpenTarget(
            folder: URL(fileURLWithPath: "/tmp/repo", isDirectory: true), commit: nil, uncommitted: true, file: file.map { try RepoPath($0) })

        #expect(try OpenTarget(url: target.url) == target)
    }

    @Test(arguments: [false, true])
    func aRangeRoundTrips(uncommitted: Bool) throws {
        let target = try OpenTarget(
            folder: URL(fileURLWithPath: "/tmp/repo", isDirectory: true), commit: uncommitted ? nil : CommitHash(sha1), uncommitted: uncommitted,
            base: CommitHash(sha256), file: RepoPath("a.txt"), lines: LineRange(side: .new, start: 2, end: 3))

        #expect(try OpenTarget(url: target.url) == target)
    }

    @Test func parenthesesAreEncodedSoTheURLIsOneMarkdownLinkDestination() throws {
        let target = try OpenTarget(
            folder: URL(fileURLWithPath: "/tmp/a (1)", isDirectory: true), commit: CommitHash(sha1), file: RepoPath("b (2).txt"),
            lines: LineRange(side: .new, start: 3, end: 5))

        #expect(!target.url.absoluteString.contains("("))
        #expect(!target.url.absoluteString.contains(")"))
        let read = try OpenTarget(url: target.url)
        #expect(read == target)
        #expect(read.folder.path == "/tmp/a (1)")
        #expect(read.file?.value == "b (2).txt")
    }

    @Test func aFolderWithoutATrailingSlashEqualsTheSameFolderWithOne() throws {
        let plain = try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo"), commit: nil, file: nil)
        let directory = try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo/", isDirectory: true), commit: nil, file: nil)

        #expect(plain == directory)
    }

    @Test(arguments: ["http://open?repo=/tmp/repo", "file:///tmp/repo"])
    func anotherSchemeNamesTheScheme(string: String) {
        #expect { try OpenTarget(url: link(string)) } throws: { invalidField($0) == "scheme" }
    }

    @Test(arguments: ["heres://close?repo=/tmp/repo", "heres:open?repo=/tmp/repo"])
    func anotherHostNamesTheHost(string: String) {
        #expect { try OpenTarget(url: link(string)) } throws: { invalidField($0) == "host" }
    }

    @Test(arguments: ["heres://open/x?repo=/tmp/repo", "heres://open?repo=/tmp/a#b", "heres://me@open?repo=/tmp/repo", "heres://open:1?repo=/tmp/repo"])
    func aPathFragmentUserOrPortNamesTheURL(string: String) {
        #expect { try OpenTarget(url: link(string)) } throws: { invalidField($0) == "url" }
    }

    @Test(arguments: ["heres://open", "heres://open?", "heres://open?repo", "heres://open?repo=", "heres://open?repo=tmp/repo", "heres://open?repo=/tmp/a%00b"])
    func aMissingEmptyOrRelativeRepoNamesTheRepo(string: String) {
        #expect { try OpenTarget(url: link(string)) } throws: { invalidField($0) == "repo" }
    }

    @Test(arguments: ["HEAD", "", "0123456", String(repeating: "a", count: 39), sha1.uppercased(), sha1 + "0"])
    func aCommitOtherThanAFullHashNamesTheCommit(commit: String) {
        #expect { try OpenTarget(url: link("heres://open?repo=/tmp/repo&commit=\(commit)")) } throws: { invalidField($0) == "commit" }
    }

    @Test func aFileWithoutACommitOrUncommittedNamesTheFile() {
        #expect { try OpenTarget(url: link("heres://open?repo=/tmp/repo&file=a.txt")) } throws: { invalidField($0) == "file" }
    }

    @Test(arguments: ["", "/etc/passwd"])
    func aFileThatRepoPathRejectsNamesTheFile(file: String) {
        #expect { try OpenTarget(url: link("heres://open?repo=/tmp/repo&commit=\(sha1)&file=\(file)")) } throws: { invalidField($0) == "file" }
    }

    @Test(arguments: [
        ("heres://open?repo=/tmp/a&repo=/tmp/b", "repo"),
        ("heres://open?repo=/tmp/repo&commit=\(sha1)&commit=\(sha1)", "commit"),
        ("heres://open?repo=/tmp/repo&commit=\(sha1)&file=a.txt&file=b.txt", "file"),
        ("heres://open?repo=/tmp/repo&commit=\(sha1)&file=a.txt&lines=1&lines=2", "lines"),
        ("heres://open?repo=/tmp/repo&commit=\(sha1)&file=a.txt&lines=1&side=old&side=old", "side"),
        ("heres://open?repo=/tmp/repo&background=1&background=1", "background"),
        ("heres://open?repo=/tmp/repo&uncommitted=1&uncommitted=1", "uncommitted"),
        ("heres://open?repo=/tmp/repo&notes=\(noteSetID.uuidString)&notes=\(noteSetID.uuidString)", "notes"),
    ])
    func aDuplicatedParameterNamesIt(string: String, field: String) {
        #expect { try OpenTarget(url: link(string)) } throws: { invalidField($0) == field }
    }

    @Test(arguments: [
        ("heres://open?repo=/tmp/repo&commit=\(sha1)&lines=3", "lines"),
        ("heres://open?repo=/tmp/repo&commit=\(sha1)&file=a.txt&side=old", "side"),
        ("heres://open?repo=/tmp/repo&commit=\(sha1)&file=a.txt&lines=3&side=both", "side"),
        ("heres://open?repo=/tmp/repo&commit=\(sha1)&file=a.txt&lines=3&side=", "side"),
        ("heres://open?repo=/tmp/repo&commit=\(sha1)&file=a.txt&lines=0", "lines"),
        ("heres://open?repo=/tmp/repo&commit=\(sha1)&file=a.txt&lines=58-40", "lines"),
        ("heres://open?repo=/tmp/repo&background=0", "background"),
        ("heres://open?repo=/tmp/repo&background=true", "background"),
        ("heres://open?repo=/tmp/repo&background=", "background"),
        ("heres://open?repo=/tmp/repo&uncommitted=0", "uncommitted"),
        ("heres://open?repo=/tmp/repo&uncommitted=true", "uncommitted"),
        ("heres://open?repo=/tmp/repo&uncommitted=", "uncommitted"),
        ("heres://open?repo=/tmp/repo&uncommitted", "uncommitted"),
        ("heres://open?repo=/tmp/repo&uncommitted=1&lines=3", "lines"),
    ])
    func anInvalidLinesSideOrBackgroundNamesIt(string: String, field: String) {
        #expect { try OpenTarget(url: link(string)) } throws: { invalidField($0) == field }
    }

    @Test(arguments: ["heres://open?repo=/tmp/repo&commit=\(sha1)&uncommitted=1", "heres://open?repo=/tmp/repo&uncommitted=1&commit=\(sha1)&file=a.txt"])
    func uncommittedWithACommitNamesUncommitted(string: String) {
        #expect { try OpenTarget(url: link(string)) } throws: { invalidField($0) == "uncommitted" }
    }

    @Test(arguments: [
        "heres://open?repo=/tmp/repo&base=\(sha1)", "heres://open?repo=/tmp/repo&base=\(sha1)&file=a.txt",
        "heres://open?repo=/tmp/repo&commit=\(sha1)&base=0123456", "heres://open?repo=/tmp/repo&commit=\(sha1)&base=\(sha1.uppercased())",
        "heres://open?repo=/tmp/repo&uncommitted=1&base=HEAD", "heres://open?repo=/tmp/repo&uncommitted=1&base=",
        "heres://open?repo=/tmp/repo&commit=\(sha1)&base=\(sha1)&base=\(sha1)",
    ])
    func aBaseWithoutACommitOrUncommittedOrOtherThanOneFullHashNamesTheBase(string: String) {
        #expect { try OpenTarget(url: link(string)) } throws: { invalidField($0) == "base" }
    }

    @Test(arguments: [
        ("heres://open?repo=/tmp/repo&range=a..b", "range"),
        ("heres://open?range=a..b", "range"),
        ("heres://open?Repo=/tmp/repo", "Repo"),
    ])
    func anUnknownParameterNamesIt(string: String, field: String) {
        #expect { try OpenTarget(url: link(string)) } throws: { invalidField($0) == field }
    }

    @Test(arguments: [false, true])
    func aNoteSetsURLHasTheDocumentedFormAndReadsBack(background: Bool) throws {
        let target = try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo"), commit: nil, file: nil, notes: noteSetID, background: background)

        #expect(target.url.absoluteString == "heres://open?repo=/tmp/repo&notes=\(noteSetID.uuidString)" + (background ? "&background=1" : ""))
        #expect(try OpenTarget(url: target.url) == target)
        #expect(try OpenTarget(url: target.url).notes == noteSetID)
    }

    @Test func aTargetWithoutNotesHasNone() throws {
        #expect(try OpenTarget(url: link("heres://open?repo=/tmp/repo&commit=\(sha1)")).notes == nil)
    }

    @Test(arguments: ["commit=\(sha1)", "uncommitted=1", "commit=\(sha1)&base=\(sha256)", "uncommitted=1&base=\(sha1)", "file=a.txt", "lines=3"])
    func notesWithAPlaceAreRejectedNamingTheNotes(place: String) {
        #expect(throws: GitError.invalidRequest(field: "notes", reason: "can't be used with commit, uncommitted, base, file or lines")) {
            try OpenTarget(url: link("heres://open?repo=/tmp/repo&notes=\(noteSetID.uuidString)&\(place)"))
        }
    }

    @Test(arguments: ["", "1", "8F0C2D4E-1B2A-4C3D-9E8F", "8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5G", "../selection", "%2Fetc%2Fpasswd"])
    func aNotesParameterOtherThanAUUIDIsRejected(value: String) {
        #expect(throws: GitError.invalidRequest(field: "notes", reason: "expected a UUID")) {
            try OpenTarget(url: link("heres://open?repo=/tmp/repo&notes=\(value)"))
        }
    }

    @Test(arguments: [false, true])
    func aRepliesURLHasTheDocumentedFormAndReadsBack(background: Bool) throws {
        let target = try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo"), commit: nil, file: nil, replies: repliesID, background: background)

        #expect(target.url.absoluteString == "heres://open?repo=/tmp/repo&replies=\(repliesID.uuidString)" + (background ? "&background=1" : ""))
        #expect(try OpenTarget(url: target.url) == target)
        #expect(try OpenTarget(url: target.url).replies == repliesID)
    }

    @Test func aTargetWithoutRepliesHasNone() throws {
        #expect(try OpenTarget(url: link("heres://open?repo=/tmp/repo&notes=\(noteSetID.uuidString)")).replies == nil)
    }

    @Test(arguments: [
        "commit=\(sha1)", "uncommitted=1", "commit=\(sha1)&base=\(sha256)", "uncommitted=1&base=\(sha1)", "base=\(sha1)",
        "notes=\(noteSetID.uuidString)", "file=a.txt", "lines=3",
    ])
    func repliesWithAPlaceOrNotesAreRejectedNamingTheReplies(other: String) {
        #expect(throws: GitError.invalidRequest(field: "replies", reason: "can't be used with commit, uncommitted, base, notes, file or lines")) {
            try OpenTarget(url: link("heres://open?repo=/tmp/repo&replies=\(repliesID.uuidString)&\(other)"))
        }
    }

    @Test(arguments: ["", "3", "8F0C2D4E-1B2A-4C3D-9E8F", "../selection", "%2Fetc%2Fpasswd"])
    func aRepliesParameterOtherThanAUUIDIsRejected(value: String) {
        #expect(throws: GitError.invalidRequest(field: "replies", reason: "expected a UUID")) {
            try OpenTarget(url: link("heres://open?repo=/tmp/repo&replies=\(value)"))
        }
    }

    @Test func aDuplicatedRepliesParameterNamesIt() {
        #expect {
            try OpenTarget(url: link("heres://open?repo=/tmp/repo&replies=\(repliesID.uuidString)&replies=\(repliesID.uuidString)"))
        } throws: { invalidField($0) == "replies" }
    }

    @Test func theMemberwiseInitRejectsRepliesWithNotes() {
        #expect {
            try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo"), commit: nil, file: nil, notes: noteSetID, replies: repliesID)
        } throws: { invalidField($0) == "replies" }
    }

    @Test func theMemberwiseInitRejectsNotesWithACommit() {
        #expect {
            try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo"), commit: CommitHash(sha1), file: nil, notes: noteSetID)
        } throws: { invalidField($0) == "notes" }
    }

    @Test(arguments: [link("https://example.com/repo"), link("tmp/repo")])
    func theMemberwiseInitRejectsAFolderThatIsntAnAbsoluteFileURL(folder: URL) {
        #expect { try OpenTarget(folder: folder, commit: nil, file: nil) } throws: { invalidField($0) == "repo" }
    }

    @Test func theMemberwiseInitRejectsAnAbbreviatedCommit() {
        #expect {
            try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo"), commit: CommitHash("0123456"), file: nil)
        } throws: { invalidField($0) == "commit" }
    }

    @Test func theMemberwiseInitRejectsUncommittedWithACommit() {
        #expect {
            try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo"), commit: CommitHash(sha1), uncommitted: true, file: nil)
        } throws: { invalidField($0) == "uncommitted" }
    }

    @Test func theMemberwiseInitRejectsABaseWithoutACommitOrUncommitted() {
        #expect {
            try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo"), commit: nil, base: CommitHash(sha1), file: nil)
        } throws: { invalidField($0) == "base" }
    }

    @Test func theMemberwiseInitRejectsAnAbbreviatedBase() {
        #expect {
            try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo"), commit: CommitHash(sha1), base: CommitHash("0123456"), file: nil)
        } throws: { invalidField($0) == "base" }
    }

    @Test func theMemberwiseInitRejectsAFileWithoutACommitOrUncommitted() {
        #expect {
            try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo"), commit: nil, file: RepoPath("a.txt"))
        } throws: { invalidField($0) == "file" }
    }

    @Test func theMemberwiseInitRejectsLinesWithoutAFile() {
        #expect {
            try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo"), commit: CommitHash(sha1), file: nil, lines: LineRange(side: .new, start: 1, end: 2))
        } throws: { invalidField($0) == "lines" }
    }
}
