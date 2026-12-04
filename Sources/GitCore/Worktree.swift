import Foundation

/// One entry of `git worktree list`: its top level, and whether it is a bare main entry or prunable, its folder gone.
public struct Worktree: Sendable, Equatable {
    public let root: String
    public let isBare: Bool
    public let isPrunable: Bool

    public init(root: String, isBare: Bool = false, isPrunable: Bool = false) {
        self.root = root
        self.isBare = isBare
        self.isPrunable = isPrunable
    }
}

extension Worktree {
    /// Reads `worktree list --porcelain -z`, the main worktree first; throws `failed` naming what was expected.
    public static func list(parsing output: String) throws(GitError) -> [Worktree] {
        var lines = output.split(separator: "\u{0}", omittingEmptySubsequences: false)
        // each line ends with NUL, so a whole output leaves an empty string after the last one
        guard lines.removeLast().isEmpty else { throw malformed("an empty line ending each record") }
        var worktrees: [Worktree] = []
        var current: (root: String, isBare: Bool, isPrunable: Bool)?
        for line in lines {
            guard var record = current else {
                guard line.hasPrefix("worktree /") else { throw malformed("each record to start with worktree and an absolute path") }
                current = (String(line.dropFirst("worktree ".count)), false, false)
                continue
            }
            if line.isEmpty {
                worktrees.append(Worktree(root: record.root, isBare: record.isBare, isPrunable: record.isPrunable))
                current = nil
                continue
            }
            if line == "bare" { record.isBare = true }
            if line == "prunable" || line.hasPrefix("prunable ") { record.isPrunable = true }
            current = record
        }
        guard current == nil else { throw malformed("an empty line ending each record") }
        return worktrees
    }

    /// The repository's name: the main worktree's folder name, without `.git` for a bare main entry; `fallback` for no worktrees.
    public static func repositoryName(_ worktrees: [Worktree], fallback: String) -> String {
        guard let main = worktrees.first else { return fallback }
        let name = URL(fileURLWithPath: main.root).lastPathComponent
        guard main.isBare, name.hasSuffix(".git"), name != ".git" else { return name }
        return String(name.dropLast(".git".count))
    }

    private static func malformed(_ expected: String) -> GitError {
        .failed(exitCode: 0, stderr: "Unexpected output from git worktree list: expected \(expected)")
    }
}
