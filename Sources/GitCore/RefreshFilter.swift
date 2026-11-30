/// Decides whether a file event in a repo's git dirs can change its refs or HEAD, and so should refresh the log.
public enum RefreshFilter {
    private static let files: Set<Substring> = ["HEAD", "packed-refs", "FETCH_HEAD"]

    /// True for `HEAD`, `packed-refs`, `FETCH_HEAD` or a path under `refs/` inside one of the git dirs, except `.lock` files.
    public static func shouldRefresh(eventPath: String, gitDirs: [String]) -> Bool {
        guard !eventPath.hasSuffix(".lock") else { return false }
        return gitDirs.contains { dir in
            let prefix = dir.hasSuffix("/") ? dir : dir + "/"
            guard eventPath.hasPrefix(prefix) else { return false }
            let relative = eventPath.dropFirst(prefix.count)
            return files.contains(relative) || relative.hasPrefix("refs/")
        }
    }
}
