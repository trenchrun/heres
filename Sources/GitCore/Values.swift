import Foundation

/// A commit or object id, validated as 4 to 64 lowercase hexadecimal characters.
public struct CommitHash: Sendable, Hashable {
    fileprivate static let hexDigits = Set("0123456789abcdef".utf8)

    public let value: String

    public init(_ raw: String) throws(GitError) {
        guard (4...64).contains(raw.utf8.count), raw.utf8.allSatisfy(Self.hexDigits.contains) else {
            throw .invalidRequest(field: "hash", reason: "expected 4 to 64 lowercase hexadecimal characters")
        }
        value = raw
    }
}

/// The code a review's reply lines carry: the first 4 characters of its id, as lowercase hexadecimal.
public struct ReviewCode: Sendable, Hashable {
    public let value: String

    public init(_ raw: String) throws(GitError) {
        guard raw.utf8.count == 4, raw.utf8.allSatisfy(CommitHash.hexDigits.contains) else {
            throw .invalidRequest(field: "code", reason: "expected 4 lowercase hexadecimal characters")
        }
        value = raw
    }
}

/// A claude.ai cloud session's id: `session_` and 10 to 64 ASCII letters and digits.
public struct CloudSession: Sendable, Hashable {
    private static let prefix = "session_"
    private static let characters = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789".utf8)

    public let value: String

    public init(_ raw: String) throws(GitError) {
        let id = raw.utf8.dropFirst(Self.prefix.utf8.count)
        guard raw.hasPrefix(Self.prefix), (10...64).contains(id.count), id.allSatisfy(Self.characters.contains) else {
            throw .invalidRequest(field: "session", reason: "expected session_ and 10 to 64 ASCII letters and digits")
        }
        value = raw
    }

    /// The session's page on claude.ai.
    public var url: URL {
        URL(string: "https://claude.ai/code/" + value)!
    }
}

/// A full ref name under `refs/heads/`, `refs/remotes/` or `refs/tags/`, validated so git can only read it as one ref;
/// GitCore also names Heres' versions under `refs/heres/versions/`.
public struct RefName: Sendable, Hashable {
    private static let prefixes = ["refs/heads/", "refs/remotes/", "refs/tags/"]

    public let value: String

    public init(_ raw: String) throws(GitError) {
        func reject(_ reason: String) -> GitError { .invalidRequest(field: "ref", reason: reason) }
        guard Self.prefixes.contains(where: raw.hasPrefix) else {
            throw reject("expected a full ref name under refs/heads/, refs/remotes/ or refs/tags/")
        }
        if raw.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f }) { throw reject("contains a control character") }
        if raw.contains(" ") { throw reject("contains a space") }
        if raw.contains("..") { throw reject("contains \"..\"") }
        if raw.contains("@{") { throw reject("contains \"@{\"") }
        if raw.hasSuffix("/") { throw reject("ends with \"/\"") }
        if raw.hasSuffix(".lock") { throw reject("ends with \".lock\"") }
        value = raw
    }
}

/// A path relative to the repo's top level: non-empty, without NUL, a leading `/`, or a `.`, `..` or empty component.
public struct RepoPath: Sendable, Hashable {
    public let value: String

    public init(_ raw: String) throws(GitError) {
        func reject(_ reason: String) -> GitError { .invalidRequest(field: "path", reason: reason) }
        if raw.isEmpty { throw reject("is empty") }
        if raw.contains("\u{0}") { throw reject("contains NUL") }
        if raw.hasPrefix("/") { throw reject("expected a path relative to the repository root") }
        for component in raw.split(separator: "/", omittingEmptySubsequences: false) {
            if component.isEmpty { throw reject("contains an empty component") }
            if component == "." || component == ".." { throw reject("contains a \"\(component)\" component") }
        }
        value = raw
    }
}

/// A revision as the user typed it, validated so git can only read it as one revision:
/// non-empty, at most 256 bytes, without NUL, control characters or a leading `-`.
public struct Revision: Sendable, Hashable {
    private static let maxBytes = 256

    public let value: String

    public init(_ raw: String) throws(GitError) {
        func reject(_ reason: String) -> GitError { .invalidRequest(field: "revision", reason: reason) }
        if raw.isEmpty { throw reject("is empty") }
        if raw.utf8.count > Self.maxBytes { throw reject("is longer than \(Self.maxBytes) bytes") }
        if raw.contains("\u{0}") { throw reject("contains NUL") }
        if raw.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f }) { throw reject("contains a control character") }
        if raw.hasPrefix("-") { throw reject("starts with \"-\"") }
        value = raw
    }
}

/// Lines `start` to `end` on one side of a diff: `new` numbers them in the commit, `old` in the compared parent.
public struct LineRange: Sendable, Hashable {
    public enum Side: String, Sendable { case old, new }

    private static let syntax = GitError.invalidRequest(field: "lines", reason: "expected <start>[-<end>] with line numbers from 1, such as 40 or 40-58")

    public let side: Side
    public let start: Int
    public let end: Int

    public init(side: Side, start: Int, end: Int) throws(GitError) {
        guard start >= 1 else { throw Self.syntax }
        guard start <= end else { throw .invalidRequest(field: "lines", reason: "expected a start line no later than the end line") }
        self.side = side
        self.start = start
        self.end = end
    }

    /// Reads `<start>[-<end>]`, as `--lines` and the `lines` URL parameter write it.
    public init(_ text: String, side: Side) throws(GitError) {
        let numbers = text.split(separator: "-", omittingEmptySubsequences: false).map(Self.number)
        guard numbers.count <= 2, let start = numbers[0], let end = numbers[numbers.count - 1] else { throw Self.syntax }
        try self.init(side: side, start: start, end: end)
    }

    /// `<start>`, or `<start>-<end>` when they differ.
    public var text: String { start == end ? "\(start)" : "\(start)-\(end)" }

    private static func number(_ text: Substring) -> Int? {
        guard (1...9).contains(text.utf8.count), text.utf8.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }) else { return nil }
        return Int(text)
    }
}

/// The side a commit's changes are compared against: one of its parents, or the empty tree for a root commit.
public enum Parent: Sendable, Hashable {
    case commit(CommitHash)
    case emptyTree
}

/// The commits a log lists: all branches, remotes and tags; HEAD only; one ref; or a range.
public enum LogScope: Sendable, Hashable {
    /// Branches, remote branches, tags and HEAD, and the commits `heads` reach: other worktrees' detached HEADs.
    case all(heads: [CommitHash])
    case head, ref(RefName)
    /// The commits `head`, or HEAD for nil, has and `base` hasn't.
    case range(base: CommitHash, head: CommitHash?)
}
