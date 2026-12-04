import Foundation

/// One entry of `git worktree list`: its top level, HEAD, branch and lock, and whether it is a bare main entry or prunable, its folder gone.
public struct Worktree: Sendable, Equatable {
    public let root: String
    public let isBare: Bool
    public let isPrunable: Bool
    /// HEAD's commit; nil for a bare entry or an unborn HEAD (forty or sixty-four zeros).
    public let head: CommitHash?
    /// The checked-out branch's full ref name; nil when detached or bare.
    public let branch: String?
    /// The lock's reason, empty without one; nil when not locked.
    public let locked: String?

    public init(root: String, isBare: Bool = false, isPrunable: Bool = false, head: CommitHash? = nil, branch: String? = nil, locked: String? = nil) {
        self.root = root
        self.isBare = isBare
        self.isPrunable = isPrunable
        self.head = head
        self.branch = branch
        self.locked = locked
    }
}

extension Worktree {
    /// Reads `worktree list --porcelain -z`, the main worktree first; throws `failed` naming what was expected.
    public static func list(parsing output: String) throws(GitError) -> [Worktree] {
        var lines = output.split(separator: "\u{0}", omittingEmptySubsequences: false)
        // each line ends with NUL, so a whole output leaves an empty string after the last one
        guard lines.removeLast().isEmpty else { throw malformed("an empty line ending each record") }
        var worktrees: [Worktree] = []
        var current: (root: String, isBare: Bool, isPrunable: Bool, head: CommitHash?, branch: String?, locked: String?)?
        for line in lines {
            guard var record = current else {
                guard line.hasPrefix("worktree /") else { throw malformed("each record to start with worktree and an absolute path") }
                current = (String(line.dropFirst("worktree ".count)), false, false, nil, nil, nil)
                continue
            }
            if line.isEmpty {
                worktrees.append(Worktree(
                    root: record.root, isBare: record.isBare, isPrunable: record.isPrunable, head: record.head, branch: record.branch, locked: record.locked
                ))
                current = nil
                continue
            }
            let (attribute, value) = line.firstIndex(of: " ").map { (line[..<$0], String(line[line.index(after: $0)...])) } ?? (line, nil)
            // git may add attributes this doesn't know
            switch attribute {
            case "bare": record.isBare = true
            case "prunable": record.isPrunable = true
            case "HEAD": record.head = try head(value)
            case "branch": record.branch = value
            case "locked": record.locked = value ?? ""
            default: break
            }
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

    private static func head(_ value: String?) throws(GitError) -> CommitHash? {
        guard let value, [40, 64].contains(value.utf8.count), let hash = try? CommitHash(value) else {
            throw malformed("HEAD's hash of 40 or 64 hexadecimal digits")
        }
        return value.utf8.allSatisfy { $0 == UInt8(ascii: "0") } ? nil : hash
    }

    private static func malformed(_ expected: String) -> GitError {
        .failed(exitCode: 0, stderr: "Unexpected output from git worktree list: expected \(expected)")
    }
}
