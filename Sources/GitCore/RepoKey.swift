import Foundation

/// Identifies a repo by its top level's path, with symlinks and `.`/`..` segments resolved and no trailing slash.
public struct RepoKey: Sendable, Hashable {
    public let path: String

    public init(root: String) {
        path = URL(fileURLWithPath: root, isDirectory: true).resolvingSymlinksInPath().standardizedFileURL.path
    }
}
