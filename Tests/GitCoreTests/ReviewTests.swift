import Foundation
import Testing
import GitCore

private let hashA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
private let hashB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
private let reviewID = UUID(uuidString: "8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F")!
private let sendID = UUID(uuidString: "1C2D3E4F-5A6B-4C7D-8E9F-A0B1C2D3E4F5")!
private let sentAt = Date(timeIntervalSince1970: 1_796_133_802)
private let onFile = AnchorPlace(commit: hashA, file: "a.txt")

private func diffLines(_ count: Int) throws -> [SelectionReport.Line] {
    let items = (0..<count).map { index in
        JSONValue.object(["kind": .string("+"), "old": .null, "new": .number(Double(index + 1)), "text": .string("line \(index + 1)")])
    }
    var lines: [SelectionReport.Line] = []
    for start in stride(from: 0, to: count, by: 400) {
        let chunk = Array(items[start..<min(start + 400, count)])
        lines += try SelectionReport(params: ["lines": .array(chunk), "truncated": .bool(false)]).lines
    }
    return lines
}

private func comment(
    _ number: Int = 1, place: AnchorPlace = onFile, diffLines: [SelectionReport.Line] = [], text: String = "Rename this.", reply: ReviewReply? = nil
) throws -> ReviewComment {
    try ReviewComment(number: number, anchor: place.anchor(), diffLines: diffLines, text: text, reply: reply)
}

