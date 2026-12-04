/// Decides whether a file event in a repo can change its refs or HEAD, which refresh the log, or its uncommitted changes.
public enum RefreshFilter {
    private static let files: Set<Substring> = ["HEAD", "packed-refs", "FETCH_HEAD"]
    private static let worktreeFiles: Set<Substring> = ["HEAD", "locked"]

    /// True for `HEAD`, `packed-refs`, `FETCH_HEAD`, a path under `refs/`, or a worktree's `HEAD` or `locked` inside one of the git dirs, except `.lock` files.
    public static func shouldRefresh(eventPath: String, gitDirs: [String]) -> Bool {
        guard !eventPath.hasSuffix(".lock") else { return false }
        return gitDirs.contains { dir in
            let prefix = folder(dir)
            guard eventPath.hasPrefix(prefix) else { return false }
            let relative = eventPath.dropFirst(prefix.count)
            return files.contains(relative) || relative.hasPrefix("refs/") || isWorktreeFile(relative)
        }
    }

    /// True for a path under the work tree's root outside the git dirs, or a git dir's `index`.
    public static func isWorktreeChange(eventPath: String, root: String, gitDirs: [String]) -> Bool {
        if gitDirs.contains(where: { eventPath == folder($0) + "index" }) { return true }
        guard eventPath.hasPrefix(folder(root)) else { return false }
        return !gitDirs.contains { eventPath == $0 || eventPath.hasPrefix(folder($0)) }
    }

    private static func isWorktreeFile(_ relative: Substring) -> Bool {
        let components = relative.split(separator: "/", omittingEmptySubsequences: false)
        return components.count == 3 && components[0] == "worktrees" && !components[1].isEmpty && worktreeFiles.contains(components[2])
    }

    private static func folder(_ path: String) -> String {
        path.hasSuffix("/") ? path : path + "/"
    }
}
