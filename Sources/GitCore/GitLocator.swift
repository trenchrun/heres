import Foundation

/// An error from finding or running git.
public enum GitError: Error, Equatable, Sendable {
    /// No candidate path was an executable file.
    case gitNotFound(searched: [String])
}

/// Finds the git executable among known install locations.
public enum GitLocator {
    /// Homebrew on Apple silicon, Homebrew on Intel, then Apple's git, in that order of preference.
    public static let defaultCandidates: [URL] = [
        URL(fileURLWithPath: "/opt/homebrew/bin/git"),
        URL(fileURLWithPath: "/usr/local/bin/git"),
        URL(fileURLWithPath: "/usr/bin/git"),
    ]

    /// Returns the first candidate that is an executable file, following symlinks.
    public static func find(candidates: [URL] = defaultCandidates, fileManager: FileManager = .default) throws(GitError) -> URL {
        for candidate in candidates {
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: candidate.path, isDirectory: &isDirectory), !isDirectory.boolValue,
               fileManager.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        throw .gitNotFound(searched: candidates.map(\.path))
    }
}
