import Foundation
import Testing
import GitCore

private let hashA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"

private let fullParams: [String: JSONValue] = [
    "commit": .string(hashA),
    "parent": .string("empty"),
    "file": .object(["path": .string("src/b.txt"), "oldPath": .string("src/a.txt")]),
    "lines": .array([
        .object(["kind": .string(" "), "old": .number(3), "new": .number(3), "text": .string("keep")]),
        .object(["kind": .string("-"), "old": .number(4), "new": .null, "text": .string("old")]),
        .object(["kind": .string("+"), "old": .null, "new": .number(4), "text": .string("new")]),
    ]),
    "truncated": .bool(true),
    "uncommitted": .bool(false),
    "range": .bool(false),
    "note": .null,
]

private let emptyParams: [String: JSONValue] = [
    "commit": .null, "parent": .null, "file": .null, "lines": .array([]), "truncated": .bool(false), "uncommitted": .bool(false), "range": .bool(false),
    "note": .null,
]

private let uncommittedParams: [String: JSONValue] = [
    "commit": .null,
    "parent": .string(hashA),
    "file": .object(["path": .string("src/b.txt"), "oldPath": .null]),
    "lines": .array([.object(["kind": .string("+"), "old": .null, "new": .number(4), "text": .string("new")])]),
    "truncated": .bool(false),
    "uncommitted": .bool(true),
    "range": .bool(false),
    "note": .null,
]

private let hashB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

private let commitRangeParams: [String: JSONValue] = [
    "commit": .string(hashA),
    "parent": .string(hashB),
    "file": .null,
    "lines": .array([]),
    "truncated": .bool(false),
    "uncommitted": .bool(false),
    "range": .bool(true),
    "note": .null,
]

private let workingTreeRangeParams: [String: JSONValue] = [
    "commit": .null,
    "parent": .string(hashB),
    "file": .object(["path": .string("src/b.txt"), "oldPath": .null]),
    "lines": .array([.object(["kind": .string("+"), "old": .null, "new": .number(4), "text": .string("new")])]),
    "truncated": .bool(false),
    "uncommitted": .bool(true),
    "range": .bool(true),
    "note": .null,
]

private let noteObject = JSONValue.object(["number": .number(3), "count": .number(7), "text": .string("Pairs each `R` entry with its old path.")])

private let sentID = UUID(uuidString: "8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F")!
private let sentAt = Date(timeIntervalSince1970: 1_796_133_802)

private func sampleReview() throws -> Review {
    let comment = try ReviewComment(
        number: 1, anchor: NoteAnchor(commit: CommitHash(hashA), uncommitted: false, base: nil, file: RepoPath("a.txt"), lines: nil), diffLines: [],
        text: "Rename this.", reply: ReviewReply(text: "Renamed it.", addressed: true)
    )
    return try Review(id: sentID, comments: [comment], sent: SentReview(id: sentID, at: sentAt, comments: [1]))
}

private func renderedReview() throws -> Review {
    let prose = try ReviewComment(
        number: 1, anchor: NoteAnchor(commit: CommitHash(hashA), uncommitted: false, base: nil, file: RepoPath("README.md"), lines: LineRange("3", side: .old)),
        diffLines: SelectionReport(params: [
            "lines": .array([.object(["kind": .string("-"), "old": .number(3), "new": .null, "text": .string("Care for every pet")])]),
            "truncated": .bool(false),
        ]).lines,
        text: "Keep this change.", reply: nil, quote: "Care for every pet", side: .old, screenshot: "/tmp/heres/screenshots/a.png"
    )
    let page = try ReviewComment(
        number: 2, anchor: NoteAnchor(commit: nil, uncommitted: true, base: nil, file: RepoPath("index.html"), lines: LineRange("12-14", side: .new)),
        diffLines: [], text: "Make this friendlier.", reply: nil, quote: "Care for every paw", side: .new, page: "/",
        element: ReviewElement(path: "main > h1", html: "<h1>Care for every paw</h1>")
    )
    return try Review(id: sentID, comments: [prose, page], sent: SentReview(id: sentID, at: sentAt, comments: [1, 2]))
}

private func json(_ value: some Encodable) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value))
}

private func snapshot(_ text: String) throws -> SelectionSnapshot {
    try JSONDecoder().decode(SelectionSnapshot.self, from: Data(text.utf8))
}

