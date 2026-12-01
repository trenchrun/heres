import Foundation

/// A repo folder to open in Heres and, optionally, a commit and a file in it to show; the payload of a `heres://open` URL.
public struct OpenTarget: Sendable, Equatable {
    private static let parameters: Set = ["repo", "commit", "file"]
    private static let fullHash = GitError.invalidRequest(field: "commit", reason: "expected a full hash of 40 or 64 lowercase hexadecimal characters")

    public let folder: URL
    public let commit: CommitHash?
    public let file: RepoPath?

    /// Validates a target: an absolute file URL for the folder, a full commit hash, and a file only with a commit.
    public init(folder: URL, commit: CommitHash?, file: RepoPath?) throws(GitError) {
        guard folder.isFileURL, folder.path.hasPrefix("/") else { throw .invalidRequest(field: "repo", reason: "expected an absolute folder path") }
        if folder.path.contains("\u{0}") { throw .invalidRequest(field: "repo", reason: "contains NUL") }
        if let commit, ![40, 64].contains(commit.value.utf8.count) { throw Self.fullHash }
        if file != nil, commit == nil { throw .invalidRequest(field: "file", reason: "requires a commit") }
        self.folder = URL(fileURLWithPath: folder.path, isDirectory: true)
        self.commit = commit
        self.file = file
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
        try self.init(folder: URL(fileURLWithPath: repo, isDirectory: true), commit: commit, file: file)
    }

    /// The target as a `heres://open` URL.
    public var url: URL {
        var components = URLComponents()
        components.scheme = AppIdentity.urlScheme
        components.host = "open"
        let values: [(String, String?)] = [("repo", folder.path), ("commit", commit?.value), ("file", file?.value)]
        components.queryItems = values.compactMap { name, value in value.map { URLQueryItem(name: name, value: $0) } }
        // nil only for a path that doesn't start with "/" after a host, and there is no path
        return components.url!
    }
}
