import Foundation

/// A repo folder to open in Heres and, optionally, a commit or the uncommitted changes, a file and lines in it, a note set to show, or replies
/// for its window's review; the payload of a `heres://open` URL.
public struct OpenTarget: Sendable, Equatable {
    private static let parameters: Set = ["repo", "commit", "uncommitted", "base", "notes", "replies", "file", "lines", "side", "background"]

    public let folder: URL
    public let commit: CommitHash?
    /// Whether Heres shows the uncommitted changes, in place of a commit.
    public let uncommitted: Bool
    /// The commit the target's commit or uncommitted changes are compared with, in place of the first parent or HEAD; makes the target a range.
    public let base: CommitHash?
    public let file: RepoPath?
    public let lines: LineRange?
    /// The note set handed to the app under this ID in `NoteSet.folder`, shown in place of a commit or the uncommitted changes.
    public let notes: UUID?
    /// The replies handed to the app under this ID in `ReviewReplies.folder`, for the review of the repo's window.
    public let replies: UUID?
    /// Whether Heres shows the target without coming to the front.
    public let background: Bool

    /// Validates a target: an absolute folder URL, full hashes, a commit or uncommitted for a base or file, lines with a file, notes or replies alone.
    public init(
        folder: URL, commit: CommitHash?, uncommitted: Bool = false, base: CommitHash? = nil, file: RepoPath?, lines: LineRange? = nil,
        notes: UUID? = nil, replies: UUID? = nil, background: Bool = false
    ) throws(GitError) {
        guard folder.isFileURL, folder.path.hasPrefix("/") else { throw .invalidRequest(field: "repo", reason: "expected an absolute folder path") }
        if folder.path.contains("\u{0}") { throw .invalidRequest(field: "repo", reason: "contains NUL") }
        if replies != nil, commit != nil || uncommitted || base != nil || notes != nil || file != nil || lines != nil {
            throw .invalidRequest(field: "replies", reason: "can't be used with commit, uncommitted, base, notes, file or lines")
        }
        if notes != nil, commit != nil || uncommitted || base != nil || file != nil || lines != nil {
            throw .invalidRequest(field: "notes", reason: "can't be used with commit, uncommitted, base, file or lines")
        }
        try Self.validatePlace(commit: commit, uncommitted: uncommitted, base: base, file: file, lines: lines)
        self.folder = URL(fileURLWithPath: folder.path, isDirectory: true)
        self.commit = commit
        self.uncommitted = uncommitted
        self.base = base
        self.file = file
        self.lines = lines
        self.notes = notes
        self.replies = replies
        self.background = background
    }