private let screenshotPath = "/Users/me/Library/Application Support/Heres/screenshots/1C0F2D4E-5A6B-4C7D-8E9F-A0B1C2D3E4F5.png"
private let pinned = try! ReviewElement(path: "main > h1", html: #"<h1 class="title">Care for every paw…"#)

private func rendered(
    place: AnchorPlace = onFile, diffLines: [SelectionReport.Line] = [], quote: String? = "Care for every paw", side: LineRange.Side? = .new,
    page: String? = nil, element: ReviewElement? = nil, screenshot: String? = nil
) throws -> ReviewComment {
    try ReviewComment(
        number: 1, anchor: place.anchor(), diffLines: diffLines, text: "Make this friendlier.", reply: nil, quote: quote, side: side, page: page,
        element: element, screenshot: screenshot
    )
}

private func comments(_ count: Int) throws -> [ReviewComment] {
    try (0..<count).map { index in try comment(index + 1) }
}

private func reply(_ comment: Int, _ text: String = "Done.") throws -> ReviewReplies.Reply {
    ReviewReplies.Reply(comment: comment, reply: try ReviewReply(text: text, addressed: true))
}

@Suite struct ReviewLimitsTests {
    @Test func aReplyOf2000UTF16CodeUnitsIsAccepted() throws {
        let text = String(repeating: "a", count: 1_998) + "😀"

        #expect(try ReviewReply(text: text, addressed: false).text == text)
    }

    @Test(arguments: [
        (String(repeating: "a", count: 1_999) + "😀", "is longer than 2000 UTF-16 code units"),
        ("", "is blank"),
        (" \n", "is blank"),
    ])
    func aReplyThatIsLongOrBlankIsRejected(text: String, reason: String) {
        #expect(throws: GitError.invalidRequest(field: "text", reason: reason)) { try ReviewReply(text: text, addressed: true) }
    }

    @Test func aCommentNumbered1IsAccepted() throws {
        #expect(try comment(1).number == 1)
    }

    @Test(arguments: [0, -1])
    func aCommentNumberedBelow1IsRejected(number: Int) {
        #expect(throws: GitError.invalidRequest(field: "number", reason: "expected 1 or more")) { try comment(number) }
    }

    @Test(arguments: [AnchorPlace(commit: hashA), AnchorPlace(commit: nil, uncommitted: true, base: hashB)])
    func aCommentWithoutAFileIsRejected(place: AnchorPlace) {
        #expect(throws: GitError.invalidRequest(field: "file", reason: "is required for a comment")) { try comment(place: place) }
    }

    @Test(arguments: [1, 400])
    func aCommentOnLinesQuotingOneTo400LinesIsAccepted(count: Int) throws {
        let quoted = try diffLines(count)

        #expect(try comment(place: AnchorPlace(commit: hashA, file: "a.txt", lines: "1-\(count)"), diffLines: quoted).diffLines == quoted)
    }

    @Test func aCommentOnLinesQuotingNoLinesIsRejected() {
        #expect(throws: GitError.invalidRequest(field: "diffLines", reason: "is required with lines")) {
            try comment(place: AnchorPlace(commit: hashA, file: "a.txt", lines: "3"))
        }
    }

    @Test func aCommentQuoting401LinesIsRejected() throws {
        let quoted = try diffLines(401)

        #expect(throws: GitError.invalidRequest(field: "diffLines", reason: "has more than 400 lines")) {
            try comment(place: AnchorPlace(commit: hashA, file: "a.txt", lines: "1-401"), diffLines: quoted)
        }
    }

    @Test func aCommentOnAFileQuotingLinesIsRejected() throws {
        let quoted = try diffLines(1)

        #expect(throws: GitError.invalidRequest(field: "diffLines", reason: "requires lines")) { try comment(diffLines: quoted) }
    }

    @Test(arguments: [("", "is blank"), (String(repeating: "a", count: 2_001), "is longer than 2000 UTF-16 code units")])
    func aCommentWhoseTextIsBlankOrLongIsRejected(text: String, reason: String) {
        #expect(throws: GitError.invalidRequest(field: "text", reason: reason)) { try comment(text: text) }
    }

    @Test func aSendWithoutCommentsIsRejected() {
        #expect(throws: GitError.invalidRequest(field: "comments", reason: "expected at least one comment number")) {
            try SentReview(id: sendID, at: sentAt, comments: [])
        }
    }

    @Test func aSendRepeatingACommentIsRejected() {
        #expect(throws: GitError.invalidRequest(field: "comments", reason: "repeats comment 2")) {
            try SentReview(id: sendID, at: sentAt, comments: [1, 2, 3, 2])
        }
    }

    @Test(arguments: [1, 100])
    func aReviewOfOneTo100CommentsIsAccepted(count: Int) throws {
        #expect(try Review(id: reviewID, comments: comments(count), sent: nil).comments.count == count)
    }

    @Test func aReviewWithoutCommentsIsRejected() {
        #expect(throws: GitError.invalidRequest(field: "comments", reason: "expected at least one comment")) {
            try Review(id: reviewID, comments: [], sent: nil)
        }
    }

    @Test func aReviewOf101CommentsIsRejected() throws {
        let many = try comments(101)

        #expect(throws: GitError.invalidRequest(field: "comments", reason: "has more than 100 comments")) {
            try Review(id: reviewID, comments: many, sent: nil)
        }
    }

    @Test(arguments: [[2], [1, 3], [1, 2, 2], [2, 1]])
    func aReviewWhoseCommentsArentNumbered1ToNInOrderIsRejectedNamingTheFirstOutOfPlace(numbers: [Int]) throws {
        let listed = try numbers.map { number in try comment(number) }
        let index = numbers.indices.first { numbers[$0] != $0 + 1 }!

        #expect(throws: GitError.invalidRequest(field: "comments[\(index)].number", reason: "expected \(index + 1)")) {
            try Review(id: reviewID, comments: listed, sent: nil)
        }
    }

    @Test func aReviewWhoseSendNamesACommentItLacksIsRejected() throws {
        let listed = try comments(2), sent = try SentReview(id: sendID, at: sentAt, comments: [2, 3])

        #expect(throws: GitError.invalidRequest(field: "sent.comments", reason: "names comment 3, which the review doesn't have")) {
            try Review(id: reviewID, comments: listed, sent: sent)
        }
    }

    @Test(arguments: [1, 100])
    func repliesToOneTo100CommentsAreAccepted(count: Int) throws {
        #expect(try ReviewReplies(review: reviewID, replies: (1...count).map { try reply($0) }).replies.count == count)
    }

    @Test func noRepliesAreRejected() {
        #expect(throws: GitError.invalidRequest(field: "replies", reason: "expected at least one reply")) {
            try ReviewReplies(review: reviewID, replies: [])
        }
    }

    @Test func repliesTo101CommentsAreRejected() throws {
        let many = try (1...101).map { try reply($0) }

        #expect(throws: GitError.invalidRequest(field: "replies", reason: "has more than 100 replies")) {
            try ReviewReplies(review: reviewID, replies: many)
        }
    }

    @Test func aReplyToCommentZeroIsRejectedNamingIt() throws {
        let replies = [try reply(1), try reply(0)]

        #expect(throws: GitError.invalidRequest(field: "replies[1].comment", reason: "expected 1 or more")) {
            try ReviewReplies(review: reviewID, replies: replies)
        }
    }

    @Test func aSecondReplyToTheSameCommentIsRejectedNamingIt() throws {
        let replies = [try reply(3), try reply(1), try reply(3)]

        #expect(throws: GitError.invalidRequest(field: "replies[2].comment", reason: "repeats comment 3")) {
            try ReviewReplies(review: reviewID, replies: replies)
        }
    }
}

@Suite struct RenderedCommentLimitsTests {
    @Test(arguments: ["a", String(repeating: "a", count: 998) + "😀"])
    func aQuoteOf1To1000UTF16CodeUnitsIsAccepted(quote: String) throws {
        #expect(try rendered(quote: quote).quote == quote)
    }

