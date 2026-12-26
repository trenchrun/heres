import Foundation
import GitCore
import Testing
@testable import heres_cli

@Suite struct ReviewOutputTests {
    @Test func theReviewsOfTheRepositorysWindowsInAnyWorktreeAreListedInFileOrder() throws {
        let side = try sentReview([reviewComment(1)], carrying: [1]), other = try sentReview([reviewComment(1)], carrying: [1])
        let main = try sentReview([reviewComment(1), reviewComment(2)], carrying: [2])
        let snapshot = SelectionSnapshot(windows: [
            WindowSelection(repo: "/tmp/one-side", commonDir: "/tmp/one/.git", report: .empty, review: side),
            WindowSelection(repo: "/tmp/two", commonDir: "/tmp/two/.git", report: .empty, review: other),
            WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: .empty, review: main),
        ])

        let entries = CLI.reviews(in: snapshot, commonDir: "/tmp/one/.git", comments: \.comments)

        #expect(entries == [
            ReviewEntry(repo: "/tmp/one-side", commonDir: "/tmp/one/.git", review: side.id, sentID: side.sent?.id, comments: side.comments),
            ReviewEntry(repo: "/tmp/one", commonDir: "/tmp/one/.git", review: main.id, sentID: main.sent?.id, comments: main.comments),
        ])
    }

    @Test func windowsWithoutAReviewOrACommonDirAreLeftOut() throws {
        let snapshot = SelectionSnapshot(windows: [
            WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: .empty),
            WindowSelection(repo: "/tmp/one-side", report: .empty, review: try sentReview([reviewComment(1)], carrying: [1])),
        ])

        #expect(CLI.reviews(in: snapshot, commonDir: "/tmp/one/.git", comments: \.comments).isEmpty)
    }

    @Test func reviewsPrintCompactOnOneLineWithSortedKeysAndPlainSlashes() throws {
        var output = ""
        let entry = ReviewEntry(repo: "/tmp/one", review: reviewID, sentID: UUID(), comments: try printedReview().comments)
        try CLI.printReviews([entry], instructions: nil, to: &output)

        #expect(output == #"{"reviews":[{"comments":[{"diffLines":[{"kind":"+","new":4,"old":null,"text":"let total = 0"}],"file":"src/a.txt","#
            + #""lines":{"end":4,"side":"new","start":4},"number":1,"reply":{"addressed":true,"text":"Renamed it."},"text":"Rename this.","#
            + #""uncommitted":true},{"file":"src/a.txt","number":2,"text":"Add a test.","uncommitted":true}],"repo":"/tmp/one","#
            + #""review":"8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F"}],"version":1}"# + "\n")
    }

    @Test func noReviewsPrintAnEmptyList() throws {
        var output = ""
        try CLI.printReviews([], instructions: nil, to: &output)

        #expect(output == #"{"reviews":[],"version":1}"# + "\n")
    }

    @Test func withoutQuotedLinesTheCommentsLeaveOutTheirDiffLines() throws {
        let entry = ReviewEntry(repo: "/tmp/one", review: reviewID, sentID: nil, comments: try printedReview().comments)

        #expect(try CLI.reviewsJSON([entry], quotingLines: false) == #"{"reviews":[{"comments":[{"file":"src/a.txt","#
            + #""lines":{"end":4,"side":"new","start":4},"number":1,"reply":{"addressed":true,"text":"Renamed it."},"text":"Rename this.","#
            + #""uncommitted":true},{"file":"src/a.txt","number":2,"text":"Add a test.","uncommitted":true}],"repo":"/tmp/one","#
            + #""review":"8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F"}],"version":1}"#)
    }

    @Test func renderedCommentsPrintTheirQuoteSidePageElementAndScreenshot() throws {
        let entry = ReviewEntry(repo: "/tmp/one", review: reviewID, sentID: nil, comments: try renderedReview().comments)

        #expect(try CLI.reviewsJSON([entry]) == #"{"reviews":[{"comments":[{"diffLines":[{"kind":"-","new":null,"old":3,"text":"Care for every pet"}],"#
            + #""file":"README.md","lines":{"end":3,"side":"old","start":3},"number":1,"quote":"Care for every pet","#
            + #""screenshot":"/tmp/heres/screenshots/a.png","side":"old","text":"Undo this change.","uncommitted":true},"#
            + #"{"element":{"html":"<h1 class=\"title\">","path":"main > h1"},"file":"index.html","lines":{"end":14,"side":"new","start":12},"#
            + #""number":2,"page":"/about/","quote":"Care for every paw","side":"new","text":"Make this friendlier.","uncommitted":true}],"#
            + #""repo":"/tmp/one","review":"8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F"}],"version":1}"#)
    }

    @Test func withoutQuotedLinesRenderedCommentsLeaveOutTheirDiffLinesAndElementHTMLAndKeepTheRest() throws {
        let entry = ReviewEntry(repo: "/tmp/one", review: reviewID, sentID: nil, comments: try renderedReview().comments)

        #expect(try CLI.reviewsJSON([entry], quotingLines: false) == #"{"reviews":[{"comments":[{"#
            + #""file":"README.md","lines":{"end":3,"side":"old","start":3},"number":1,"quote":"Care for every pet","#
            + #""screenshot":"/tmp/heres/screenshots/a.png","side":"old","text":"Undo this change.","uncommitted":true},"#
            + #"{"element":{"path":"main > h1"},"file":"index.html","lines":{"end":14,"side":"new","start":12},"#
            + #""number":2,"page":"/about/","quote":"Care for every paw","side":"new","text":"Make this friendlier.","uncommitted":true}],"#
            + #""repo":"/tmp/one","review":"8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F"}],"version":1}"#)
    }

    @Test func aCommentOnAServersPagePrintsNoFile() throws {
        let json = #"{"id":"8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F","comments":[{"number":1,"uncommitted":true,"page":"/quotes?pet=cat","side":"new","#
            + #""quote":"Get a quote","element":{"path":"main > h1","html":"<h1>"},"text":"Make this friendlier."}]}"#
        let review = try JSONDecoder().decode(Review.self, from: Data(json.utf8))

        #expect(try CLI.reviewsJSON([ReviewEntry(repo: "/tmp/one", review: reviewID, sentID: nil, comments: review.comments)]) ==
            #"{"reviews":[{"comments":[{"element":{"html":"<h1>","path":"main > h1"},"number":1,"page":"/quotes?pet=cat","quote":"Get a quote","#
            + #""side":"new","text":"Make this friendlier.","uncommitted":true}],"#
            + #""repo":"/tmp/one","review":"8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F"}],"version":1}"#)
    }

    @Test func commentsInFileViewsPrintTheirPlacesAsCoded() throws {
        let entry = ReviewEntry(repo: "/tmp/one", review: reviewID, sentID: nil, comments: try partReview().comments)

        #expect(try CLI.reviewsJSON([entry]) == #"{"reviews":[{"comments":["#
            + #"{"file":"budget.xlsx","number":1,"range":"B4:C5","sheet":"Budget","side":"new","text":"Fix the totals.","uncommitted":true,"#
            + #""values":[["Cats","12"],["Dogs","14"]]},"#
            + #"{"diffLines":[{"kind":"+","new":7,"old":null,"text":"price: 9"}],"file":"prices.json","lines":{"end":7,"side":"new","start":7},"#
            + #""number":2,"setting":["plans",1,"price"],"side":"new","text":"Undo this change.","uncommitted":true},"#
            + #"{"cell":3,"cellId":"c1f5","file":"a.ipynb","number":3,"quote":"import pandas","side":"new","text":"Why?","uncommitted":true},"#
            + #"{"file":"a.docx","number":4,"paragraph":12,"quote":"every paw","side":"old","text":"Keep this change.","uncommitted":true},"#
            + #"{"file":"a.pdf","number":5,"pdfPage":3,"side":"new","text":"Too dense.","uncommitted":true},"#
            + #"{"file":"deck.pptx","number":6,"side":"new","slide":4,"text":"Add a chart.","uncommitted":true}],"#
            + #""repo":"/tmp/one","review":"8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F"}],"version":1}"#)
    }

    @Test func withoutQuotedLinesCommentsInFileViewsLeaveOutTheirValuesAndDiffLinesAndKeepTheirPlaces() throws {
        let entry = ReviewEntry(repo: "/tmp/one", review: reviewID, sentID: nil, comments: try partReview().comments)

        #expect(try CLI.reviewsJSON([entry], quotingLines: false) == #"{"reviews":[{"comments":["#
            + #"{"file":"budget.xlsx","number":1,"range":"B4:C5","sheet":"Budget","side":"new","text":"Fix the totals.","uncommitted":true},"#
            + #"{"file":"prices.json","lines":{"end":7,"side":"new","start":7},"#
            + #""number":2,"setting":["plans",1,"price"],"side":"new","text":"Undo this change.","uncommitted":true},"#
            + #"{"cell":3,"cellId":"c1f5","file":"a.ipynb","number":3,"quote":"import pandas","side":"new","text":"Why?","uncommitted":true},"#
            + #"{"file":"a.docx","number":4,"paragraph":12,"quote":"every paw","side":"old","text":"Keep this change.","uncommitted":true},"#
            + #"{"file":"a.pdf","number":5,"pdfPage":3,"side":"new","text":"Too dense.","uncommitted":true},"#
            + #"{"file":"deck.pptx","number":6,"side":"new","slide":4,"text":"Add a chart.","uncommitted":true}],"#
            + #""repo":"/tmp/one","review":"8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F"}],"version":1}"#)
    }

    @Test(arguments: [true, false])
    func aPictureIsPrintedWithItsMarkWithAndWithoutQuotedLines(quotingLines: Bool) throws {
        let entry = ReviewEntry(repo: "/tmp/one", review: reviewID, sentID: nil, comments: try pictureReview().comments)

        #expect(try CLI.reviewsJSON([entry], quotingLines: quotingLines) == #"{"reviews":[{"comments":["#
            + #"{"file":"App.swift","number":1,"picture":{"path":"/tmp/heres/screenshots/b.png","#
            + #""rect":{"height":80,"width":300,"x":40,"y":610}},"text":"This overlaps.","uncommitted":true},"#
            + #"{"file":"App.swift","number":2,"picture":{"path":"/tmp/heres/screenshots/c.png"},"text":"Match this.","uncommitted":true}],"#
            + #""repo":"/tmp/one","review":"8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F"}],"version":1}"#)
    }

    @Test func theUnrepliedCommentsLeaveOutRepliedOnesAddressedOrNotAndKeepThoseOfAnEarlierSend() throws {
        let review = try sentReview([
            reviewComment(1), reviewComment(2, reply: ReviewReply(text: "Done.", addressed: true)),
            reviewComment(3, reply: ReviewReply(text: "It stays: the caller needs it.", addressed: false)), reviewComment(4),
        ], carrying: [4])

        #expect(review.unrepliedComments.map(\.number) == [1, 4])
    }

    @Test func theUnrepliedCommentsLeaveOutThoseSentToACloudSession() throws {
        let review = try sentReview([reviewComment(1), reviewComment(2, session: cloudSession), reviewComment(3)], carrying: [3])

        #expect(review.unrepliedComments.map(\.number) == [1, 3])
    }

    @Test func aSendCarriesOnlyTheCommentsItNamesWithoutThoseSentToACloudSessionSince() throws {
        let review = try sentReview([reviewComment(1), reviewComment(2), reviewComment(3, session: cloudSession)], carrying: [2])

        #expect(review.sentComments.map(\.number) == [2])
    }

    @Test(arguments: [true, false])
    func aCommentSentToACloudSessionPrintsTheSessionWithAndWithoutQuotedLines(quotingLines: Bool) throws {
        let entry = ReviewEntry(repo: "/tmp/one", review: reviewID, sentID: nil, comments: [try reviewComment(1, session: cloudSession)])

        #expect(try CLI.reviewsJSON([entry], quotingLines: quotingLines) == #"{"reviews":[{"comments":[{"file":"src/a.txt","number":1,"#
            + #""session":"session_014DiPZWDErWTsTEXjP4TV2P","text":"Rename this.","uncommitted":true}],"#
            + #""repo":"/tmp/one","review":"8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F"}],"version":1}"#)
    }

    @Test func aReviewWithNoCommentToPrintIsLeftOut() throws {
        let replied = try sentReview([reviewComment(1, reply: ReviewReply(text: "Done.", addressed: true))], carrying: [1])
        let open = try sentReview([reviewComment(1)], carrying: [1])
        let snapshot = SelectionSnapshot(windows: [
            WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: .empty, review: replied),
            WindowSelection(repo: "/tmp/one-side", commonDir: "/tmp/one/.git", report: .empty, review: open),
        ])

        let entries = CLI.reviews(in: snapshot, commonDir: "/tmp/one/.git", comments: \.unrepliedComments)

        #expect(entries == [ReviewEntry(repo: "/tmp/one-side", commonDir: "/tmp/one/.git", review: open.id, sentID: open.sent?.id, comments: open.comments)])
    }

    @Test func onlyThePrintedReviewsSendsAreTaken() async throws {
        let replied = try sentReview([reviewComment(1, reply: ReviewReply(text: "Done.", addressed: true))], carrying: [1])
        let open = try sentReview([reviewComment(1)], carrying: [1])
        try await withStateFolder { state in
            try state.write([
                WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: .empty, review: replied),
                WindowSelection(repo: "/tmp/one-side", commonDir: "/tmp/one/.git", report: .empty, review: open),
            ])

            let entries = CLI.reviews(in: try CLI.readSnapshot(fileURL: state.file), commonDir: "/tmp/one/.git", comments: \.unrepliedComments)
            try CLI.takeReviewSends(entries, folder: state.delivered)

            #expect(try CLI.takeSend(#require(replied.sent?.id), folder: state.delivered) == true)
            #expect(try CLI.takeSend(#require(open.sent?.id), folder: state.delivered) == false)
        }
    }

    @Test func quotedLinesAreKeptWhenTheReviewsFitTheLimit() throws {
        let entries = [ReviewEntry(repo: "/tmp/one", review: reviewID, sentID: nil, comments: try printedReview().comments)]
        let quoted = try CLI.reviewsJSON(entries)

        #expect(try CLI.reviewsJSON(entries, instructions: nil, within: quoted.utf16.count, quotingLines: true) == quoted)
    }

    @Test func quotedLinesAreDroppedPastTheLimitOrWhenTurnedOff() throws {
        let entries = [ReviewEntry(repo: "/tmp/one", review: reviewID, sentID: nil, comments: try printedReview().comments)]
        let quoted = try CLI.reviewsJSON(entries), unquoted = try CLI.reviewsJSON(entries, quotingLines: false)

        #expect(try CLI.reviewsJSON(entries, instructions: nil, within: quoted.utf16.count - 1, quotingLines: true) == unquoted)
        #expect(try CLI.reviewsJSON(entries, instructions: nil, within: 25_000, quotingLines: false) == unquoted)
    }

    @Test func reviewsOverTheLimitEvenWithoutQuotedLinesPrintWhole() throws {
        let comments = try (1...10).map { try reviewComment($0, quoting: 1, text: String(repeating: "x", count: 2_000)) }
        let entries = [ReviewEntry(repo: "/tmp/one", review: reviewID, sentID: nil, comments: comments)]

        let printed = try CLI.reviewsJSON(entries, instructions: nil, within: 6_000, quotingLines: true)

        #expect(printed == (try CLI.reviewsJSON(entries, quotingLines: false)))
        #expect(printed.utf16.count > 6_000)
    }

    @Test func theInstructionsComeFirstUnderSortedKeys() throws {
        let entry = ReviewEntry(repo: "/tmp/one", review: reviewID, sentID: nil, comments: [try reviewComment(1)])

        let printed = try CLI.reviewsJSON([entry], instructions: "Reply in plain words.")

        #expect(printed.hasPrefix(#"{"instructions":"Reply in plain words.","reviews":[{"comments":"#))
        #expect(printed.hasSuffix(#""version":1}"#))
    }

    @Test func withoutInstructionsOrWithoutReviewsTheFieldIsLeftOut() throws {
        let entry = ReviewEntry(repo: "/tmp/one", review: reviewID, sentID: nil, comments: [try reviewComment(1)])

        #expect(try CLI.reviewsJSON([entry], instructions: nil) == (try CLI.reviewsJSON([entry])))
        #expect(try CLI.reviewsJSON([], instructions: "Reply in plain words.") == #"{"reviews":[],"version":1}"#)
    }

    @Test func theInstructionsCountTowardTheLimitSoQuotedLinesThatFitWithoutThemAreDropped() throws {
        let entries = [ReviewEntry(repo: "/tmp/one", review: reviewID, sentID: nil, comments: try printedReview().comments)]
        let limit = try CLI.reviewsJSON(entries).utf16.count

        let printed = try CLI.reviewsJSON(entries, instructions: "Reply in plain words.", within: limit, quotingLines: true)

        #expect(printed == (try CLI.reviewsJSON(entries, instructions: "Reply in plain words.", quotingLines: false)))
    }

    @Test func reviewsOverTheLimitWithoutQuotedLinesKeepTheirInstructions() throws {
        let comments = try (1...10).map { try reviewComment($0, quoting: 1, text: String(repeating: "x", count: 2_000)) }
        let entries = [ReviewEntry(repo: "/tmp/one", review: reviewID, sentID: nil, comments: comments)]

        let printed = try CLI.reviewsJSON(entries, instructions: "Reply in plain words.", within: 6_000, quotingLines: true)

        #expect(printed == (try CLI.reviewsJSON(entries, instructions: "Reply in plain words.", quotingLines: false)))
    }

    @Test func takingMarksEachPrintedWindowsSendReviewDelivered() async throws {
        try await withStateFolder { state in
            let first = try sentReview([reviewComment(1)], carrying: [1]), second = try sentReview([reviewComment(1)], carrying: [1])
            let entries = [first, second].map { ReviewEntry(repo: "/tmp/one", review: $0.id, sentID: $0.sent?.id, comments: $0.comments) }

            try CLI.takeReviewSends(entries, folder: state.delivered)

            #expect(try [first, second].map { try CLI.takeSend(#require($0.sent?.id), folder: state.delivered) } == [false, false])
        }
    }

    @Test func aSecondRunPrintsTheReviewsAgainAndTakesWithoutError() async throws {
        try await withStateFolder { state in
            try state.write([
                WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: .empty, review: try sentReview([reviewComment(1)], carrying: [1])),
            ])

            var outputs: [String] = []
            for _ in 0..<2 {
                let entries = CLI.reviews(in: try CLI.readSnapshot(fileURL: state.file), commonDir: "/tmp/one/.git", comments: \.comments)
                var output = ""
                try CLI.printReviews(entries, instructions: nil, to: &output)
                try CLI.takeReviewSends(entries, folder: state.delivered)
                outputs.append(output)
            }

            #expect(outputs[0].contains(#""number":1"#))
            #expect(outputs[1] == outputs[0])
        }
    }
}

