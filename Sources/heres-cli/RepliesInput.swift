import Foundation
import GitCore

/// `heres review reply`'s input as typed, every field checked.
struct RepliesInput: Equatable {
    let review: UUID
    let replies: [ReviewReplies.Reply]
}

extension CLI {
    /// Decodes the input; throws naming the place of the first mistake, such as `replies[1].text`.
    static func decodeReplies(_ data: Data) throws(NotesInputError) -> RepliesInput {
        try decodeReplies(try inputObject(data))
    }

    /// Decodes `heres review reply`'s input object, as `decodeReplies(_: Data)` does after reading it.
    static func decodeReplies(_ object: [String: JSONValue]) throws(NotesInputError) -> RepliesInput {
        let set = InputFields(values: object, prefix: "")
        try set.rejectUnknownKeys(["review", "replies"], of: "a reply set")
        guard let rawID = try set.string("review") else { throw set.mistake("review", "is missing") }
        guard let review = UUID(uuidString: rawID) else { throw set.mistake("review", "expected a UUID") }
        guard set.isPresent("replies") else { throw set.mistake("replies", "is missing") }
        guard case .array(let items) = object["replies"] else { throw set.mistake("replies", "expected an array of replies") }
        guard (1...ReviewReplies.maxReplies).contains(items.count) else {
            throw set.mistake("replies", "expected 1 to \(ReviewReplies.maxReplies) replies, not \(items.count)")
        }
        var replies: [ReviewReplies.Reply] = [], numbers: Set<Int> = []
        for (index, item) in items.enumerated() {
            guard case .object(let values) = item else { throw NotesInputError(message: "replies[\(index)]: expected an object") }
            let reply = try decodeReply(InputFields(values: values, prefix: "replies[\(index)]."))
            if !numbers.insert(reply.comment).inserted {
                throw NotesInputError(message: "replies[\(index)].comment: repeats comment \(reply.comment)")
            }
            replies.append(reply)
        }
        return RepliesInput(review: review, replies: replies)
    }

    /// Finds the window holding the review and checks each reply names a comment it sent; returns the window's repo.
    static func checkReplies(_ input: RepliesInput, in snapshot: SelectionSnapshot) throws(CLIError) -> String {
        let id = input.review.uuidString
        guard let window = snapshot.windows.first(where: { $0.review?.id == input.review }), let review = window.review else {
            throw CLIError("The review \(id) isn't open in Heres; the user may have closed it.")
        }
        for (index, reply) in input.replies.enumerated() where !review.comments.contains(where: { $0.number == reply.comment }) {
            throw CLIError("replies[\(index)].comment: \(reply.comment) isn't a comment sent in review \(id).")
        }
        return window.repo
    }

    private static func decodeReply(_ reply: InputFields) throws(NotesInputError) -> ReviewReplies.Reply {
        try reply.rejectUnknownKeys(["comment", "text", "addressed"], of: "a reply")
        guard reply.isPresent("comment") else { throw reply.mistake("comment", "is missing") }
        guard case .number(let raw) = reply.values["comment"], let comment = Int(exactly: raw), comment >= 1 else {
            throw reply.mistake("comment", "expected a whole number from 1")
        }
        guard let text = try reply.string("text") else { throw reply.mistake("text", "is missing") }
        guard reply.isPresent("addressed") else { throw reply.mistake("addressed", "is missing") }
        guard case .bool(let addressed) = reply.values["addressed"] else { throw reply.mistake("addressed", "expected true or false") }
        let answer = try reply.checking("text") { () throws(GitError) in try ReviewReply(text: text, addressed: addressed) }
        return ReviewReplies.Reply(comment: comment, reply: answer)
    }
}
