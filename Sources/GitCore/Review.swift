import Foundation

/// The agent's latest reply to a comment: its text, and whether the comment was addressed.
public struct ReviewReply: Sendable, Equatable {
    public let text: String
    public let addressed: Bool

    /// Validates the text with `Note.checkText`.
    public init(text: String, addressed: Bool) throws(GitError) {
        try Note.checkText(text)
        self.text = text
        self.addressed = addressed
    }
}

/// A comment's element on a website page: a CSS selector and the start of its HTML.
public struct ReviewElement: Sendable, Equatable {
    public let path: String
    public let html: String

    /// Validates each as 1 to `ReviewComment.maxElementField` UTF-16 code units, not blank.
    public init(path: String, html: String) throws(GitError) {
        try ReviewComment.check(path, field: "path", limit: ReviewComment.maxElementField)
        try ReviewComment.check(html, field: "html", limit: ReviewComment.maxElementField)
        self.path = path
        self.html = html
    }
}

/// A sent comment: its number, its place, the diff lines it quotes, what the user saw in a rendered view, its text, and the agent's reply.
public struct ReviewComment: Sendable, Encodable, Equatable {
    /// The most UTF-16 code units a quote has.
    public static let maxQuote = 1_000
    /// The most UTF-16 code units of an element's path and of its HTML.
    public static let maxElementField = 500
    /// The most characters of a screenshot's path.
    public static let maxScreenshotPath = 1_024

    public let number: Int
    /// Where the comment is: always on a file, and on lines when it quotes diff lines or, on a page comment, at its element's tag.
    public let anchor: NoteAnchor
    public let diffLines: [SelectionReport.Line]
    public let text: String
    public let reply: ReviewReply?
    /// The text the user selected or pinned in a rendered view, whitespace runs as one space.
    public let quote: String?
    /// The version the user saw: `old` for deleted text or the Before page.
    public let side: LineRange.Side?
    /// The website address the comment was made on: its path and query.
    public let page: String?
    public let element: ReviewElement?
    /// The absolute path of a PNG of what the user saw.
    public let screenshot: String?

    /// Validates a number from 1, a file, 1 to `SelectionReport.maxLines` quoted lines with lines, the text with `Note.checkText`, and the rendered fields.
    public init(
        number: Int, anchor: NoteAnchor, diffLines: [SelectionReport.Line], text: String, reply: ReviewReply?, quote: String? = nil,
        side: LineRange.Side? = nil, page: String? = nil, element: ReviewElement? = nil, screenshot: String? = nil
    ) throws(GitError) {
        if number < 1 { throw .invalidRequest(field: "number", reason: "expected 1 or more") }
        if anchor.file == nil { throw .invalidRequest(field: "file", reason: "is required for a comment") }
        if anchor.lines == nil, !diffLines.isEmpty { throw .invalidRequest(field: "diffLines", reason: "requires lines") }
        // a page comment's lines are its element's tag, found in the file rather than quoted from the diff
        if anchor.lines != nil, diffLines.isEmpty, page == nil { throw .invalidRequest(field: "diffLines", reason: "is required with lines") }
        if diffLines.count > SelectionReport.maxLines {
            throw .invalidRequest(field: "diffLines", reason: "has more than \(SelectionReport.maxLines) lines")
        }
        try Note.checkText(text)
        if let quote { try Self.check(quote, field: "quote", limit: Self.maxQuote) }
        try Self.checkSide(side, lines: anchor.lines, needed: quote != nil || element != nil || page != nil)
        if let page { try Self.checkPage(page) }
        if element != nil, page == nil { throw .invalidRequest(field: "element", reason: "requires a page") }
        if let screenshot { try Self.checkScreenshot(screenshot) }
        self.number = number
        self.anchor = anchor
        self.diffLines = diffLines
        self.text = text
        self.reply = reply
        self.quote = quote
        self.side = side
        self.page = page
        self.element = element
        self.screenshot = screenshot
    }

    public func encode(to encoder: any Encoder) throws {
        try coded.encode(to: encoder)
    }

