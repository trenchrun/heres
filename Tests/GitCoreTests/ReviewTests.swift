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

private let cloudSession = "session_014DiPZWDErWTsTEXjP4TV2P"
private let screenshotPath = "/Users/me/Library/Application Support/Heres/screenshots/1C0F2D4E-5A6B-4C7D-8E9F-A0B1C2D3E4F5.png"
private let picturePath = "/Users/me/Library/Application Support/Heres/screenshots/2D1F3E5F-6B7C-4D8E-9FA0-B1C2D3E4F5A6.png"
private let marked = try! ReviewPicture(path: picturePath, rect: PictureRect(x: 40, y: 610, width: 300, height: 80))
private let unmarked = try! ReviewPicture(path: picturePath, rect: nil)
private let pinned = try! ReviewElement(path: "main > h1", html: #"<h1 class="title">Care for every paw…"#)

private func rendered(
    place: AnchorPlace = onFile, diffLines: [SelectionReport.Line] = [], quote: String? = "Care for every paw", side: LineRange.Side? = .new,
    page: String? = nil, element: ReviewElement? = nil, screenshot: String? = nil, picture: ReviewPicture? = nil
) throws -> ReviewComment {
    try ReviewComment(
        number: 1, anchor: place.anchor(), diffLines: diffLines, text: "Make this friendlier.", reply: nil, quote: quote, side: side, page: page,
        element: element, screenshot: screenshot, picture: picture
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
    func aCommentWithoutAFileOrAPageIsRejected(place: AnchorPlace) {
        #expect(throws: GitError.invalidRequest(field: "file", reason: "is required for a comment without a page")) { try comment(place: place) }
    }

    @Test(arguments: [(nil, nil), ("Care for every paw", nil), ("Care for every paw", pinned)] as [(String?, ReviewElement?)])
    func aPageCommentWithoutAFileIsAccepted(quote: String?, element: ReviewElement?) throws {
        let comment = try rendered(place: AnchorPlace(commit: hashA), quote: quote, page: "/quotes?pet=cat", element: element)

        #expect(comment.anchor.file == nil)
        #expect(comment.page == "/quotes?pet=cat")
    }

    @Test func aPageCommentWithoutAFileButWithLinesIsRejected() {
        #expect(throws: GitError.invalidRequest(field: "lines", reason: "requires a file")) {
            try rendered(place: AnchorPlace(commit: hashA, lines: "12-14"), page: "/quotes")
        }
    }

    @Test func aPageCommentWithoutAFileButWithDiffLinesIsRejected() throws {
        let quoted = try diffLines(1)

        #expect(throws: GitError.invalidRequest(field: "diffLines", reason: "requires lines")) {
            try rendered(place: AnchorPlace(commit: hashA), diffLines: quoted, page: "/quotes")
        }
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
        #expect(throws: GitError.invalidRequest(field: "side", reason: "is required with a quote, an element, a page or a place in a file")) {
            try rendered(quote: quote, side: nil, page: page, element: element)
        }
    }

    @Test func aSideWithoutAQuoteElementOrPageIsRejected() {
        #expect(throws: GitError.invalidRequest(field: "side", reason: "requires a quote, an element, a page or a place in a file")) {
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
        (reviewWith(comment: #"{"number":1,"commit":"\#(hashA)","text":"x"}"#), "Invalid comments[0].file: is required for a comment without a page."),
        (reviewWith(comment: #"{"number":1,"commit":"\#(hashA)","page":"/quotes","text":"x"}"#),
            "Invalid comments[0].side: is required with a quote, an element, a page or a place in a file."),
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
        (renderedWith(#""session":"session_1""#), "Invalid comments[0].session: expected session_ and 10 to 64 ASCII letters and digits."),
        (renderedWith(#""session":1"#), "Invalid comments[0].session: expected a string."),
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

    @Test func aCommentSentToACloudSessionCodesTheSessionAndDecodesEqual() throws {
        let comment = try ReviewComment(
            number: 1, anchor: onFile.anchor(), diffLines: [], text: "Rename this.", reply: nil, session: CloudSession(cloudSession))
        let review = try Review(id: reviewID, comments: [comment], sent: nil)

        #expect(try json(comment) == .object([
            "number": .number(1), "commit": .string(hashA), "file": .string("a.txt"), "session": .string(cloudSession), "text": .string("Rename this."),
        ]))
        #expect(try JSONDecoder().decode(Review.self, from: JSONEncoder().encode(review)) == review)
    }

    @Test func aPageCommentWithoutAFileCodesNoFile() throws {
        let comment = try rendered(place: AnchorPlace(commit: nil, uncommitted: true), quote: nil, page: "/quotes")

        #expect(try json(comment) == .object([
            "number": .number(1), "uncommitted": .bool(true), "side": .string("new"), "page": .string("/quotes"), "text": .string("Make this friendlier."),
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
        rendered(place: AnchorPlace(commit: nil, uncommitted: true), page: "/quotes?pet=cat", element: pinned, screenshot: screenshotPath),
    ].enumerated().map { index, comment in
        try ReviewComment(
            number: index + 1, anchor: comment.anchor, diffLines: comment.diffLines, text: comment.text, reply: nil, quote: comment.quote,
            side: comment.side, page: comment.page, element: comment.element, screenshot: comment.screenshot
        )
    }
    return try Review(id: reviewID, comments: listed, sent: nil)
}

@Suite struct ReviewPictureTests {
    @Test func aPicturePathOf1024CharactersIsAccepted() throws {
        let path = "/" + String(repeating: "s", count: 1_019) + ".png"

        #expect(try ReviewPicture(path: path, rect: nil).path == path)
    }

    @Test(arguments: [
        ("screenshots/a.png", "expected an absolute path"), ("/tmp/a.jpg", "expected a path ending in .png"),
        ("/" + String(repeating: "s", count: 1_020) + ".png", "is longer than 1024 characters"),
    ])
    func aPicturePathThatIsRelativeNotAPNGOrLongIsRejected(path: String, reason: String) {
        #expect(throws: GitError.invalidRequest(field: "path", reason: reason)) { try ReviewPicture(path: path, rect: nil) }
    }

    @Test(arguments: [(0, 0, 1, 1), (0, 0, 1_200, 1_200), (1_199, 1_199, 1, 1)])
    func aMarkWithin1200PixelsOnEachAxisIsAccepted(x: Int, y: Int, width: Int, height: Int) throws {
        let rect = try PictureRect(x: x, y: y, width: width, height: height)

        #expect((rect.x, rect.y, rect.width, rect.height) == (x, y, width, height))
    }

    @Test(arguments: [
        (-1, 0, 1, 1, "x", "expected 0 or more"), (0, -1, 1, 1, "y", "expected 0 or more"),
        (0, 0, 0, 1, "width", "expected 1 or more"), (0, 0, 1, 0, "height", "expected 1 or more"),
        (1_000, 0, 201, 1, "width", "reaches past 1200 pixels"), (0, 1_200, 1, 1, "height", "reaches past 1200 pixels"),
        (Int.max, 0, 1, 1, "width", "reaches past 1200 pixels"), (0, 1, 1, Int.max, "height", "reaches past 1200 pixels"),
    ])
    func aMarkOffThePictureOrEmptyIsRejectedNamingTheField(x: Int, y: Int, width: Int, height: Int, field: String, reason: String) {
        #expect(throws: GitError.invalidRequest(field: field, reason: reason)) { try PictureRect(x: x, y: y, width: width, height: height) }
    }

    @Test func picturesOnAFileOnLinesAndBesideAScreenshotRoundTrip() throws {
        let anchor = try AnchorPlace(commit: hashA, file: "a.txt", lines: "3-4").anchor()
        let review = try Review(id: reviewID, comments: [
            ReviewComment(number: 1, anchor: onFile.anchor(), diffLines: [], text: "Too tight.", reply: nil, picture: unmarked),
            ReviewComment(number: 2, anchor: anchor, diffLines: diffLines(2), text: "Like this.", reply: nil, picture: marked),
            ReviewComment(
                number: 3, anchor: onFile.anchor(), diffLines: [], text: "Not this.", reply: nil, quote: "Paw", side: .new, screenshot: screenshotPath,
                picture: marked),
        ], sent: nil)

        #expect(try JSONDecoder().decode(Review.self, from: JSONEncoder().encode(review)) == review)
    }

    @Test func aMarkedPictureCodesItsPathAndMarkBesideTheScreenshot() throws {
        guard case .object(let fields) = try json(rendered(screenshot: screenshotPath, picture: marked)) else { Issue.record("expected an object"); return }

        #expect(fields["screenshot"] == .string(screenshotPath))
        #expect(fields["picture"] == .object([
            "path": .string(picturePath), "rect": .object(["x": .number(40), "y": .number(610), "width": .number(300), "height": .number(80)]),
        ]))
    }

    @Test func anUnmarkedPictureCodesItsPathAlone() throws {
        guard case .object(let fields) = try json(rendered(picture: unmarked)) else { Issue.record("expected an object"); return }

        #expect(fields["picture"] == .object(["path": .string(picturePath)]))
    }

    @Test func aCommentWithoutAPictureDecodesWithoutOne() throws {
        #expect(try JSONDecoder().decode(Review.self, from: Data(validReview.utf8)).comments[0].picture == nil)
    }

    @Test(arguments: [
        (#"1"#, "Invalid comments[0].picture: expected an object."),
        (#"{}"#, "Invalid comments[0].picture.path: is missing."),
        (#"{"path":"a.png"}"#, "Invalid comments[0].picture.path: expected an absolute path."),
        (#"{"path":"/a.png","width":3}"#, "Invalid comments[0].picture.width: isn't a field Heres knows."),
        (#"{"path":"/a.png","rect":[1]}"#, "Invalid comments[0].picture.rect: expected an object."),
        (#"{"path":"/a.png","rect":{"x":0,"y":0,"width":1}}"#, "Invalid comments[0].picture.rect.height: is missing."),
        (#"{"path":"/a.png","rect":{"x":0.5,"y":0,"width":1,"height":1}}"#, "Invalid comments[0].picture.rect.x: expected a whole number."),
        (#"{"path":"/a.png","rect":{"x":-1,"y":0,"width":1,"height":1}}"#, "Invalid comments[0].picture.rect.x: expected 0 or more."),
        (#"{"path":"/a.png","rect":{"x":0,"y":0,"width":0,"height":1}}"#, "Invalid comments[0].picture.rect.width: expected 1 or more."),
        (#"{"path":"/a.png","rect":{"x":0,"y":0,"width":1,"height":1,"z":1}}"#, "Invalid comments[0].picture.rect.z: isn't a field Heres knows."),
    ])
    func decodingAPictureRejectsABrokenRuleNamingTheField(picture: String, message: String) {
        #expect(decodingMessage(Review.self, reviewWith(comment: #"{"number":1,"commit":"\#(hashA)","file":"a.txt","picture":\#(picture),"text":"x"}"#)) == message)
    }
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

private let onWorkbook = AnchorPlace(commit: hashA, file: "budget.xlsx")
private let onCSV = AnchorPlace(commit: hashA, file: "budget.csv", lines: "4-5")
private let onSettings = AnchorPlace(commit: hashA, file: "prices.json", lines: "7")

private func placed(
    _ part: ReviewPart?, place: AnchorPlace = onWorkbook, diffLines: [SelectionReport.Line] = [], quote: String? = nil,
    side: LineRange.Side? = .new, page: String? = nil
) throws -> ReviewComment {
    try ReviewComment(
        number: 1, anchor: place.anchor(), diffLines: diffLines, text: "Check this.", reply: nil, quote: quote, side: side, page: page, part: part
    )
}

private func cells(_ sheet: String? = "Budget", _ range: String? = "B4:C5", values: [[String]]? = nil) throws -> ReviewPart {
    .cells(sheet: sheet, range: try range.map { try CellRange($0) }, values: values)
}

private func grid(rows: Int, columns: Int, text: String = "x") -> [[String]] {
    Array(repeating: Array(repeating: text, count: columns), count: rows)
}

private let pricePath: [SettingKey] = [.key("plans"), .position(1), .key("price")]

@Suite struct CellRangeTests {
    @Test(arguments: [("A1", 1...1, 1...1), ("XFD1048576", 16_384...16_384, 1_048_576...1_048_576), ("B4:C6", 2...3, 4...6), ("AA10:AB12", 27...28, 10...12)])
    func aRangeInA1NotationGivesItsColumnsAndRows(text: String, columns: ClosedRange<Int>, rows: ClosedRange<Int>) throws {
        let range = try CellRange(text)

        #expect(range.columns == columns)
        #expect(range.rows == rows)
    }

    @Test(arguments: ["b4", "A0", "XFE1", "A1048577", "B4:", "", "4B", "B04", "B4:C6:D8", "B 4", "AAAA1", "B+4", "B-4", "B٤"])
    func aMalformedRangeIsRejected(text: String) {
        #expect(throws: GitError.invalidRequest(field: "range", reason: "expected A1 notation such as B4 or B4:C6")) { try CellRange(text) }
    }

    @Test(arguments: ["C4:B6", "B6:C4"])
    func aRangeEndingBeforeItStartsIsRejected(text: String) {
        #expect(throws: GitError.invalidRequest(field: "range", reason: "ends before it starts")) { try CellRange(text) }
    }

    @Test(arguments: [("B4", "B4"), ("B4:B4", "B4"), ("B4:C6", "B4:C6"), ("XFD1:XFD1048576", "XFD1:XFD1048576")])
    func aRangeWritesOneCellAsOneCell(text: String, description: String) throws {
        #expect(try CellRange(text).description == description)
    }
}

@Suite struct ReviewPartLimitsTests {
    @Test(arguments: ["B", String(repeating: "s", count: 98) + "😀"])
    func aSheetOf1To100UTF16CodeUnitsIsAccepted(sheet: String) throws {
        let part = try cells(sheet, nil)

        #expect(try placed(part).part == part)
    }

    @Test(arguments: [("", "is blank"), (" ", "is blank"), (String(repeating: "s", count: 99) + "😀", "is longer than 100 UTF-16 code units")])
    func aSheetThatIsBlankOrLongIsRejected(sheet: String, reason: String) {
        #expect(throws: GitError.invalidRequest(field: "sheet", reason: reason)) { try placed(cells(sheet, nil)) }
    }

    @Test func aRangeWithoutASheetIsAccepted() throws {
        let part = try cells(nil, "A1")

        #expect(try placed(part, place: AnchorPlace(commit: hashA, file: "budget.csv")).part == part)
    }

    @Test func cellsWithoutASheetOrARangeAreRejected() {
        #expect(throws: GitError.invalidRequest(field: "sheet", reason: "is required without a range")) { try placed(cells(nil, nil)) }
    }

    @Test func valuesOf50CellsAnd1000UTF16CodeUnitsWithEmptyCellsAreAccepted() throws {
        let values = (0..<10).map { row in (0..<5).map { _ in row < 2 ? "" : String(repeating: "v", count: 25) } }
        let part = try cells("Budget", "A1:E10", values: values)

        #expect(try placed(part).part == part)
    }

    @Test func valuesWithoutARangeAreRejected() {
        #expect(throws: GitError.invalidRequest(field: "values", reason: "requires a range")) { try placed(cells("Budget", nil, values: [["x"]])) }
    }

    @Test(arguments: [
        ([["Cats", "12"], ["Dogs", "14"]], "B4:C6", "expected 3 rows of 2 cells, the range's size"),
        (grid(rows: 3, columns: 3), "B4:C6", "expected 3 rows of 2 cells, the range's size"),
        ([["Cats", "12"], ["Dogs"], ["Fish", "3"]], "B4:C6", "expected 3 rows of 2 cells, the range's size"),
        ([["Cats", "12"]], "B4", "expected 1 row of 1 cell, the range's size"),
    ])
    func valuesOffTheRangesSizeAreRejected(values: [[String]], range: String, reason: String) {
        #expect(throws: GitError.invalidRequest(field: "values", reason: reason)) { try placed(cells("Budget", range, values: values)) }
    }

    @Test func valuesOver50CellsAreRejected() {
        #expect(throws: GitError.invalidRequest(field: "values", reason: "has more than 50 cells")) {
            try placed(cells("Budget", "A1:E11", values: grid(rows: 11, columns: 5)))
        }
    }

    @Test func valuesOver1000UTF16CodeUnitsTogetherAreRejected() {
        var values = grid(rows: 10, columns: 5, text: String(repeating: "v", count: 20))
        values[9][4] += "😀"

        #expect(throws: GitError.invalidRequest(field: "values", reason: "is longer than 1000 UTF-16 code units together")) {
            try placed(cells("Budget", "A1:E10", values: values))
        }
    }

    @Test(arguments: [
        [SettingKey.key("")], [.position(0)], pricePath,
        (0..<20).map { _ in SettingKey.key(String(repeating: "k", count: 25)) } + (0..<12).map { SettingKey.position($0) },
    ])
    func aSettingOf1To32SegmentsWithKeysOf500UTF16CodeUnitsTogetherIsAccepted(path: [SettingKey]) throws {
        #expect(try placed(.setting(path), place: AnchorPlace(commit: hashA, file: "prices.json")).part == .setting(path))
    }

    @Test(arguments: [[], (0..<33).map { SettingKey.position($0) }])
    func aSettingWithoutSegmentsOrOver32IsRejected(path: [SettingKey]) {
        #expect(throws: GitError.invalidRequest(field: "setting", reason: "expected 1 to 32 keys and positions")) { try placed(.setting(path)) }
    }

    @Test func aSettingWithANegativePositionIsRejectedNamingIt() {
        #expect(throws: GitError.invalidRequest(field: "setting[2]", reason: "expected 0 or more")) {
            try placed(.setting([.key("plans"), .position(0), .position(-1)]))
        }
    }

    @Test func aSettingWhoseKeysPass500UTF16CodeUnitsTogetherIsRejected() {
        let path = (0..<20).map { _ in SettingKey.key(String(repeating: "k", count: 25)) } + [.key("😀")]

        #expect(throws: GitError.invalidRequest(field: "setting", reason: "has keys longer than 500 UTF-16 code units together")) { try placed(.setting(path)) }
    }

    @Test(arguments: [nil, "a", String(repeating: "a", count: 61) + "-_9", "c1f5d2e0-Ab_3"])
    func aNotebookCellFrom1WithAnIdOf1To64LettersDigitsDashesOrUnderscoresIsAccepted(id: String?) throws {
        #expect(try placed(.notebookCell(number: 1, id: id)).part == .notebookCell(number: 1, id: id))
    }

    @Test func aNotebookCellNumbered0IsRejected() {
        #expect(throws: GitError.invalidRequest(field: "cell", reason: "expected 1 or more")) { try placed(.notebookCell(number: 0, id: nil)) }
    }

    @Test(arguments: ["", "cell 1", "cell.1", "é", String(repeating: "a", count: 65)])
    func aNotebookCellIdOutsideItsAlphabetOrLengthIsRejected(id: String) {
        #expect(throws: GitError.invalidRequest(field: "cellId", reason: "expected 1 to 64 letters, digits, - or _")) {
            try placed(.notebookCell(number: 3, id: id))
        }
    }

    @Test(arguments: [ReviewPart.paragraph(1), .pdfPage(1), .slide(1)])
    func aParagraphPageOrSlideNumbered1IsAccepted(part: ReviewPart) throws {
        #expect(try placed(part).part == part)
    }

    @Test(arguments: [(ReviewPart.paragraph(0), "paragraph"), (.pdfPage(0), "pdfPage"), (.slide(-1), "slide")])
    func aParagraphPageOrSlideNumberedBelow1IsRejected(part: ReviewPart, field: String) {
        #expect(throws: GitError.invalidRequest(field: field, reason: "expected 1 or more")) { try placed(part) }
    }

    @Test(arguments: [
        (try! cells(), "sheet"), (try! cells(nil, "B4"), "range"), (.setting(pricePath), "setting"), (.notebookCell(number: 2, id: "a"), "cell"),
        (.paragraph(2), "paragraph"), (.pdfPage(2), "pdfPage"), (.slide(2), "slide"),
    ] as [(ReviewPart, String)])
    func aPlaceInAFileWithAPageIsRejectedNamingItsFirstKey(part: ReviewPart, field: String) {
        #expect(throws: GitError.invalidRequest(field: field, reason: "can't come with a page")) {
            try placed(part, place: AnchorPlace(commit: hashA, file: "index.html"), page: "/")
        }
    }

    @Test(arguments: [try! cells(), .setting(pricePath)])
    func aQuoteWithCellsOrASettingIsRejected(part: ReviewPart) {
        #expect(throws: GitError.invalidRequest(field: "quote", reason: "can't come with cells or a setting")) { try placed(part, quote: "Cats") }
    }

    @Test(arguments: [ReviewPart.notebookCell(number: 2, id: nil), .paragraph(4), .pdfPage(3), .slide(4)])
    func aQuoteWithANotebookCellParagraphPageOrSlideIsAccepted(part: ReviewPart) throws {
        #expect(try placed(part, quote: "Cats").quote == "Cats")
    }

    @Test(arguments: [try! cells(), try! cells("Budget", nil), .paragraph(4), .pdfPage(3), .slide(4)])
    func linesWithASheetParagraphPageOrSlideAreRejected(part: ReviewPart) throws {
        let quoted = try diffLines(2)

        #expect(throws: GitError.invalidRequest(field: "lines", reason: "can't come with a sheet, paragraph, pdfPage or slide")) {
            try placed(part, place: onCSV, diffLines: quoted)
        }
    }

    @Test(arguments: [
        (try! cells(nil, "A4:B5"), onCSV), (.setting(pricePath), onSettings), (.notebookCell(number: 2, id: "a"), onSettings),
    ] as [(ReviewPart, AnchorPlace)])
    func linesWithARangeSettingOrNotebookCellAreAccepted(part: ReviewPart, place: AnchorPlace) throws {
        let quoted = try diffLines(place.lines == "7" ? 1 : 2)

        #expect(try placed(part, place: place, diffLines: quoted).anchor.lines != nil)
    }

    @Test func aRangeOnLinesWithoutDiffLinesIsRejected() {
        #expect(throws: GitError.invalidRequest(field: "diffLines", reason: "is required with lines")) { try placed(cells(nil, "A4:B5"), place: onCSV) }
    }

    @Test(arguments: [try! cells(), .setting(pricePath), .notebookCell(number: 2, id: nil), .paragraph(4), .pdfPage(3), .slide(4)])
    func eachPlaceInAFileWithoutASideIsRejected(part: ReviewPart) {
        #expect(throws: GitError.invalidRequest(field: "side", reason: "is required with a quote, an element, a page or a place in a file")) {
            try placed(part, side: nil)
        }
    }

    @Test func aPlaceInAFileOnASideDifferingFromItsLinesSideIsRejected() throws {
        let quoted = try diffLines(1)

        #expect(throws: GitError.invalidRequest(field: "side", reason: "differs from the side of lines")) {
            try placed(.setting(pricePath), place: onSettings, diffLines: quoted, side: .old)
        }
    }
}

private func partReview() throws -> Review {
    let listed = try [
        placed(cells("Budget", "B4:C5", values: [["Cats", "12"], ["Dogs", ""]]), side: .old),
        placed(cells("Q3 plan", nil)),
        placed(cells(nil, "A4:B5"), place: onCSV, diffLines: diffLines(2)),
        placed(.setting([.key(""), .position(0), .key("price")]), place: onSettings, diffLines: diffLines(1)),
        placed(.notebookCell(number: 3, id: "c1f5-d2"), quote: "import pandas"),
        placed(.notebookCell(number: 4, id: nil), place: AnchorPlace(commit: nil, uncommitted: true, file: "a.ipynb")),
        placed(.paragraph(12), place: AnchorPlace(commit: hashA, base: hashB, file: "a.docx"), quote: "every paw"),
        placed(.pdfPage(3), side: .old),
        placed(.slide(4), quote: "Q3"),
    ].enumerated().map { index, comment in
        try ReviewComment(
            number: index + 1, anchor: comment.anchor, diffLines: comment.diffLines, text: comment.text, reply: nil, quote: comment.quote,
            side: comment.side, screenshot: screenshotPath, part: comment.part
        )
    }
    return try Review(id: reviewID, comments: listed, sent: nil)
}

private func placedWith(_ fields: String) -> String {
    reviewWith(comment: #"{"number":1,"commit":"\#(hashA)","file":"budget.xlsx",\#(fields),"side":"new","text":"x"}"#)
}

@Suite struct ReviewPartCodingTests {
    @Test func aReviewWithEachPlaceInAFileRoundTrips() throws {
        let review = try partReview()

        #expect(try JSONDecoder().decode(Review.self, from: JSONEncoder().encode(review)) == review)
    }

    @Test func cellsCodeTheirSheetRangeAndValuesFlatBesideTheOtherFields() throws {
        let comment = try placed(cells("Budget", "B4:C5", values: [["Cats", "12"], ["Dogs", "14"]]))

        #expect(try json(comment) == .object([
            "number": .number(1), "commit": .string(hashA), "file": .string("budget.xlsx"), "sheet": .string("Budget"), "range": .string("B4:C5"),
            "values": .array([.array([.string("Cats"), .string("12")]), .array([.string("Dogs"), .string("14")])]), "side": .string("new"),
            "text": .string("Check this."),
        ]))
    }

    @Test func aSettingCodesItsKeysAsStringsAndPositionsAsIntegers() throws {
        let comment = try placed(.setting(pricePath), place: onSettings, diffLines: diffLines(1))

        #expect(try json(comment) == .object([
            "number": .number(1), "commit": .string(hashA), "file": .string("prices.json"),
            "lines": .object(["side": .string("new"), "start": .number(7), "end": .number(7)]),
            "diffLines": .array([.object(["kind": .string("+"), "old": .null, "new": .number(1), "text": .string("line 1")])]),
            "setting": .array([.string("plans"), .number(1), .string("price")]), "side": .string("new"), "text": .string("Check this."),
        ]))
    }

    @Test(arguments: [
        (ReviewPart.notebookCell(number: 3, id: "c1f5"), ["cell": JSONValue.number(3), "cellId": .string("c1f5")]),
        (.notebookCell(number: 3, id: nil), ["cell": .number(3)]), (.paragraph(12), ["paragraph": .number(12)]), (.pdfPage(2), ["pdfPage": .number(2)]),
        (.slide(4), ["slide": .number(4)]), (try! cells(nil, "A4"), ["range": .string("A4")]), (try! cells("Budget", nil), ["sheet": .string("Budget")]),
    ] as [(ReviewPart, [String: JSONValue])])
    func eachPlaceCodesOnlyItsKeys(part: ReviewPart, keys: [String: JSONValue]) throws {
        guard case .object(let coded) = try json(placed(part)) else { Issue.record("expected an object"); return }

        #expect(coded.filter { !["number", "commit", "file", "side", "text"].contains($0.key) } == keys)
    }

    @Test(arguments: [
        (placedWith(#""sheet":"Budget","slide":2"#), "Invalid comments[0].slide: can't come with sheet."),
        (placedWith(#""setting":["a"],"range":"B4""#), "Invalid comments[0].setting: can't come with range."),
        (placedWith(#""cell":2,"paragraph":3"#), "Invalid comments[0].paragraph: can't come with cell."),
        (placedWith(#""pdfPage":2,"slide":3"#), "Invalid comments[0].slide: can't come with pdfPage."),
        (placedWith(#""page":"/","pdfPage":2"#), "Invalid comments[0].pdfPage: can't come with a page."),
        (placedWith(#""range":"B4:C4","values":[[1,2]]"#), "Invalid comments[0].values: expected rows of strings."),
        (placedWith(#""range":"B4","values":["x"]"#), "Invalid comments[0].values: expected rows of strings."),
        (placedWith(#""range":"B4","values":"x""#), "Invalid comments[0].values: expected rows of strings."),
        (placedWith(#""setting":["plans",true]"#), "Invalid comments[0].setting[1]: expected a key or a position."),
        (placedWith(#""setting":["plans",1.5]"#), "Invalid comments[0].setting[1]: expected a key or a position."),
        (placedWith(#""setting":"plans""#), "Invalid comments[0].setting: expected an array of keys and positions."),
        (placedWith(#""setting":["plans",-1]"#), "Invalid comments[0].setting[1]: expected 0 or more."),
        (placedWith(#""cellId":"c1""#), "Invalid comments[0].cellId: requires a cell."),
        (placedWith(#""cell":"3""#), "Invalid comments[0].cell: expected a whole number."),
        (placedWith(#""cell":3,"cellId":"c 1""#), "Invalid comments[0].cellId: expected 1 to 64 letters, digits, - or _."),
        (placedWith(#""range":"b4""#), "Invalid comments[0].range: expected A1 notation such as B4 or B4:C6."),
        (placedWith(#""range":4"#), "Invalid comments[0].range: expected a string."),
        (placedWith(#""sheet":"Budget","values":[["x"]]"#), "Invalid comments[0].values: requires a range."),
        (placedWith(#""slide":0"#), "Invalid comments[0].slide: expected 1 or more."),
        (placedWith(#""sheet":"Budget","quote":"x""#), "Invalid comments[0].quote: can't come with cells or a setting."),
    ])
    func decodingAPlaceInAFileRejectsABrokenRuleNamingTheField(text: String, message: String) {
        #expect(decodingMessage(Review.self, text) == message)
    }

    @Test func aCommentWithoutAPlaceInAFileDecodesWithoutOne() throws {
        #expect(try JSONDecoder().decode(Review.self, from: Data(validReview.utf8)).comments[0].part == nil)
    }
}