    @Test(arguments: [("", "is blank"), (" \n", "is blank"), (String(repeating: "a", count: 999) + "😀", "is longer than 1000 UTF-16 code units")])
    func aQuoteThatIsBlankOrLongIsRejected(quote: String, reason: String) {
        #expect(throws: GitError.invalidRequest(field: "quote", reason: reason)) { try rendered(quote: quote) }
    }

    @Test func anElementsPathAndHTMLOf500UTF16CodeUnitsAreAccepted() throws {
        let path = String(repeating: "p", count: 500), html = String(repeating: "h", count: 498) + "😀"

        #expect(try ReviewElement(path: path, html: html) == ReviewElement(path: path, html: html))
    }

    @Test(arguments: [
        ("path", "", "is blank"), ("path", " ", "is blank"), ("path", String(repeating: "p", count: 501), "is longer than 500 UTF-16 code units"),
        ("html", "", "is blank"), ("html", "\n", "is blank"), ("html", String(repeating: "h", count: 499) + "😀", "is longer than 500 UTF-16 code units"),
    ])
    func anElementFieldThatIsBlankOrLongIsRejectedNamingIt(field: String, value: String, reason: String) {
        #expect(throws: GitError.invalidRequest(field: field, reason: reason)) {
            try ReviewElement(path: field == "path" ? value : "main > h1", html: field == "html" ? value : "<h1>")
        }
    }

    @Test func aScreenshotPathOf1024CharactersIsAccepted() throws {
        let path = "/" + String(repeating: "s", count: 1_019) + ".png"

        #expect(try rendered(screenshot: path).screenshot == path)
    }

    @Test(arguments: [
        ("screenshots/a.png", "expected an absolute path"), ("/tmp/a.jpg", "expected a path ending in .png"), ("/tmp/png", "expected a path ending in .png"),
        ("/" + String(repeating: "s", count: 1_020) + ".png", "is longer than 1024 characters"),
    ])
    func aScreenshotPathThatIsRelativeNotAPNGOrLongIsRejected(path: String, reason: String) {
        #expect(throws: GitError.invalidRequest(field: "screenshot", reason: reason)) { try rendered(screenshot: path) }
    }

    @Test(arguments: ["/", "/" + String(repeating: "p", count: 4_095), "/about/?tab=team"])
    func aPageStartingWithASlashOfUpTo4096CharactersIsAccepted(page: String) throws {
        #expect(try rendered(page: page).page == page)
    }

    @Test(arguments: [("about.html", "expected an address starting with /"), ("/" + String(repeating: "p", count: 4_096), "is longer than 4096 characters")])
    func aPageNotStartingWithASlashOrLongIsRejected(page: String, reason: String) {
        #expect(throws: GitError.invalidRequest(field: "page", reason: reason)) { try rendered(page: page) }
    }

    @Test(arguments: [
        ("Care for every paw", nil, nil), (nil, "/", nil), (nil, "/", pinned),
    ] as [(String?, String?, ReviewElement?)])
    func aQuoteElementOrPageWithoutASideIsRejected(quote: String?, page: String?, element: ReviewElement?) {
        #expect(throws: GitError.invalidRequest(field: "side", reason: "is required with a quote, an element or a page")) {
            try rendered(quote: quote, side: nil, page: page, element: element)
        }
    }

    @Test func aSideWithoutAQuoteElementOrPageIsRejected() {
        #expect(throws: GitError.invalidRequest(field: "side", reason: "requires a quote, an element or a page")) {
            try rendered(quote: nil, side: .old)
        }
    }

    @Test func aSideDifferingFromItsLinesSideIsRejected() throws {
        let quoted = try diffLines(1)

        #expect(throws: GitError.invalidRequest(field: "side", reason: "differs from the side of lines")) {
            try rendered(place: AnchorPlace(commit: hashA, file: "a.txt", lines: "1"), diffLines: quoted, side: .old)
        }
    }

    @Test func aSideEqualToItsLinesSideIsAccepted() throws {
        let quoted = try diffLines(1)

        #expect(try rendered(place: AnchorPlace(commit: hashA, file: "a.txt", lines: "1", side: .old), diffLines: quoted, side: .old).side == .old)
    }

    @Test func anElementWithoutAPageIsRejected() {
        #expect(throws: GitError.invalidRequest(field: "element", reason: "requires a page")) { try rendered(element: pinned) }
    }

    @Test func aPageCommentOnLinesWithoutDiffLinesIsAccepted() throws {
        let comment = try rendered(place: AnchorPlace(commit: hashA, file: "index.html", lines: "12-14"), page: "/", element: pinned)

        #expect(comment.anchor.lines?.text == "12-14")
        #expect(comment.diffLines.isEmpty)
    }

    @Test func aProseCommentOnLinesWithoutDiffLinesIsRejected() {
        #expect(throws: GitError.invalidRequest(field: "diffLines", reason: "is required with lines")) {
            try rendered(place: AnchorPlace(commit: hashA, file: "README.md", lines: "3"))
        }
    }
}