    /// Rejects a value that is blank or longer than `limit` UTF-16 code units, naming `field`.
    static func check(_ value: String, field: String, limit: Int) throws(GitError) {
        if value.allSatisfy(\.isWhitespace) { throw .invalidRequest(field: field, reason: "is blank") }
        if value.utf16.count > limit { throw .invalidRequest(field: field, reason: "is longer than \(limit) UTF-16 code units") }
    }

    private static func checkSide(_ side: LineRange.Side?, lines: LineRange?, needed: Bool) throws(GitError) {
        guard let side else {
            if needed { throw .invalidRequest(field: "side", reason: "is required with a quote, an element or a page") }
            return
        }
        if !needed { throw .invalidRequest(field: "side", reason: "requires a quote, an element or a page") }
        if let lines, lines.side != side { throw .invalidRequest(field: "side", reason: "differs from the side of lines") }
    }

    private static func checkPage(_ page: String) throws(GitError) {
        guard page.hasPrefix("/") else { throw .invalidRequest(field: "page", reason: "expected an address starting with /") }
        if page.count > BridgeRequest.previewAddressLimit {
            throw .invalidRequest(field: "page", reason: "is longer than \(BridgeRequest.previewAddressLimit) characters")
        }
    }

    private static func checkScreenshot(_ path: String) throws(GitError) {
        guard path.hasPrefix("/") else { throw .invalidRequest(field: "screenshot", reason: "expected an absolute path") }
        guard path.hasSuffix(".png") else { throw .invalidRequest(field: "screenshot", reason: "expected a path ending in .png") }
        if path.count > maxScreenshotPath { throw .invalidRequest(field: "screenshot", reason: "is longer than \(maxScreenshotPath) characters") }
    }
}

/// A Send Review: its id, when it was sent, and the numbers of the comments it carried.
public struct SentReview: Sendable, Equatable {
    public let id: UUID
    public let at: Date
    public let comments: [Int]

    /// Validates at least one comment number, without repeats.
    public init(id: UUID, at: Date, comments: [Int]) throws(GitError) {
        try Self.check(comments, field: "comments")
        self.id = id
        self.at = at
        self.comments = comments
    }

    static func check(_ numbers: [Int], field: String) throws(GitError) {
        if numbers.isEmpty { throw .invalidRequest(field: field, reason: "expected at least one comment number") }
        var seen: Set<Int> = []
        if let repeated = numbers.first(where: { !seen.insert($0).inserted }) { throw .invalidRequest(field: field, reason: "repeats comment \(repeated)") }
    }
}

/// A window's review: its id, the comments sent so far, numbered 1 to N, and the latest Send Review.
public struct Review: Sendable, Codable, Equatable {
    public static let maxComments = 100

    public let id: UUID
    public let comments: [ReviewComment]
    public let sent: SentReview?

    /// Validates 1 to `maxComments` comments numbered 1 to N in order, and a Send naming only their numbers.
    public init(id: UUID, comments: [ReviewComment], sent: SentReview?) throws(GitError) {
        if comments.isEmpty { throw .invalidRequest(field: "comments", reason: "expected at least one comment") }
        if comments.count > Self.maxComments { throw .invalidRequest(field: "comments", reason: "has more than \(Self.maxComments) comments") }
        if let index = comments.indices.first(where: { comments[$0].number != $0 + 1 }) {
            throw .invalidRequest(field: "comments[\(index)].number", reason: "expected \(index + 1)")
        }
        if let sent { try Self.checkSent(sent.comments, count: comments.count, field: "sent.comments") }
        self.id = id
        self.comments = comments
        self.sent = sent
    }

    /// Rejects the numbers of a Send that are none, repeated or not among a review's `count` comments, naming `field`.
    static func checkSent(_ numbers: [Int], count: Int, field: String) throws(GitError) {
        try SentReview.check(numbers, field: field)
        if let missing = numbers.first(where: { $0 < 1 || $0 > count }) {
            throw .invalidRequest(field: field, reason: "names comment \(missing), which the review doesn't have")
        }
    }
}

/// An agent's replies to a review's comments, handed from the CLI to the app as a note set is.
public struct ReviewReplies: Sendable, Codable, Equatable {
    public static let version = 1
    public static let maxReplies = 100