    /// Reads a `heres://open` URL; throws `invalidRequest` naming the URL part or the parameter at fault.
    public init(url: URL) throws(GitError) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false), components.scheme?.lowercased() == AppIdentity.urlScheme else {
            throw .invalidRequest(field: "scheme", reason: "expected \(AppIdentity.urlScheme)")
        }
        guard components.host?.lowercased() == "open" else { throw .invalidRequest(field: "host", reason: "expected open") }
        guard components.percentEncodedPath.isEmpty, components.fragment == nil, components.user == nil, components.password == nil,
              components.port == nil
        else {
            throw .invalidRequest(field: "url", reason: "expected only a query after \(AppIdentity.urlScheme)://open")
        }

        var values: [String: String] = [:]
        // a stray "&" reads as an item without a name or a value
        for item in components.queryItems ?? [] where !item.name.isEmpty || item.value != nil {
            guard Self.parameters.contains(item.name) else {
                throw .invalidRequest(field: item.name, reason: "is not a parameter this version of Heres supports")
            }
            guard values.updateValue(item.value ?? "", forKey: item.name) == nil else {
                throw .invalidRequest(field: item.name, reason: "is given more than once")
            }
        }

        guard let repo = values["repo"] else { throw .invalidRequest(field: "repo", reason: "is missing") }
        if repo.isEmpty { throw .invalidRequest(field: "repo", reason: "is empty") }
        if repo.contains("\u{0}") { throw .invalidRequest(field: "repo", reason: "contains NUL") }
        guard repo.hasPrefix("/") else { throw .invalidRequest(field: "repo", reason: "expected an absolute folder path") }
        let commit = try Self.hash(values, "commit"), base = try Self.hash(values, "base")
        let file: RepoPath?
        do {
            file = try values["file"].map { (raw) throws(GitError) in try RepoPath(raw) }
        } catch .invalidRequest(field: _, let reason) {
            throw .invalidRequest(field: "file", reason: reason)
        }
        let side = try values["side"].map { (raw) throws(GitError) in
            guard let side = LineRange.Side(rawValue: raw) else { throw .invalidRequest(field: "side", reason: "expected old or new") }
            return side
        }
        if side != nil, values["lines"] == nil { throw .invalidRequest(field: "side", reason: "requires lines") }
        let lines = try values["lines"].map { (raw) throws(GitError) in try LineRange(raw, side: side ?? .new) }
        try self.init(
            folder: URL(fileURLWithPath: repo, isDirectory: true), commit: commit, uncommitted: Self.flag(values, "uncommitted"), base: base,
            file: file, lines: lines, notes: Self.uuid(values, "notes"), replies: Self.uuid(values, "replies"), background: Self.flag(values, "background"))
    }

    /// The target as a `heres://open` URL.
    public var url: URL {
        var components = URLComponents()
        components.scheme = AppIdentity.urlScheme
        components.host = "open"
        let values: [(String, String?)] = [
            ("repo", folder.path), ("commit", commit?.value), ("uncommitted", uncommitted ? "1" : nil), ("base", base?.value),
            ("notes", notes?.uuidString), ("replies", replies?.uuidString), ("file", file?.value), ("lines", lines?.text), ("side", lines?.side.rawValue),
            ("background", background ? "1" : nil),
        ]
        components.queryItems = values.compactMap { name, value in value.map { URLQueryItem(name: name, value: $0) } }
        // a query may hold "(" and ")", but a Markdown link destination ends at an unbalanced ")"
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
        // nil only for a path that doesn't start with "/" after a host, and there is no path
        return components.url!
    }

    /// Checks the fields a target shares with a note's anchor: full hashes, and a base, file or lines only with what they need.
    static func validatePlace(commit: CommitHash?, uncommitted: Bool, base: CommitHash?, file: RepoPath?, lines: LineRange?) throws(GitError) {
        if let commit, ![40, 64].contains(commit.value.utf8.count) { throw fullHash("commit") }
        if let base, ![40, 64].contains(base.value.utf8.count) { throw fullHash("base") }
        if uncommitted, commit != nil { throw .invalidRequest(field: "uncommitted", reason: "can't be used with a commit") }
        if base != nil, commit == nil, !uncommitted { throw .invalidRequest(field: "base", reason: "requires a commit or uncommitted") }
        if file != nil, commit == nil, !uncommitted { throw .invalidRequest(field: "file", reason: "requires a commit or uncommitted") }
        if lines != nil, file == nil { throw .invalidRequest(field: "lines", reason: "requires a file") }
    }

    static func fullHash(_ field: String) -> GitError {
        .invalidRequest(field: field, reason: "expected a full hash of 40 or 64 lowercase hexadecimal characters")
    }

    private static func hash(_ values: [String: String], _ name: String) throws(GitError) -> CommitHash? {
        try values[name].map { (raw) throws(GitError) in
            guard let hash = try? CommitHash(raw) else { throw fullHash(name) }
            return hash
        }
    }

    private static func uuid(_ values: [String: String], _ name: String) throws(GitError) -> UUID? {
        try values[name].map { (raw) throws(GitError) in
            guard let id = UUID(uuidString: raw) else { throw .invalidRequest(field: name, reason: "expected a UUID") }
            return id
        }
    }

    private static func flag(_ values: [String: String], _ name: String) throws(GitError) -> Bool {
        switch values[name] {
        case nil: false
        case "1": true
        default: throw .invalidRequest(field: name, reason: "expected 1")
        }
    }
}