private func json(_ value: some Encodable) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value))
}

private func decodingMessage<T: Decodable>(_ type: T.Type, _ text: String) -> String? {
    do {
        _ = try JSONDecoder().decode(type, from: Data(text.utf8))
        return nil
    } catch DecodingError.dataCorrupted(let context) {
        return context.debugDescription
    } catch {
        return "\(error)"
    }
}

private let reviewPlaces = [
    AnchorPlace(commit: hashA, file: "src/a.js"),
    AnchorPlace(commit: hashA, file: "src/a.js", lines: "1-2"),
    AnchorPlace(commit: nil, uncommitted: true, file: "web/js/main.js"),
    AnchorPlace(commit: nil, uncommitted: true, file: "web/js/main.js", lines: "1-2", side: .old),
    AnchorPlace(commit: hashA, base: hashB, file: "README.md", lines: "1-2"),
    AnchorPlace(commit: nil, uncommitted: true, base: hashB, file: "a.txt"),
]

private func sampleReview() throws -> Review {
    let listed = try reviewPlaces.enumerated().map { index, place in
        try comment(
            index + 1, place: place, diffLines: place.lines == nil ? [] : diffLines(2), text: "Comment \(index + 1): `code`, **bold**\n- item",
            reply: index.isMultiple(of: 2) ? ReviewReply(text: "Reply \(index + 1).", addressed: index.isMultiple(of: 4)) : nil
        )
    }
    return try Review(id: reviewID, comments: listed, sent: SentReview(id: sendID, at: sentAt, comments: [5, 6]))
}

private let validComment = #"{"number":1,"commit":"\#(hashA)","file":"a.txt","text":"x"}"#
private let validReview = #"{"id":"\#(reviewID.uuidString)","comments":[\#(validComment)]}"#

private func reviewWith(comment: String) -> String {
    #"{"id":"\#(reviewID.uuidString)","comments":[\#(comment)]}"#
}

private func reviewWith(sent: String) -> String {
    #"{"id":"\#(reviewID.uuidString)","comments":[\#(validComment)],"sent":\#(sent)}"#
}

@Suite struct ReviewCodingTests {
    @Test func aReviewWithEachKindOfPlaceLinesRepliesAndASendRoundTrips() throws {
        let review = try sampleReview()

        #expect(try JSONDecoder().decode(Review.self, from: JSONEncoder().encode(review)) == review)
    }

    @Test func aReviewWithoutASendRoundTrips() throws {
        let review = try Review(id: reviewID, comments: comments(3), sent: nil)

        #expect(try JSONDecoder().decode(Review.self, from: JSONEncoder().encode(review)) == review)
    }