@Suite struct SelectionSnapshotTests {
    @Test func aSnapshotRoundTrips() throws {
        let written = SelectionSnapshot(windows: [
            WindowSelection(repo: "/tmp/one", report: try SelectionReport(params: fullParams)),
            WindowSelection(repo: "/tmp/two", report: try SelectionReport(params: emptyParams)),
        ])

        #expect(try JSONDecoder().decode(SelectionSnapshot.self, from: JSONEncoder().encode(written)) == written)
    }

    @Test func aWindowObjectHoldsTheRepoBesideTheReportsFields() throws {
        let written = SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: try SelectionReport(params: fullParams))])

        var window = fullParams
        window["repo"] = .string("/tmp/one")
        #expect(try json(written) == .object(["version": .number(1), "windows": .array([.object(window)])]))
    }

    @Test func aReportWithoutACommitWritesNulls() throws {
        let written = SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: try SelectionReport(params: [
            "lines": .array([]), "truncated": .bool(false),
        ]))])

        var window = emptyParams
        window["repo"] = .string("/tmp/one")
        #expect(try json(written) == .object(["version": .number(1), "windows": .array([.object(window)])]))
    }

    @Test(arguments: [uncommittedParams, fullParams])
    func aReportOfTheUncommittedChangesOrOfACommitRoundTrips(params: [String: JSONValue]) throws {
        let written = SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: try SelectionReport(params: params))])

        #expect(try JSONDecoder().decode(SelectionSnapshot.self, from: JSONEncoder().encode(written)) == written)
    }

    @Test func aReportOfTheUncommittedChangesWritesUncommittedTrueAndANullCommit() throws {
        let written = SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: try SelectionReport(params: uncommittedParams))])

        var window = uncommittedParams
        window["repo"] = .string("/tmp/one")
        #expect(try json(written) == .object(["version": .number(1), "windows": .array([.object(window)])]))
    }

    @Test func aWindowWithoutUncommittedDecodesAsACommitsReport() throws {
        let read = try snapshot(#"{"version":1,"windows":[{"repo":"/tmp/one","commit":"\#(hashA)","parent":"empty","lines":[],"truncated":false}]}"#)

        #expect(read.windows.map(\.report.uncommitted) == [false])
    }

    @Test func uncommittedTrueWithACommitIsRejectedNamingTheField() {
        var params = uncommittedParams
        params["commit"] = .string(hashA)

        #expect(throws: GitError.invalidRequest(field: "uncommitted", reason: "can't be true with a commit")) { try SelectionReport(params: params) }
    }

    @Test(arguments: [commitRangeParams, workingTreeRangeParams])
    func aReportOfARangeReadsAndWritesRangeTrue(params: [String: JSONValue]) throws {
        let written = SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: try SelectionReport(params: params))])

        var window = params
        window["repo"] = .string("/tmp/one")
        #expect(written.windows.map(\.report.range) == [true])
        #expect(try json(written) == .object(["version": .number(1), "windows": .array([.object(window)])]))
    }

    @Test func aWindowWithoutRangeDecodesAsNotARange() throws {
        let read = try snapshot(#"{"version":1,"windows":[{"repo":"/tmp/one","commit":"\#(hashA)","parent":"empty","lines":[],"truncated":false}]}"#)

        #expect(read.windows.map(\.report.range) == [false])
    }

    @Test(arguments: [
        ["parent": JSONValue.string("empty")],
        ["parent": JSONValue.null],
        ["commit": JSONValue.null],
    ])
    func rangeTrueWithoutACommitParentOrWithoutACommitOrUncommittedIsRejectedNamingTheField(changes: [String: JSONValue]) {
        let params = commitRangeParams.merging(changes) { _, new in new }

        #expect {
            try SelectionReport(params: params)
        } throws: { error in
            guard case GitError.invalidRequest(let field, _) = error else { return false }
            return field == "range"
        }
    }

    @Test func aNonBooleanRangeIsRejectedNamingTheField() {
        var params = commitRangeParams
        params["range"] = .string("true")

        #expect(throws: GitError.invalidRequest(field: "range", reason: "expected a boolean")) { try SelectionReport(params: params) }
    }

    @Test func anEmptySnapshotIsVersion1WithoutWindows() throws {
        #expect(try json(SelectionSnapshot(windows: [])) == .object(["version": .number(1), "windows": .array([])]))
    }

    @Test func aVersion2FileIsRejected() {
        #expect(throws: DecodingError.self) { try snapshot(#"{"version":2,"windows":[]}"#) }
    }

    @Test func aFileWithAnInvalidReportIsRejected() {
        #expect(throws: DecodingError.self) {
            try snapshot(#"{"version":1,"windows":[{"repo":"/tmp/one","commit":"HEAD","lines":[],"truncated":false}]}"#)
        }
    }

    @Test func aFileWithoutARepoIsRejected() {
        #expect(throws: DecodingError.self) { try snapshot(#"{"version":1,"windows":[{"commit":null,"lines":[],"truncated":false}]}"#) }
    }

    @Test func aWindowWithACommonDirAndASendRoundTrips() throws {
        let report = try SelectionReport(params: fullParams)
        let written = SelectionSnapshot(windows: [
            WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: report, sent: SentSelection(id: sentID, at: sentAt, report: report)),
        ])

        #expect(try JSONDecoder().decode(SelectionSnapshot.self, from: JSONEncoder().encode(written)) == written)
    }

    @Test func aSendCodesAsOneObjectWithItsIDTimeAndTheReportsFields() throws {
        let sent = SentSelection(id: sentID, at: sentAt, report: try SelectionReport(params: fullParams))

        var object = fullParams
        object["id"] = .string("8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F")
        object["at"] = .string("2026-12-01T14:03:22Z")
        #expect(try json(sent) == .object(object))
    }

    @Test func aWindowWritesItsCommonDirAndSendBesideTheReportsFields() throws {
        let report = try SelectionReport(params: emptyParams)
        let window = WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: report, sent: SentSelection(id: sentID, at: sentAt, report: report))

        var object = emptyParams
        object["repo"] = .string("/tmp/one")
        object["commonDir"] = .string("/tmp/one/.git")
        object["sent"] = try json(window.sent)
        #expect(try json(window) == .object(object))
    }

    @Test func aFileWithoutACommonDirOrSendDecodesThemAsNil() throws {
        let read = try snapshot(#"{"version":1,"windows":[{"repo":"/tmp/one","commit":null,"lines":[],"truncated":false}]}"#)

        #expect(read.windows.map(\.commonDir) == [nil])
        #expect(read.windows.map(\.sent) == [nil])
    }

    @Test(arguments: [
        #""id":"8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F","at":"2026-12-01 14:03:22""#,
        #""id":"8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F","at":1796133802"#,
        #""id":"not-a-uuid","at":"2026-12-01T14:03:22Z""#,
        #""at":"2026-12-01T14:03:22Z""#,
    ])
    func aSendWithAnInvalidIDOrTimeIsRejected(fields: String) {
        let window = #"{"repo":"/tmp/one","commit":null,"lines":[],"truncated":false,"sent":{\#(fields),"commit":null,"lines":[],"truncated":false}}"#

        #expect(throws: DecodingError.self) { try snapshot(#"{"version":1,"windows":[\#(window)]}"#) }
    }

    @Test func aSendWithAnInvalidReportIsRejected() {
        let sent = #"{"id":"8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F","at":"2026-12-01T14:03:22Z","commit":"HEAD","lines":[],"truncated":false}"#
        let window = #"{"repo":"/tmp/one","commit":null,"lines":[],"truncated":false,"sent":\#(sent)}"#

        #expect(throws: DecodingError.self) { try snapshot(#"{"version":1,"windows":[\#(window)]}"#) }
    }

    @Test func thePrintedFormDropsTheCommonDirAndSendAndKeepsTheRest() throws {
        let one = try SelectionReport(params: fullParams), two = try SelectionReport(params: emptyParams)
        let stored = SelectionSnapshot(windows: [
            WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: one, sent: SentSelection(id: sentID, at: sentAt, report: two)),
            WindowSelection(repo: "/tmp/two", commonDir: "/tmp/common.git", report: two),
        ])

        #expect(stored.printed == SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: one), WindowSelection(repo: "/tmp/two", report: two)]))
    }

    @Test func thePrintedFormKeepsUncommitted() throws {
        let report = try SelectionReport(params: uncommittedParams)
        let stored = SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: report)])

        #expect(stored.printed.windows.map(\.report.uncommitted) == [true])
    }

    @Test(arguments: [fullParams, uncommittedParams, workingTreeRangeParams])
    func aReportWithANoteRoundTripsAndWritesIt(params: [String: JSONValue]) throws {
        let params = params.merging(["note": noteObject]) { _, new in new }
        let written = SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: try SelectionReport(params: params))])

        var window = params
        window["repo"] = .string("/tmp/one")
        #expect(try json(written) == .object(["version": .number(1), "windows": .array([.object(window)])]))
        #expect(try JSONDecoder().decode(SelectionSnapshot.self, from: JSONEncoder().encode(written)) == written)
    }

    @Test func aReportsNoteHoldsItsNumberCountAndText() throws {
        let note = try SelectionReport(params: fullParams.merging(["note": noteObject]) { _, new in new }).note

        #expect(note?.number == 3)
        #expect(note?.count == 7)
        #expect(note?.text == "Pairs each `R` entry with its old path.")
    }

    @Test func aWindowWithoutANoteDecodesItAsNil() throws {
        let read = try snapshot(#"{"version":1,"windows":[{"repo":"/tmp/one","commit":"\#(hashA)","parent":"empty","lines":[],"truncated":false}]}"#)

        #expect(read.windows.map(\.report.note) == [nil])
    }

    @Test(arguments: [
        (["number": JSONValue.number(0), "count": .number(7), "text": .string("x")], "note.number", "expected 1 to 7"),
        (["number": .number(8), "count": .number(7), "text": .string("x")], "note.number", "expected 1 to 7"),
        (["number": .number(1.5), "count": .number(7), "text": .string("x")], "note.number", "expected a whole number"),
        (["number": .number(1), "count": .number(101), "text": .string("x")], "note.count", "expected 1 to 100"),
        (["number": .number(1), "count": .number(0), "text": .string("x")], "note.count", "expected 1 to 100"),
        (["number": .number(1), "count": .number(7), "text": .string("")], "note.text", "expected 1 to 2000 UTF-16 code units"),
        (
            ["number": .number(1), "count": .number(7), "text": .string(String(repeating: "a", count: 1_999) + "😀")], "note.text",
            "expected 1 to 2000 UTF-16 code units"
        ),
        (["number": .number(1), "count": .number(7)], "note.text", "is missing"),
    ])
    func anInvalidNoteIsRejectedNamingTheField(note: [String: JSONValue], field: String, reason: String) {
        let params = fullParams.merging(["note": .object(note)]) { _, new in new }

        #expect(throws: GitError.invalidRequest(field: field, reason: reason)) { try SelectionReport(params: params) }
    }

    @Test func aNoteWithoutACommitOrUncommittedIsRejected() {
        let params = emptyParams.merging(["note": noteObject]) { _, new in new }

        #expect(throws: GitError.invalidRequest(field: "note", reason: "needs a commit, or uncommitted true")) { try SelectionReport(params: params) }
    }

    @Test func aNoteThatIsntAnObjectIsRejected() {
        let params = fullParams.merging(["note": .string("3 of 7")]) { _, new in new }

        #expect(throws: GitError.invalidRequest(field: "note", reason: "expected an object")) { try SelectionReport(params: params) }
    }

    @Test func aWindowWithAReviewRoundTrips() throws {
        let report = try SelectionReport(params: fullParams)
        let written = SelectionSnapshot(windows: [
            WindowSelection(
                repo: "/tmp/one", commonDir: "/tmp/one/.git", report: report, sent: SentSelection(id: sentID, at: sentAt, report: report),
                review: try sampleReview()
            ),
        ])

        #expect(try JSONDecoder().decode(SelectionSnapshot.self, from: JSONEncoder().encode(written)) == written)
    }

    @Test func aWindowWithAReviewOfAProseAndAPageCommentRoundTrips() throws {
        let written = SelectionSnapshot(windows: [
            WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: try SelectionReport(params: emptyParams), review: try renderedReview()),
        ])

        #expect(try JSONDecoder().decode(SelectionSnapshot.self, from: JSONEncoder().encode(written)) == written)
    }

    @Test func aWindowWritesItsReviewBesideTheReportsFields() throws {
        let window = WindowSelection(repo: "/tmp/one", report: try SelectionReport(params: emptyParams), review: try sampleReview())

        var object = emptyParams
        object["repo"] = .string("/tmp/one")
        object["review"] = try json(sampleReview())
        #expect(try json(window) == .object(object))
    }

    @Test func aFileWithoutAReviewDecodesItAsNil() throws {
        let read = try snapshot(#"{"version":1,"windows":[{"repo":"/tmp/one","commit":null,"lines":[],"truncated":false}]}"#)

        #expect(read.windows.map(\.review) == [nil])
    }

    @Test func aFileWithAnInvalidReviewIsRejected() {
        let window = #"{"repo":"/tmp/one","commit":null,"lines":[],"truncated":false,"review":{"id":"\#(sentID.uuidString)","comments":[]}}"#

        #expect(throws: DecodingError.self) { try snapshot(#"{"version":1,"windows":[\#(window)]}"#) }
    }

    @Test func thePrintedFormDropsTheReview() throws {
        let report = try SelectionReport(params: fullParams)
        let stored = SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: report, review: try sampleReview())])

        #expect(stored.printed == SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: report)]))
    }

    @Test func theEmptyReportHasNoCommitParentFileOrLines() throws {
        var window = emptyParams
        window["repo"] = .string("/tmp/one")

        #expect(try json(WindowSelection(repo: "/tmp/one", report: .empty)) == .object(window))
    }

    @Test func theDeliveredFolderIsBesideTheStateFile() {
        let folder = SelectionSnapshot.deliveredFolder(besides: URL(fileURLWithPath: "/tmp/heres/selection.json"))

        #expect(folder == URL(fileURLWithPath: "/tmp/heres/delivered", isDirectory: true))
    }
}

