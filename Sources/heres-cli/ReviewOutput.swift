import Foundation
import GitCore

/// One window's review as `heres review` prints it: `{repo, review, comments}`, with its common dir and latest Send Review's id kept unprinted.
struct ReviewEntry: Equatable, Encodable {
    let repo: String
    let commonDir: String?
    let review: UUID
    let sentID: UUID?
    let comments: [ReviewComment]

    init(repo: String, commonDir: String? = nil, review: UUID, sentID: UUID?, comments: [ReviewComment]) {
        self.repo = repo
        self.commonDir = commonDir
        self.review = review
        self.sentID = sentID
        self.comments = comments
    }

    private enum CodingKeys: String, CodingKey {
        case repo, review, comments
    }
}

extension CLI {
    /// The reviews of a repository's windows, matched by common dir, most recently focused first, with the comments `comments` picks, when it picks any.
    static func reviews(in snapshot: SelectionSnapshot, commonDir: String, comments: (Review) -> [ReviewComment]) -> [ReviewEntry] {
        let repo = RepoKey(root: commonDir)
        return reviews(in: snapshot, comments: comments).filter { entry in entry.commonDir.map { RepoKey(root: $0) == repo } == true }
    }

    /// The reviews of every window with a common dir, most recently focused first, with the comments `comments` picks, when it picks any.
    static func reviews(in snapshot: SelectionSnapshot, comments: (Review) -> [ReviewComment]) -> [ReviewEntry] {
        snapshot.windows.compactMap { window in
            guard let review = window.review, let commonDir = window.commonDir else { return nil }
            let picked = comments(review)
            return picked.isEmpty ? nil : ReviewEntry(repo: window.repo, commonDir: commonDir, review: review.id, sentID: review.sent?.id, comments: picked)
        }
    }

    /// The common dir of the most recently focused window whose review has comments `comments` picks; nil when none has.
    static func recentReviewCommonDir(in snapshot: SelectionSnapshot, comments: (Review) -> [ReviewComment]) -> String? {
        reviews(in: snapshot, comments: comments).first?.commonDir
    }

    /// Prints `{"version": 1, "reviews": [...]}`, compact, with sorted keys and plain slashes, budgeted as `reviewsJSON(_:instructions:within:quotingLines:)`.
    static func printReviews(
        _ entries: [ReviewEntry], instructions: String?, within limit: Int = AgentSettings.defaults.sizeLimit, quotingLines: Bool = true,
        to output: inout some TextOutputStream
    ) throws(CLIError) {
        print(try reviewsJSON(entries, instructions: instructions, within: limit, quotingLines: quotingLines), to: &output)
    }

    /// Takes the pending Send Review of each window printed; returns nothing, since printing never waits for it.
    static func takeReviewSends(_ entries: [ReviewEntry], folder: URL) throws(CLIError) {
        for case let id? in entries.map(\.sentID) {
            _ = try takeSend(id, folder: folder)
        }
    }

    /// `heres review`'s JSON, with `instructions` when there are reviews, compact unless `quotingLines`: no `diffLines`, `values` or `element.html`.
    static func reviewsJSON(_ entries: [ReviewEntry], instructions: String? = nil, quotingLines: Bool = true) throws(CLIError) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let instructions = entries.isEmpty ? nil : instructions
        do {
            let data = quotingLines
                ? try encoder.encode(PrintedReviews(instructions: instructions, reviews: entries))
                : try encoder.encode(PrintedReviews(instructions: instructions, reviews: try entries.map(UnquotedEntry.init)))
            return String(decoding: data, as: UTF8.self)
        } catch {
            throw CLIError("The review couldn't be written as JSON: \(error.localizedDescription)")
        }
    }

    /// The reviews in `heres review`'s format: full when `quotingLines` and it fits `limit`, else compact; never drops comments or instructions
    static func reviewsJSON(_ entries: [ReviewEntry], instructions: String?, within limit: Int, quotingLines: Bool) throws(CLIError) -> String {
        if quotingLines {
            let quoted = try reviewsJSON(entries, instructions: instructions)
            if quoted.utf16.count <= limit { return quoted }
        }
        return try reviewsJSON(entries, instructions: instructions, quotingLines: false)
    }
}

extension Review {
    /// The comments its latest Send Review carried, none without one.
    var sentComments: [ReviewComment] {
        guard let sent else { return [] }
        return comments.filter { sent.comments.contains($0.number) }
    }

    /// The comments sent to agents on this Mac still without a reply, from any Send.
    var unrepliedComments: [ReviewComment] {
        comments.filter { $0.reply == nil && $0.session == nil }
    }
}

private struct PrintedReviews<Entry: Encodable>: Encodable {
    let version = 1
    let instructions: String?
    let reviews: [Entry]
}

private struct UnquotedEntry: Encodable {
    let repo: String
    let review: UUID
    let comments: [[String: JSONValue]]

    init(_ entry: ReviewEntry) throws {
        repo = entry.repo
        review = entry.review
        comments = try entry.comments.map { comment in
            var fields = try JSONDecoder().decode([String: JSONValue].self, from: JSONEncoder().encode(comment))
            fields["diffLines"] = nil
            fields["values"] = nil
            if case .object(var element) = fields["element"] {
                element["html"] = nil
                fields["element"] = .object(element)
            }
            return fields
        }
    }
}
