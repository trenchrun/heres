import Foundation

/// A repo folder to open in Heres and, optionally, a commit or the uncommitted changes, a file and lines in it to show; the payload of a `heres://open` URL.
public struct OpenTarget: Sendable, Equatable {
    private static let parameters: Set = ["repo", "commit", "uncommitted", "file", "lines", "side", "background"]
    private static let fullHash = GitError.invalidRequest(field: "commit", reason: "expected a full hash of 40 or 64 lowercase hexadecimal characters")

    public let folder: URL
    public let commit: CommitHash?
    /// Whether Heres shows the uncommitted changes, in place of a commit.
    public let uncommitted: Bool
    public let file: RepoPath?
    public let lines: LineRange?
    /// Whether Heres shows the target without coming to the front.
    public let background: Bool

    /// Validates a target: an absolute file URL for the folder, a full commit hash or uncommitted, a file only with either, and lines only with a file.
    public init(
        folder: URL, commit: CommitHash?, uncommitted: Bool = false, file: RepoPath?, lines: LineRange? = nil, background: Bool = false
    ) throws(GitError) {
        guard folder.isFileURL, folder.path.hasPrefix("/") else { throw .invalidRequest(field: "repo", reason: "expected an absolute folder path") }
        if folder.path.contains("\u{0}") { throw .invalidRequest(field: "repo", reason: "contains NUL") }
        if let commit, ![40, 64].contains(commit.value.utf8.count) { throw Self.fullHash }
        if uncommitted, commit != nil { throw .invalidRequest(field: "uncommitted", reason: "can't be used with a commit") }
        if file != nil, commit == nil, !uncommitted { throw .invalidRequest(field: "file", reason: "requires a commit or uncommitted") }
        if lines != nil, file == nil { throw .invalidRequest(field: "lines", reason: "requires a file") }
        self.folder = URL(fileURLWithPath: folder.path, isDirectory: true)
        self.commit = commit
        self.uncommitted = uncommitted
        self.file = file
        self.lines = lines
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
        let commit = try values["commit"].map { (raw) throws(GitError) in
            guard let hash = try? CommitHash(raw) else { throw Self.fullHash }
            return hash
        }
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
            folder: URL(fileURLWithPath: repo, isDirectory: true), commit: commit, uncommitted: Self.flag(values, "uncommitted"), file: file,
            lines: lines, background: Self.flag(values, "background"))
    }

    /// The target as a `heres://open` URL.
    public var url: URL {
        var components = URLComponents()
        components.scheme = AppIdentity.urlScheme
        components.host = "open"
        let values: [(String, String?)] = [
            ("repo", folder.path), ("commit", commit?.value), ("uncommitted", uncommitted ? "1" : nil), ("file", file?.value),
            ("lines", lines?.text), ("side", lines?.side.rawValue), ("background", background ? "1" : nil),
        ]
        components.queryItems = values.compactMap { name, value in value.map { URLQueryItem(name: name, value: $0) } }
        // a query may hold "(" and ")", but a Markdown link destination ends at an unbalanced ")"
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
        // nil only for a path that doesn't start with "/" after a host, and there is no path
        return components.url!
    }

    private static func flag(_ values: [String: String], _ name: String) throws(GitError) -> Bool {
        switch values[name] {
        case nil: false
        case "1": true
        default: throw .invalidRequest(field: name, reason: "expected 1")
        }
    }
}