private func report(_ texts: [String], truncated: Bool = false) throws -> SelectionReport {
    let lines = texts.enumerated().map { index, text in
        JSONValue.object(["kind": .string("+"), "old": .null, "new": .number(Double(index + 1)), "text": .string(text)])
    }
    return try SelectionReport(params: ["commit": .string(hashA), "parent": .string("empty"), "lines": .array(lines), "truncated": .bool(truncated)])
}

private func texts(_ prefix: String, count: Int) -> [String] {
    (1...count).map { "\(prefix) line \($0) – café 👍🏽" }
}

@Suite struct BudgetedSelectionTests {
    @Test func aPrefixWithFewerLinesKeepsTheFirstOnesAndIsTruncated() throws {
        #expect(try report(["a", "b", "c"]).prefix(lines: 2) == report(["a", "b"], truncated: true))
        #expect(try report(["a", "b", "c"]).prefix(lines: 0) == report([], truncated: true))
    }

    @Test(arguments: [3, 10])
    func aPrefixWithAtLeastAsManyLinesLeavesTheReportUnchanged(count: Int) throws {
        #expect(try report(["a", "b", "c"]).prefix(lines: count) == report(["a", "b", "c"]))
    }

    @Test func aPrefixKeepsRange() throws {
        let lines = (1...3).map { JSONValue.object(["kind": .string("+"), "old": .null, "new": .number(Double($0)), "text": .string("new")]) }
        let params = workingTreeRangeParams.merging(["lines": .array(lines)]) { _, new in new }

        #expect(try SelectionReport(params: params).prefix(lines: 1).range)
    }