private let reviewID = UUID(uuidString: "8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F")!

private func printedReview() throws -> Review {
    let json = #"{"id":"8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F","comments":["#
        + #"{"number":1,"uncommitted":true,"file":"src/a.txt","lines":{"side":"new","start":4,"end":4},"#
        + #""diffLines":[{"kind":"+","old":null,"new":4,"text":"let total = 0"}],"text":"Rename this.","reply":{"text":"Renamed it.","addressed":true}},"#
        + #"{"number":2,"uncommitted":true,"file":"src/a.txt","text":"Add a test."}]}"#
    return try JSONDecoder().decode(Review.self, from: Data(json.utf8))
}

private func renderedReview() throws -> Review {
    let json = #"{"id":"8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F","comments":["#
        + #"{"number":1,"uncommitted":true,"file":"README.md","lines":{"side":"old","start":3,"end":3},"#
        + #""diffLines":[{"kind":"-","old":3,"new":null,"text":"Care for every pet"}],"quote":"Care for every pet","side":"old","#
        + #""screenshot":"/tmp/heres/screenshots/a.png","text":"Undo this change."},"#
        + #"{"number":2,"uncommitted":true,"file":"index.html","lines":{"side":"new","start":12,"end":14},"quote":"Care for every paw","side":"new","#
        + #""page":"/about/","element":{"path":"main > h1","html":"<h1 class=\"title\">"},"text":"Make this friendlier."}]}"#
    return try JSONDecoder().decode(Review.self, from: Data(json.utf8))
}