    /// A reply to the comment numbered `comment`.
    public struct Reply: Sendable, Equatable {
        public let comment: Int
        public let reply: ReviewReply

        public init(comment: Int, reply: ReviewReply) {
            self.comment = comment
            self.reply = reply
        }
    }

    public let review: UUID
    public let replies: [Reply]

    /// Validates 1 to `maxReplies` replies, to distinct comment numbers from 1.
    public init(review: UUID, replies: [Reply]) throws(GitError) {
        if replies.isEmpty { throw .invalidRequest(field: "replies", reason: "expected at least one reply") }
        if replies.count > Self.maxReplies { throw .invalidRequest(field: "replies", reason: "has more than \(Self.maxReplies) replies") }
        var seen: Set<Int> = []
        for (index, reply) in replies.enumerated() {
            if reply.comment < 1 { throw .invalidRequest(field: "replies[\(index)].comment", reason: "expected 1 or more") }
            if !seen.insert(reply.comment).inserted { throw .invalidRequest(field: "replies[\(index)].comment", reason: "repeats comment \(reply.comment)") }
        }
        self.review = review
        self.replies = replies
    }

    /// The folder of replies handed to the app, beside a state file.
    public static func folder(besides fileURL: URL) -> URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("replies", isDirectory: true)
    }

    /// Writes the replies to `<UUID>.json` under a new UUID in `folder`, creating the folder, and returns the UUID.
    public func write(to folder: URL) throws(GitError) -> UUID {
        try HandoffFiles.write(self, to: folder, field: "replies", name: "reply set")
    }

    /// Reads the replies written under `id` and deletes their file, valid or not; throws when it is missing, unreadable, of another version or invalid.
    public static func take(_ id: UUID, from folder: URL) throws(GitError) -> ReviewReplies {
        try ReviewReplies(coded: HandoffFiles.take(id, from: folder, field: "replies", name: "reply set"))
    }

    /// Deletes the file written under `id`, when there is one.
    public static func discard(_ id: UUID, from folder: URL) throws(GitError) {
        try HandoffFiles.discard(id, from: folder, field: "replies")
    }

    /// Removes `folder` and the replies in it; a missing folder is fine.
    public static func removeFolder(_ folder: URL) throws(GitError) {
        try HandoffFiles.removeFolder(folder, field: "replies")
    }
}

extension ReviewComment {
    private static let keys: Set = [
        "number", "commit", "uncommitted", "base", "file", "lines", "diffLines", "quote", "side", "page", "element", "screenshot", "text", "reply",
    ]
    private static let elementKeys: Set = ["path", "html"]
    private static let replyKeys: Set = ["text", "addressed"]

    /// The coded form: the number, the place as a navigation gives it, the quoted lines when there are any, the rendered fields, the text and the reply.
    var coded: JSONValue {
        var object = BridgeReply.place(commit: anchor.commit, uncommitted: anchor.uncommitted, base: anchor.base, file: anchor.file, lines: anchor.lines)
        object["number"] = .number(Double(number))
        if !diffLines.isEmpty { object["diffLines"] = .array(diffLines.map(\.coded)) }
        if let quote { object["quote"] = .string(quote) }
        if let side { object["side"] = .string(side.rawValue) }
        if let page { object["page"] = .string(page) }
        if let element { object["element"] = .object(["path": .string(element.path), "html": .string(element.html)]) }
        if let screenshot { object["screenshot"] = .string(screenshot) }
        object["text"] = .string(text)
        if let reply { object["reply"] = .object(["text": .string(reply.text), "addressed": .bool(reply.addressed)]) }
        return .object(object)
    }