    @Test func aPrefixKeepsTheNote() throws {
        let lines = (1...3).map { JSONValue.object(["kind": .string("+"), "old": .null, "new": .number(Double($0)), "text": .string("new")]) }
        let params = fullParams.merging(["lines": .array(lines), "note": noteObject]) { _, new in new }
        let report = try SelectionReport(params: params)

        #expect(report.prefix(lines: 1).note == report.note)
        #expect(report.note != nil)
    }

    @Test func overItsLimitAReportKeepsItsNoteAndLosesLines() throws {
        let params = fullParams.merging(["note": noteObject]) { _, new in new }
        let stored = SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: try SelectionReport(params: params))])

        let result = try snapshot(stored.json(within: 10))

        #expect(result.windows.map(\.report.lines.count) == [0])
        #expect(result.windows.map(\.report.note) == stored.windows.map(\.report.note))
    }

    @Test func overItsLimitAWindowKeepsItsReviewAndLosesLines() throws {
        let first = try report(texts("first", count: 20)), review = try sampleReview()
        let stored = SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: first, review: review)])

        let result = try snapshot(stored.json(within: 10))

        #expect(result == SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: first.prefix(lines: 0), review: review)]))
    }

    @Test func underItsLimitTheJSONIsTheWholeCompactEncoding() throws {
        let stored = SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: try SelectionReport(params: fullParams))])

        #expect(try stored.json(within: 10_000) == #"{"version":1,"windows":[{"commit":"\#(hashA)","file":{"oldPath":"src/a.txt","path":"src/b.txt"},"#
            + #""lines":[{"kind":" ","new":3,"old":3,"text":"keep"},{"kind":"-","new":null,"old":4,"text":"old"},"#
            + #"{"kind":"+","new":4,"old":null,"text":"new"}],"note":null,"parent":"empty","range":false,"repo":"/tmp/one","truncated":true,"#
            + #""uncommitted":false}]}"#)
    }

    @Test func overItsLimitAReportOfTheUncommittedChangesKeepsUncommitted() throws {
        let stored = SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: try SelectionReport(params: uncommittedParams))])

        let result = try snapshot(stored.json(within: 10))

        #expect(result.windows.map(\.report.lines.count) == [0])
        #expect(result.windows.map(\.report.uncommitted) == [true])
    }

    @Test func overItsLimitTheLastWindowLosesLinesFirstAndKeepsTheRestInOrder() throws {
        let first = try report(texts("first", count: 20)), last = try report(texts("last", count: 20))
        let stored = SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: first), WindowSelection(repo: "/tmp/two", report: last)])
        let limit = try stored.json(within: .max).utf16.count - 100

        let result = try stored.json(within: limit)

        #expect(result.utf16.count <= limit)
        let kept = try snapshot(result).windows[1].report.lines.count
        #expect(kept < 20)
        #expect(try snapshot(result) == SelectionSnapshot(windows: [
            WindowSelection(repo: "/tmp/one", report: first), WindowSelection(repo: "/tmp/two", report: last.prefix(lines: kept)),
        ]))
        let oneMore = SelectionSnapshot(windows: [
            WindowSelection(repo: "/tmp/one", report: first), WindowSelection(repo: "/tmp/two", report: last.prefix(lines: kept + 1)),
        ])
        #expect(try oneMore.json(within: .max).utf16.count > limit)
    }

    @Test func overItsLimitByMoreThanTheLastWindowsLinesTheFirstWindowLosesLinesToo() throws {
        let first = try report(texts("first", count: 20)), last = try report(texts("last", count: 20))
        let stored = SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: first), WindowSelection(repo: "/tmp/two", report: last)])
        let limit = try stored.json(within: .max).utf16.count - 2_000

        let result = try stored.json(within: limit)

        #expect(result.utf16.count <= limit)
        let kept = try snapshot(result).windows[0].report.lines.count
        #expect(kept < 20)
        #expect(try snapshot(result) == SelectionSnapshot(windows: [
            WindowSelection(repo: "/tmp/one", report: first.prefix(lines: kept)), WindowSelection(repo: "/tmp/two", report: last.prefix(lines: 0)),
        ]))
        let oneMore = SelectionSnapshot(windows: [
            WindowSelection(repo: "/tmp/one", report: first.prefix(lines: kept + 1)), WindowSelection(repo: "/tmp/two", report: last.prefix(lines: 0)),
        ])
        #expect(try oneMore.json(within: .max).utf16.count > limit)
    }

    @Test func aSnapshotOverItsLimitWithNoLinesLeftIsReturnedWithEveryLineDropped() throws {
        let stored = SelectionSnapshot(windows: [
            WindowSelection(repo: "/tmp/one", report: try report(texts("first", count: 3))),
            WindowSelection(repo: "/tmp/two", report: try report([])),
            WindowSelection(repo: "/tmp/three", report: try report(texts("last", count: 3), truncated: true)),
        ])

        let result = try snapshot(stored.json(within: 10))

        #expect(result == SelectionSnapshot(windows: [
            WindowSelection(repo: "/tmp/one", report: try report([], truncated: true)),
            WindowSelection(repo: "/tmp/two", report: try report([])),
            WindowSelection(repo: "/tmp/three", report: try report([], truncated: true)),
        ]))
    }
}
