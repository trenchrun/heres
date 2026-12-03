import Foundation
import GitCore
import Testing
@testable import heres_cli

@Suite struct DecodeRepliesTests {
    @Test func theReviewAndItsRepliesAreKeptInOrder() throws {
        let input = try decode(#"""
            {"review": "8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F", "replies": [
              {"comment": 3, "text": "Renamed it to `total`.", "addressed": true},
              {"comment": 1, "text": "It runs once per refresh, so it stays.", "addressed": false}
            ]}
            """#)

        #expect(input == RepliesInput(review: reviewID, replies: [
            ReviewReplies.Reply(comment: 3, reply: try ReviewReply(text: "Renamed it to `total`.", addressed: true)),
            ReviewReplies.Reply(comment: 1, reply: try ReviewReply(text: "It runs once per refresh, so it stays.", addressed: false)),
        ]))
    }

    @Test func aLowercaseReviewIDIsAccepted() throws {
        let input = try decode(#"{"review": "8f0c2d4e-1b2a-4c3d-9e8f-0a1b2c3d4e5f", "replies": [\#(reply(1))]}"#)

        #expect(input.review == reviewID)
    }

    @Test func oneHundredRepliesAreKeptAndOneMoreIsRejected() throws {
        let hundred = (1...100).map(reply).joined(separator: ",")

        #expect(try decode(replies: hundred).replies.count == 100)
        #expect(throws: NotesInputError(message: "replies: expected 1 to 100 replies, not 101")) {
            try decode(replies: hundred + "," + reply(101))
        }
    }

    @Test func textOf2000CodeUnitsIsKeptAnd2001IsRejected() throws {
        // each emoji is two UTF-16 code units
        let kept = String(repeating: "😀", count: 1_000), rejected = kept + "x"

        #expect(try decode(replies: #"{"comment": 1, "text": "\#(kept)", "addressed": true}"#).replies.first?.reply.text == kept)
        #expect(throws: NotesInputError(message: "replies[0].text: is longer than 2000 UTF-16 code units")) {
            try decode(replies: #"{"comment": 1, "text": "\#(rejected)", "addressed": true}"#)
        }
    }

    @Test(arguments: [
        ("{", "isn't valid JSON: Unexpected end of file"),
        (#"[{"comment": 1, "text": "t", "addressed": true}]"#, "expected a JSON object"),
        (#"{"review": "8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F", "replies": [], "title": "t", "colour": "red"}"#,
         "colour: isn't a key of a reply set, which takes review and replies"),
        (#"{"replies": [{"comment": 1, "text": "t", "addressed": true}]}"#, "review: is missing"),
        (#"{"review": 5, "replies": [{"comment": 1, "text": "t", "addressed": true}]}"#, "review: expected a string"),
        (#"{"review": "review-3", "replies": [{"comment": 1, "text": "t", "addressed": true}]}"#, "review: expected a UUID"),
        (#"{"review": "8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F"}"#, "replies: is missing"),
        (#"{"review": "8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F", "replies": null}"#, "replies: is missing"),
        (#"{"review": "8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F", "replies": {"comment": 1}}"#, "replies: expected an array of replies"),
        (#"{"review": "8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F", "replies": []}"#, "replies: expected 1 to 100 replies, not 0"),
        (#"{"review": "8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F", "replies": [3]}"#, "replies[0]: expected an object"),
    ])
    func aMistakeInTheSetNamesItsPlace(json: String, message: String) {
        #expect(throws: NotesInputError(message: message)) { try decode(json) }
    }

    @Test(arguments: [
        (#"{"comment": 2, "text": "t", "addressed": true, "done": true}"#,
         "replies[1].done: isn't a key of a reply, which takes comment, text and addressed"),
        (#"{"text": "t", "addressed": true}"#, "replies[1].comment: is missing"),
        (#"{"comment": "2", "text": "t", "addressed": true}"#, "replies[1].comment: expected a whole number from 1"),
        (#"{"comment": 2.5, "text": "t", "addressed": true}"#, "replies[1].comment: expected a whole number from 1"),
        (#"{"comment": 0, "text": "t", "addressed": true}"#, "replies[1].comment: expected a whole number from 1"),
        (#"{"comment": 1, "text": "t", "addressed": true}"#, "replies[1].comment: repeats comment 1"),
        (#"{"comment": 2, "addressed": true}"#, "replies[1].text: is missing"),
        (#"{"comment": 2, "text": 5, "addressed": true}"#, "replies[1].text: expected a string"),
        (#"{"comment": 2, "text": " \n ", "addressed": true}"#, "replies[1].text: is blank"),
        (#"{"comment": 2, "text": "t"}"#, "replies[1].addressed: is missing"),
        (#"{"comment": 2, "text": "t", "addressed": null}"#, "replies[1].addressed: is missing"),
        (#"{"comment": 2, "text": "t", "addressed": "yes"}"#, "replies[1].addressed: expected true or false"),
    ])
    func aMistakeInAReplyNamesItsPlace(reply: String, message: String) {
        #expect(throws: NotesInputError(message: message)) { try decode(replies: #"{"comment": 1, "text": "fine", "addressed": true}"#, reply) }
    }
}

@Suite struct CheckRepliesTests {
    @Test func theWindowHoldingTheReviewIsFoundAndItsRepoReturned() throws {
        let review = try sentReview([reviewComment(1), reviewComment(2)], carrying: [2], id: reviewID)
        let snapshot = SelectionSnapshot(windows: [
            WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: .empty, review: try sentReview([reviewComment(1)], carrying: [1])),
            WindowSelection(repo: "/tmp/one-side", commonDir: "/tmp/one/.git", report: .empty, review: review),
        ])

        #expect(try CLI.checkReplies(try input(replyingTo: [1, 2]), in: snapshot) == "/tmp/one-side")
    }

    @Test func aReviewNoWindowHoldsIsReportedAsClosed() throws {
        let snapshot = SelectionSnapshot(windows: [
            WindowSelection(repo: "/tmp/one", report: .empty),
            WindowSelection(repo: "/tmp/two", report: .empty, review: try sentReview([reviewComment(1)], carrying: [1])),
        ])

        #expect(throws: CLIError("The review 8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F isn't open in Heres; the user may have closed it.")) {
            try CLI.checkReplies(try input(replyingTo: [1]), in: snapshot)
        }
    }

    @Test func aNumberTheReviewHasntSentIsRejectedWithItsPlace() throws {
        let snapshot = SelectionSnapshot(windows: [
            WindowSelection(repo: "/tmp/one", report: .empty, review: try sentReview([reviewComment(1), reviewComment(2)], carrying: [1, 2], id: reviewID)),
        ])

        #expect(throws: CLIError("replies[1].comment: 3 isn't a comment sent in review 8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F.")) {
            try CLI.checkReplies(try input(replyingTo: [2, 3]), in: snapshot)
        }
    }
}

private let reviewID = UUID(uuidString: "8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F")!

private func decode(_ json: String) throws(NotesInputError) -> RepliesInput {
    try CLI.decodeReplies(Data(json.utf8))
}

private func decode(replies: String...) throws(NotesInputError) -> RepliesInput {
    try decode(#"{"review": "8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F", "replies": [\#(replies.joined(separator: ","))]}"#)
}

private func reply(_ comment: Int) -> String {
    #"{"comment": \#(comment), "text": "Done.", "addressed": true}"#
}

private func input(replyingTo numbers: [Int]) throws -> RepliesInput {
    RepliesInput(review: reviewID, replies: try numbers.map { ReviewReplies.Reply(comment: $0, reply: try ReviewReply(text: "Done.", addressed: true)) })
}