    /// Reads the coded form, rejecting unknown keys and broken rules, naming fields after the params' prefix.
    init(coded params: Params) throws(GitError) {
        try params.rejectingUnknownKeys(Self.keys)
        let number = try params.integer("number")
        let commit = try params.fullHash("commit"), base = try params.fullHash("base")
        let uncommitted = params.isPresent("uncommitted") ? try params.bool("uncommitted") : false
        let file = params.isPresent("file") ? try params.path("file") : nil
        let lines = try params.optionalObject("lines").map { (object) throws(GitError) in
            try params.lineRange(Params(values: object, prefix: params.field("lines.")))
        }
        let diffLines = params.isPresent("diffLines") ? try params.lines("diffLines", strict: true) : []
        let quote = params.isPresent("quote") ? try params.string("quote") : nil
        let side = params.isPresent("side") ? try params.side("side") : nil
        let page = params.isPresent("page") ? try params.string("page") : nil
        let element = try params.optionalObject("element").map { (object) throws(GitError) in
            let element = Params(values: object, prefix: params.field("element."))
            try element.rejectingUnknownKeys(Self.elementKeys)
            let path = try element.string("path"), html = try element.string("html")
            return try element.prefixingFields { () throws(GitError) in try ReviewElement(path: path, html: html) }
        }
        let screenshot = params.isPresent("screenshot") ? try params.string("screenshot") : nil
        let text = try params.string("text")
        let reply = try params.optionalObject("reply").map { (object) throws(GitError) in
            let reply = Params(values: object, prefix: params.field("reply."))
            try reply.rejectingUnknownKeys(Self.replyKeys)
            let text = try reply.string("text"), addressed = try reply.bool("addressed")
            return try reply.prefixingFields { () throws(GitError) in try ReviewReply(text: text, addressed: addressed) }
        }
        self = try params.prefixingFields { () throws(GitError) in
            try ReviewComment(
                number: number, anchor: NoteAnchor(commit: commit, uncommitted: uncommitted, base: base, file: file, lines: lines), diffLines: diffLines,
                text: text, reply: reply, quote: quote, side: side, page: page, element: element, screenshot: screenshot
            )
        }
    }
}

extension SelectionReport.Line {
    /// The line as `SelectionReport` encodes it: `{kind, old, new, text}`, null on the side that lacks a number.
    var coded: JSONValue {
        .object([
            "kind": .string(kind.rawValue), "old": old.map { .number(Double($0)) } ?? .null, "new": new.map { .number(Double($0)) } ?? .null,
            "text": .string(text),
        ])
    }
}

extension Review {
    private static let keys: Set = ["id", "comments", "sent"]
    private static let sentKeys: Set = ["id", "at", "comments"]

    /// Reads the coded form strictly; throws `DecodingError` with the message of the rule the input breaks.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.singleValueContainer().decode([String: JSONValue].self)
        do throws(GitError) {
            try self.init(coded: Params(values: values))
        } catch {
            guard case .failure(_, let message) = BridgeReply(error) else { throw error }
            throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: decoder.codingPath, debugDescription: message))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        try coded.encode(to: encoder)
    }

    /// The coded form: the id, the comments' coded forms, and the Send with its id, its time as an ISO 8601 UTC time with whole seconds, and its numbers.
    var coded: JSONValue {
        var object: [String: JSONValue] = ["id": .string(id.uuidString), "comments": .array(comments.map(\.coded))]
        if let sent {
            object["sent"] = .object([
                "id": .string(sent.id.uuidString), "at": .string(sent.at.formatted(.iso8601)), "comments": .array(sent.comments.map { .number(Double($0)) }),
            ])
        }
        return .object(object)
    }

    /// Reads the coded form, rejecting unknown keys and broken rules, naming fields as `comments[<index>].<field>` after the params' prefix.
    init(coded params: Params) throws(GitError) {
        try params.rejectingUnknownKeys(Self.keys)
        let id = try params.uuid("id")
        guard params.isPresent("comments") else { throw .invalidRequest(field: params.field("comments"), reason: "is missing") }
        guard case .array(let items) = params.values["comments"] else {
            throw .invalidRequest(field: params.field("comments"), reason: "expected an array of comments")
        }
        var comments: [ReviewComment] = []
        for (index, item) in items.enumerated() {
            let field = params.field("comments[\(index)]")
            guard case .object(let object) = item else { throw .invalidRequest(field: field, reason: "expected an object") }
            comments.append(try ReviewComment(coded: Params(values: object, prefix: field + ".")))
        }
        let sent = try params.optionalObject("sent").map { (object) throws(GitError) in
            let sent = Params(values: object, prefix: params.field("sent."))
            try sent.rejectingUnknownKeys(Self.sentKeys)
            let id = try sent.uuid("id"), time = try sent.string("at")
            guard let at = try? Date(time, strategy: .iso8601) else {
                throw .invalidRequest(field: sent.field("at"), reason: "expected an ISO 8601 UTC time such as 2026-12-01T14:03:22Z")
            }
            let numbers = try sent.commentNumbers("comments")
            return try sent.prefixingFields { () throws(GitError) in try SentReview(id: id, at: at, comments: numbers) }
        }
        self = try params.prefixingFields { () throws(GitError) in try Review(id: id, comments: comments, sent: sent) }
    }
}