private func pictureReview() throws -> Review {
    let json = #"{"id":"8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F","comments":["#
        + #"{"number":1,"uncommitted":true,"file":"App.swift","picture":{"path":"/tmp/heres/screenshots/b.png","#
        + #""rect":{"x":40,"y":610,"width":300,"height":80}},"text":"This overlaps."},"#
        + #"{"number":2,"uncommitted":true,"file":"App.swift","picture":{"path":"/tmp/heres/screenshots/c.png"},"text":"Match this."}]}"#
    return try JSONDecoder().decode(Review.self, from: Data(json.utf8))
}

private func partReview() throws -> Review {
    let json = #"{"id":"8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F","comments":["#
        + #"{"number":1,"uncommitted":true,"file":"budget.xlsx","sheet":"Budget","range":"B4:C5","values":[["Cats","12"],["Dogs","14"]],"side":"new","#
        + #""text":"Fix the totals."},"#
        + #"{"number":2,"uncommitted":true,"file":"prices.json","lines":{"side":"new","start":7,"end":7},"#
        + #""diffLines":[{"kind":"+","old":null,"new":7,"text":"price: 9"}],"setting":["plans",1,"price"],"side":"new","text":"Undo this change."},"#
        + #"{"number":3,"uncommitted":true,"file":"a.ipynb","cell":3,"cellId":"c1f5","quote":"import pandas","side":"new","text":"Why?"},"#
        + #"{"number":4,"uncommitted":true,"file":"a.docx","paragraph":12,"quote":"every paw","side":"old","text":"Keep this change."},"#
        + #"{"number":5,"uncommitted":true,"file":"a.pdf","pdfPage":3,"side":"new","text":"Too dense."},"#
        + #"{"number":6,"uncommitted":true,"file":"deck.pptx","slide":4,"side":"new","text":"Add a chart."}]}"#
    return try JSONDecoder().decode(Review.self, from: Data(json.utf8))
}