    @Test func aReviewCodesItsCommentsPlacesLinesRepliesAndSendLeavingOutAbsentFields() throws {
        let quoted = try SelectionReport(params: [
            "lines": .array([
                .object(["kind": .string(" "), "old": .number(3), "new": .number(3), "text": .string("keep")]),
                .object(["kind": .string("+"), "old": .null, "new": .number(4), "text": .string("new")]),
            ]),
            "truncated": .bool(false),
        ]).lines
        let review = try Review(id: reviewID, comments: [
            comment(
                1, place: AnchorPlace(commit: hashA, file: "src/a.txt", lines: "3-4"), diffLines: quoted, text: "Rename this.",
                reply: ReviewReply(text: "Renamed it.", addressed: true)
            ),
            comment(2, place: AnchorPlace(commit: nil, uncommitted: true, base: hashB, file: "b.txt"), text: "Why?"),
        ], sent: SentReview(id: sendID, at: sentAt, comments: [1, 2]))

        #expect(try json(review) == .object([
            "id": .string("8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F"),
            "comments": .array([
                .object([
                    "number": .number(1), "commit": .string(hashA), "file": .string("src/a.txt"),
                    "lines": .object(["side": .string("new"), "start": .number(3), "end": .number(4)]),
                    "diffLines": .array([
                        .object(["kind": .string(" "), "old": .number(3), "new": .number(3), "text": .string("keep")]),
                        .object(["kind": .string("+"), "old": .null, "new": .number(4), "text": .string("new")]),
                    ]),
                    "text": .string("Rename this."), "reply": .object(["text": .string("Renamed it."), "addressed": .bool(true)]),
                ]),
                .object([
                    "number": .number(2), "uncommitted": .bool(true), "base": .string(hashB), "file": .string("b.txt"), "text": .string("Why?"),
                ]),
            ]),
            "sent": .object([
                "id": .string("1C2D3E4F-5A6B-4C7D-8E9F-A0B1C2D3E4F5"), "at": .string("2026-12-01T14:03:22Z"), "comments": .array([.number(1), .number(2)]),
            ]),
        ]))
    }

    @Test(arguments: reviewPlaces)
    func aCommentsPlaceKeysAreTheNavigationKeysOfATargetWithTheSameFields(place: AnchorPlace) throws {
        let quoted = place.lines == nil ? [] : try diffLines(2)
        guard case .object(var coded) = try json(comment(place: place, diffLines: quoted)),
              case .success(let navigation) = BridgeReply.navigation(try place.target())
        else {
            Issue.record("expected a coded comment and a navigation")
            return
        }

        coded["number"] = nil
        coded["diffLines"] = nil
        coded["text"] = nil
        #expect(coded == navigation)
    }

    @Test func aDecodedCommentQuotesItsLines() throws {
        let text = reviewWith(comment: #"{"number":1,"commit":"\#(hashA)","file":"a.txt","lines":{"side":"old","start":4,"end":4},"#
            + #""diffLines":[{"kind":"-","old":4,"new":null,"text":"gone"}],"text":"x"}"#)

        let quoted = try JSONDecoder().decode(Review.self, from: Data(text.utf8)).comments[0].diffLines

        #expect(quoted.map(\.kind) == [.removed])
        #expect(quoted.map(\.old) == [4])
        #expect(quoted.map(\.new) == [nil])
        #expect(quoted.map(\.text) == ["gone"])
    }

    @Test(arguments: [
        (#"{"id":"\#(reviewID.uuidString)","comments":[\#(validComment)],"author":"me"}"#, "Invalid author: isn't a field Heres knows."),
        (
            reviewWith(comment: #"{"number":1,"commit":"\#(hashA)","file":"a.txt","text":"x","colour":"red"}"#),
            "Invalid comments[0].colour: isn't a field Heres knows."
        ),
        (
            reviewWith(comment: #"{"number":1,"commit":"\#(hashA)","file":"a.txt","lines":{"side":"new","start":1,"end":1,"width":3},"#
                + #""diffLines":[{"kind":"+","old":null,"new":1,"text":"x"}],"text":"x"}"#),
            "Invalid comments[0].lines.width: isn't a field Heres knows."
        ),
        (
            reviewWith(comment: #"{"number":1,"commit":"\#(hashA)","file":"a.txt","lines":{"side":"new","start":1,"end":1},"#
                + #""diffLines":[{"kind":"+","old":null,"new":1,"text":"x","hunk":2}],"text":"x"}"#),
            "Invalid comments[0].diffLines[0].hunk: isn't a field Heres knows."
        ),
        (
            reviewWith(comment: #"{"number":1,"commit":"\#(hashA)","file":"a.txt","text":"x","reply":{"text":"y","addressed":true,"by":"me"}}"#),
            "Invalid comments[0].reply.by: isn't a field Heres knows."
        ),
        (
            reviewWith(sent: #"{"id":"\#(sendID.uuidString)","at":"2026-12-01T14:03:22Z","comments":[1],"by":"me"}"#),
            "Invalid sent.by: isn't a field Heres knows."
        ),
        (reviewWith(comment: #"{"number":1,"commit":"\#(hashA)","text":"x"}"#), "Invalid comments[0].file: is required for a comment."),
        (reviewWith(comment: #"{"number":1,"file":"a.txt","text":"x"}"#), "Invalid comments[0].file: requires a commit or uncommitted."),
        (
            reviewWith(comment: #"{"number":1,"commit":"0123456","file":"a.txt","text":"x"}"#),
            "Invalid comments[0].commit: expected a full hash of 40 or 64 lowercase hexadecimal characters."
        ),
        (
            #"{"id":"\#(reviewID.uuidString)","comments":[\#(validComment),{"number":2,"commit":"\#(hashA)","file":"a.txt","text":"x"},"#
                + #"{"number":3,"commit":"\#(hashA)","file":"a.txt","lines":{"side":"new","start":"3","end":4},"text":"x"}]}"#,
            "Invalid comments[2].lines.start: expected a whole number."
        ),
        (
            reviewWith(comment: #"{"number":1,"commit":"\#(hashA)","file":"a.txt","lines":{"side":"new","start":1,"end":1},"text":"x"}"#),
            "Invalid comments[0].diffLines: is required with lines."
        ),
        (
            reviewWith(comment: #"{"number":1,"commit":"\#(hashA)","file":"a.txt","diffLines":[{"kind":"+","old":null,"new":1,"text":"x"}],"text":"x"}"#),
            "Invalid comments[0].diffLines: requires lines."
        ),
        (
            reviewWith(comment: #"{"number":1,"commit":"\#(hashA)","file":"a.txt","lines":{"side":"new","start":1,"end":1},"#
                + #""diffLines":[{"kind":"x","old":null,"new":1,"text":"x"}],"text":"x"}"#),
            #"Invalid comments[0].diffLines[0].kind: expected " ", "-" or "+"."#
        ),
        (
            reviewWith(comment: #"{"number":1,"commit":"\#(hashA)","file":"a.txt","lines":{"side":"new","start":1,"end":1},"diffLines":"x","text":"x"}"#),
            "Invalid comments[0].diffLines: expected an array of lines."
        ),
        (reviewWith(comment: #"{"number":2,"commit":"\#(hashA)","file":"a.txt","text":"x"}"#), "Invalid comments[0].number: expected 1."),
        (reviewWith(comment: #"{"number":0,"commit":"\#(hashA)","file":"a.txt","text":"x"}"#), "Invalid comments[0].number: expected 1 or more."),
        (reviewWith(comment: #"{"number":"1","commit":"\#(hashA)","file":"a.txt","text":"x"}"#), "Invalid comments[0].number: expected a whole number."),
        (reviewWith(comment: #"{"commit":"\#(hashA)","file":"a.txt","text":"x"}"#), "Invalid comments[0].number: is missing."),
        (reviewWith(comment: #"{"number":1,"commit":"\#(hashA)","file":"a.txt","text":" "}"#), "Invalid comments[0].text: is blank."),
        (
            reviewWith(comment: #"{"number":1,"commit":"\#(hashA)","file":"a.txt","text":"x","reply":{"text":" ","addressed":true}}"#),
            "Invalid comments[0].reply.text: is blank."
        ),
        (
            reviewWith(comment: #"{"number":1,"commit":"\#(hashA)","file":"a.txt","text":"x","reply":{"text":"y"}}"#),
            "Invalid comments[0].reply.addressed: is missing."
        ),
        (reviewWith(comment: #"{"number":1,"commit":"\#(hashA)","file":"a.txt","text":"x","reply":"y"}"#), "Invalid comments[0].reply: expected an object."),
        (reviewWith(comment: #""x""#), "Invalid comments[0]: expected an object."),
        (#"{"id":"\#(reviewID.uuidString)","comments":[]}"#, "Invalid comments: expected at least one comment."),
        (#"{"id":"\#(reviewID.uuidString)","comments":{}}"#, "Invalid comments: expected an array of comments."),
        (#"{"id":"\#(reviewID.uuidString)"}"#, "Invalid comments: is missing."),
        (#"{"id":"8F0C2D4E","comments":[\#(validComment)]}"#, "Invalid id: expected a UUID."),
        (#"{"comments":[\#(validComment)]}"#, "Invalid id: is missing."),
        (reviewWith(sent: #"{"id":"x","at":"2026-12-01T14:03:22Z","comments":[1]}"#), "Invalid sent.id: expected a UUID."),
        (
            reviewWith(sent: #"{"id":"\#(sendID.uuidString)","at":"2026-12-01 14:03:22","comments":[1]}"#),
            "Invalid sent.at: expected an ISO 8601 UTC time such as 2026-12-01T14:03:22Z."
        ),
        (
            reviewWith(sent: #"{"id":"\#(sendID.uuidString)","at":"2026-12-01T14:03:22Z","comments":[]}"#),
            "Invalid sent.comments: expected at least one comment number."
        ),
        (reviewWith(sent: #"{"id":"\#(sendID.uuidString)","at":"2026-12-01T14:03:22Z","comments":[1,1]}"#), "Invalid sent.comments: repeats comment 1."),
        (
            reviewWith(sent: #"{"id":"\#(sendID.uuidString)","at":"2026-12-01T14:03:22Z","comments":[2]}"#),
            "Invalid sent.comments: names comment 2, which the review doesn't have."
        ),
        (
            reviewWith(sent: #"{"id":"\#(sendID.uuidString)","at":"2026-12-01T14:03:22Z","comments":["1"]}"#),
            "Invalid sent.comments: expected an array of comment numbers."
        ),
        (reviewWith(sent: #""x""#), "Invalid sent: expected an object."),
        (renderedWith(#""page":"/","side":"new","element":{"path":" ","html":"<h1>"}"#), "Invalid comments[0].element.path: is blank."),
        (
            renderedWith(#""page":"/","side":"new","element":{"path":"h1","html":"<h1>","tag":"h1"}"#),
            "Invalid comments[0].element.tag: isn't a field Heres knows."
        ),
        (renderedWith(#""page":"/","side":"new","element":{"path":"h1"}"#), "Invalid comments[0].element.html: is missing."),
        (renderedWith(#""page":"/","side":"new","element":"h1""#), "Invalid comments[0].element: expected an object."),
        (renderedWith(#""side":"new","element":{"path":"h1","html":"<h1>"}"#), "Invalid comments[0].element: requires a page."),
        (renderedWith(#""quote":"Paw","side":"both""#), "Invalid comments[0].side: expected old or new."),
        (renderedWith(#""quote":1,"side":"new""#), "Invalid comments[0].quote: expected a string."),
        (renderedWith(#""screenshot":"shot.png""#), "Invalid comments[0].screenshot: expected an absolute path."),
        (renderedWith(#""page":"about","side":"new""#), "Invalid comments[0].page: expected an address starting with /."),
    ])
    func decodingAReviewRejectsABrokenRuleNamingTheField(text: String, message: String) {
        #expect(decodingMessage(Review.self, text) == message)
    }

    @Test func aValidReviewDecodes() {
        #expect(decodingMessage(Review.self, validReview) == nil)
    }

    @Test func aReviewWithEachShapeOfRenderedCommentRoundTrips() throws {
        let review = try renderedReview()

        #expect(try JSONDecoder().decode(Review.self, from: JSONEncoder().encode(review)) == review)
    }

    @Test func aCommentWithoutRenderedKeysDecodesWithoutThem() throws {
        let comment = try JSONDecoder().decode(Review.self, from: Data(validReview.utf8)).comments[0]

        #expect([comment.quote, comment.side?.rawValue, comment.page, comment.element?.path, comment.screenshot] == [nil, nil, nil, nil, nil])
    }

    @Test func aRenderedCommentCodesItsQuoteSidePageElementAndScreenshot() throws {
        let comment = try rendered(
            place: AnchorPlace(commit: hashA, file: "index.html", lines: "12-14"), page: "/about/", element: pinned, screenshot: screenshotPath
        )

        #expect(try json(comment) == .object([
            "number": .number(1), "commit": .string(hashA), "file": .string("index.html"),
            "lines": .object(["side": .string("new"), "start": .number(12), "end": .number(14)]),
            "quote": .string("Care for every paw"), "side": .string("new"), "page": .string("/about/"),
            "element": .object(["path": .string("main > h1"), "html": .string(#"<h1 class="title">Care for every paw…"#)]),
            "screenshot": .string(screenshotPath), "text": .string("Make this friendlier."),
        ]))
    }
}

private func renderedWith(_ fields: String) -> String {
    reviewWith(comment: #"{"number":1,"commit":"\#(hashA)","file":"index.html",\#(fields),"text":"x"}"#)
}

private func renderedReview() throws -> Review {
    let listed = try [
        rendered(place: AnchorPlace(commit: hashA, file: "README.md", lines: "3-4"), diffLines: diffLines(2), screenshot: screenshotPath),
        rendered(place: AnchorPlace(commit: nil, uncommitted: true, file: "docs/a.md", lines: "2", side: .old), diffLines: diffLines(1), side: .old),
        rendered(place: AnchorPlace(commit: hashA, file: "about/index.html"), quote: nil, page: "/about/", screenshot: screenshotPath),
        rendered(place: AnchorPlace(commit: hashA, base: hashB, file: "index.html", lines: "12-14", side: .old), side: .old, page: "/", element: pinned),
        rendered(place: AnchorPlace(commit: hashA, file: "index.html"), page: "/?tab=team", element: pinned),
    ].enumerated().map { index, comment in
        try ReviewComment(
            number: index + 1, anchor: comment.anchor, diffLines: comment.diffLines, text: comment.text, reply: nil, quote: comment.quote,
            side: comment.side, page: comment.page, element: comment.element, screenshot: comment.screenshot
        )
    }
    return try Review(id: reviewID, comments: listed, sent: nil)
}

private let validReply = #"{"comment":3,"text":"Renamed it.","addressed":true}"#

private func sampleReplies() throws -> ReviewReplies {
    try ReviewReplies(review: reviewID, replies: [
        ReviewReplies.Reply(comment: 3, reply: ReviewReply(text: "Renamed it.", addressed: true)),
        ReviewReplies.Reply(comment: 1, reply: ReviewReply(text: "It's needed for **renames**.", addressed: false)),
    ])
}

@Suite struct ReviewRepliesCodingTests {
    @Test func repliesRoundTrip() throws {
        let replies = try sampleReplies()

        #expect(try JSONDecoder().decode(ReviewReplies.self, from: JSONEncoder().encode(replies)) == replies)
    }

    @Test func repliesCodeTheirVersionReviewAndEachReply() throws {
        #expect(try json(sampleReplies()) == .object([
            "version": .number(1), "review": .string("8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F"),
            "replies": .array([
                .object(["comment": .number(3), "text": .string("Renamed it."), "addressed": .bool(true)]),
                .object(["comment": .number(1), "text": .string("It's needed for **renames**."), "addressed": .bool(false)]),
            ]),
        ]))
    }

    @Test(arguments: [
        (
            #"{"version":2,"review":"\#(reviewID.uuidString)","replies":[\#(validReply)],"by":"me"}"#,
            "Invalid version: 2 isn't one this version of Heres reads."
        ),
        (#"{"review":"\#(reviewID.uuidString)","replies":[\#(validReply)]}"#, "Invalid version: is missing."),
        (#"{"version":1,"review":"\#(reviewID.uuidString)","replies":[\#(validReply)],"by":"me"}"#, "Invalid by: isn't a field Heres knows."),
        (
            #"{"version":1,"review":"\#(reviewID.uuidString)","replies":[{"comment":3,"text":"x","addressed":true,"note":1}]}"#,
            "Invalid replies[0].note: isn't a field Heres knows."
        ),
        (
            #"{"version":1,"review":"\#(reviewID.uuidString)","replies":[{"comment":0,"text":"x","addressed":true}]}"#,
            "Invalid replies[0].comment: expected 1 or more."
        ),
        (
            #"{"version":1,"review":"\#(reviewID.uuidString)","replies":[\#(validReply),{"comment":3,"text":"y","addressed":false}]}"#,
            "Invalid replies[1].comment: repeats comment 3."
        ),
        (#"{"version":1,"review":"\#(reviewID.uuidString)","replies":[{"comment":3,"text":" ","addressed":true}]}"#, "Invalid replies[0].text: is blank."),
        (#"{"version":1,"review":"\#(reviewID.uuidString)","replies":[{"comment":3,"addressed":true}]}"#, "Invalid replies[0].text: is missing."),
        (
            #"{"version":1,"review":"\#(reviewID.uuidString)","replies":[{"comment":3,"text":"x","addressed":"yes"}]}"#,
            "Invalid replies[0].addressed: expected a boolean."
        ),
        (#"{"version":1,"review":"\#(reviewID.uuidString)","replies":[1]}"#, "Invalid replies[0]: expected an object."),
        (#"{"version":1,"review":"\#(reviewID.uuidString)","replies":[]}"#, "Invalid replies: expected at least one reply."),
        (#"{"version":1,"review":"\#(reviewID.uuidString)","replies":{}}"#, "Invalid replies: expected an array of replies."),
        (#"{"version":1,"review":"\#(reviewID.uuidString)"}"#, "Invalid replies: is missing."),
        (#"{"version":1,"review":"3","replies":[\#(validReply)]}"#, "Invalid review: expected a UUID."),
    ])
    func decodingRepliesRejectsABrokenRuleNamingTheField(text: String, message: String) {
        #expect(decodingMessage(ReviewReplies.self, text) == message)
    }
}

private func withFolder(_ body: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-replies-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(directory.appendingPathComponent("replies", isDirectory: true))
}

private func notHandedOver(_ id: UUID) -> GitError {
    .invalidRequest(field: "replies", reason: "no reply set was handed over as \(id.uuidString); it may have been shown already")
}

@Suite struct ReviewRepliesHandoffTests {
    @Test func theFolderIsBesideTheStateFile() {
        let folder = ReviewReplies.folder(besides: URL(fileURLWithPath: "/tmp/heres/selection.json"))

        #expect(folder == URL(fileURLWithPath: "/tmp/heres/replies", isDirectory: true))
    }

    @Test func writtenRepliesAreTakenEqualIntoAFolderWriteCreated() throws {
        try withFolder { folder in
            let replies = try sampleReplies()

            let id = try replies.write(to: folder)

            #expect(try ReviewReplies.take(id, from: folder) == replies)
        }
    }

    @Test func aSecondTakeOfTheSameRepliesFailsNamingTheirUUID() throws {
        try withFolder { folder in
            let id = try sampleReplies().write(to: folder)
            _ = try ReviewReplies.take(id, from: folder)

            #expect(throws: notHandedOver(id)) { try ReviewReplies.take(id, from: folder) }
        }
    }

    @Test func anInvalidFileIsDeletedByTheTakeThatRejectsIt() throws {
        try withFolder { folder in
            let id = UUID()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(#"{"version":1,"review":"\#(reviewID.uuidString)","replies":[]}"#.utf8).write(to: folder.appendingPathComponent("\(id.uuidString).json"))

            #expect(throws: GitError.invalidRequest(field: "replies", reason: "expected at least one reply")) { try ReviewReplies.take(id, from: folder) }
            #expect(throws: notHandedOver(id)) { try ReviewReplies.take(id, from: folder) }
        }
    }

    @Test func discardedRepliesAreNoLongerHandedOver() throws {
        try withFolder { folder in
            let id = try sampleReplies().write(to: folder)

            try ReviewReplies.discard(id, from: folder)

            #expect(throws: notHandedOver(id)) { try ReviewReplies.take(id, from: folder) }
        }
    }

    @Test func removingTheFolderRemovesItWithItsReplies() throws {
        try withFolder { folder in
            _ = try sampleReplies().write(to: folder)

            try ReviewReplies.removeFolder(folder)

            #expect(!FileManager.default.fileExists(atPath: folder.path))
        }
    }
}