extension ReviewReplies {
    private static let keys: Set = ["version", "review", "replies"]
    private static let replyKeys: Set = ["comment", "text", "addressed"]

    /// Reads the coded form strictly; throws `DecodingError` with the message of the rule the input breaks.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.singleValueContainer().decode([String: JSONValue].self)
        do throws(GitError) {
            try self.init(coded: values)
        } catch {
            guard case .failure(_, let message) = BridgeReply(error) else { throw error }
            throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: decoder.codingPath, debugDescription: message))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var object = batch
        object["version"] = .number(Double(Self.version))
        try JSONValue.object(object).encode(to: encoder)
    }

    /// The review and its replies, `{review, replies: [{comment, text, addressed}]}`, as `takeReplies` gives them.
    var batch: [String: JSONValue] {
        let replies = replies.map { reply in
            JSONValue.object(["comment": .number(Double(reply.comment)), "text": .string(reply.reply.text), "addressed": .bool(reply.reply.addressed)])
        }
        return ["review": .string(review.uuidString), "replies": .array(replies)]
    }

    /// Reads the coded form, rejecting unknown keys, another version and broken rules, naming fields as `replies[<index>].<field>`.
    init(coded values: [String: JSONValue]) throws(GitError) {
        let params = Params(values: values)
        let version = try params.integer("version")
        guard version == Self.version else { throw .invalidRequest(field: "version", reason: "\(version) isn't one this version of Heres reads") }
        try params.rejectingUnknownKeys(Self.keys)
        let review = try params.uuid("review")
        guard params.isPresent("replies") else { throw .invalidRequest(field: "replies", reason: "is missing") }
        guard case .array(let items) = values["replies"] else { throw .invalidRequest(field: "replies", reason: "expected an array of replies") }
        var replies: [Reply] = []
        for (index, item) in items.enumerated() {
            guard case .object(let object) = item else { throw .invalidRequest(field: "replies[\(index)]", reason: "expected an object") }
            let reply = Params(values: object, prefix: "replies[\(index)].")
            try reply.rejectingUnknownKeys(Self.replyKeys)
            let comment = try reply.integer("comment"), text = try reply.string("text"), addressed = try reply.bool("addressed")
            let answer = try reply.prefixingFields { () throws(GitError) in try ReviewReply(text: text, addressed: addressed) }
            replies.append(Reply(comment: comment, reply: answer))
        }
        try self.init(review: review, replies: replies)
    }
}

extension Params {
    func uuid(_ name: String) throws(GitError) -> UUID {
        guard let id = UUID(uuidString: try string(name)) else { throw .invalidRequest(field: field(name), reason: "expected a UUID") }
        return id
    }

    func side(_ name: String) throws(GitError) -> LineRange.Side {
        guard let side = LineRange.Side(rawValue: try string(name)) else { throw .invalidRequest(field: field(name), reason: "expected old or new") }
        return side
    }

    func commentNumbers(_ name: String) throws(GitError) -> [Int] {
        guard isPresent(name) else { throw .invalidRequest(field: field(name), reason: "is missing") }
        let expected = GitError.invalidRequest(field: field(name), reason: "expected an array of comment numbers")
        guard case .array(let items) = values[name] else { throw expected }
        return try items.map { (item) throws(GitError) in
            guard case .number(let number) = item, let value = Int(exactly: number) else { throw expected }
            return value
        }
    }
}