let cloudSession = "session_014DiPZWDErWTsTEXjP4TV2P"

func reviewComment(
    _ number: Int, quoting count: Int = 0, lineText: String = "let total = 0", text: String = "Rename this.", reply: ReviewReply? = nil,
    session: String? = nil
) throws -> ReviewComment {
    let items = (0..<count).map { index in
        JSONValue.object(["kind": .string("+"), "old": .null, "new": .number(Double(index + 1)), "text": .string(lineText)])
    }
    let diffLines = try SelectionReport(params: ["lines": .array(items), "truncated": .bool(false)]).lines
    let lines = count == 0 ? nil : try LineRange(side: .new, start: 1, end: count)
    let anchor = try NoteAnchor(commit: nil, uncommitted: true, base: nil, file: RepoPath("src/a.txt"), lines: lines)
    return try ReviewComment(
        number: number, anchor: anchor, diffLines: diffLines, text: text, reply: reply, session: session.map { raw in try CloudSession(raw) })
}

func sentReview(_ comments: [ReviewComment], carrying numbers: [Int], id: UUID = UUID(), at: Date = Date(timeIntervalSince1970: 1_796_133_802)) throws -> Review {
    try Review(id: id, comments: comments, sent: SentReview(id: UUID(), at: at, comments: numbers))
}
