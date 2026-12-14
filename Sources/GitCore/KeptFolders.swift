import Foundation

/// The git repositories that keep Heres' versions, from `versions.json`, which only the app writes.
/// Errors name the key and the file as `<key> in <path>`, or the file alone when it isn't a JSON object.
public struct KeptFolders: Sendable, Equatable {
    public static let version = 1
    /// The common dirs' `RepoKey` paths, sorted.
    public private(set) var repositories: [String] = []

    private static var emptyFile: [String: JSONValue] { ["version": .number(Double(version))] }

    /// `versions.json` beside the state file.
    public static func fileURL(besides stateFile: URL) -> URL {
        stateFile.deletingLastPathComponent().appendingPathComponent("versions.json", isDirectory: false)
    }

    /// The stored repositories; a missing file reads as none.
    public static func read(from url: URL) throws(GitError) -> KeptFolders {
        try parse(AgentSettings.storedObject(url) ?? emptyFile, in: url)
    }

    public func keepsVersions(commonDir: String) -> Bool {
        repositories.contains(RepoKey(root: commonDir).path)
    }

    /// Adds or removes the repository and writes the file atomically, keeping its unknown keys.
    @discardableResult public static func set(_ keeps: Bool, commonDir: String, in url: URL) throws(GitError) -> KeptFolders {
        let key = RepoKey(root: commonDir).path
        var file = try AgentSettings.storedObject(url) ?? emptyFile
        var paths = Set(try parse(file, in: url).repositories)
        if keeps { paths.insert(key) } else { paths.remove(key) }
        file["repositories"] = .array(paths.sorted().map(JSONValue.string))
        let kept = try parse(file, in: url)
        try AgentSettings.store(file, to: url)
        return kept
    }

    private static func parse(_ values: [String: JSONValue], in url: URL) throws(GitError) -> KeptFolders {
        func invalid(_ key: String, _ reason: String) -> GitError {
            .invalidRequest(field: "\(key) in \(url.path)", reason: reason)
        }

        guard let stored = values["version"] else { throw invalid("version", "is missing") }
        guard case .number(let number) = stored, let storedVersion = Int(exactly: number) else { throw invalid("version", "expected a whole number") }
        guard storedVersion == version else { throw invalid("version", "\(storedVersion) isn't one this version of Heres reads") }
        var kept = KeptFolders()
        if let value = values["repositories"] {
            guard case .array(let items) = value else { throw invalid("repositories", "expected an array of paths") }
            for item in items {
                guard case .string(let path) = item else { throw invalid("repositories", "expected an array of paths") }
                kept.repositories.append(path)
            }
        }
        kept.repositories.sort()
        return kept
    }
}
