/// A commit or object id, validated as 4 to 64 lowercase hexadecimal characters.
public struct CommitHash: Sendable, Hashable {
    private static let hexDigits = Set("0123456789abcdef".utf8)

    public let value: String

    public init(_ raw: String) throws(GitError) {
        guard (4...64).contains(raw.utf8.count), raw.utf8.allSatisfy(Self.hexDigits.contains) else {
            throw .invalidRequest(field: "hash", reason: "expected 4 to 64 lowercase hexadecimal characters")
        }
        value = raw
    }
}

/// A full ref name under `refs/heads/`, `refs/remotes/` or `refs/tags/`, validated so git can only read it as one ref.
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

/// A path relative to the repo's top level: non-empty, without NUL and without a leading `/`.
public struct RepoPath: Sendable, Hashable {
    public let value: String

    public init(_ raw: String) throws(GitError) {
        func reject(_ reason: String) -> GitError { .invalidRequest(field: "path", reason: reason) }
        if raw.isEmpty { throw reject("is empty") }
        if raw.contains("\u{0}") { throw reject("contains NUL") }
        if raw.hasPrefix("/") { throw reject("expected a path relative to the repository root") }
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

/// The side a commit's changes are compared against: one of its parents, or the empty tree for a root commit.
public enum Parent: Sendable, Hashable {
    case commit(CommitHash)
    case emptyTree
}

/// The commits a log lists: all branches, remotes and tags; HEAD only; or one ref.
public enum LogScope: Sendable, Hashable {
    case all, head, ref(RefName)
}
