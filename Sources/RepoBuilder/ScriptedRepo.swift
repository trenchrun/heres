import Foundation

/// The repo the web fixtures are recorded from, holding the history shapes and change kinds the UI handles.
/// Later tests find its commits by subject, so the subjects are part of its contract.
public enum ScriptedRepo {
    private static let mainLines = (1...20).map { "line \($0)\n" }
    private static let utilLines = ["alpha\n", "beta\n", "gamma\n", "delta\n", "epsilon\n", "zeta\n"]
    private static let pngHeader: [UInt8] = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52]

    /// Builds the history in a new temporary repo, on branch `main`, and leaves uncommitted changes in its work tree.
    public static func make() throws -> RepoBuilder {
        let repo = try RepoBuilder()
        do {
            try build(repo)
        } catch {
            try? repo.remove()
            throw error
        }
        return repo
    }

    /// Edits the work tree `make` leaves, as an agent would, so that comments on its uncommitted lines end up moved, outdated or in place.
    public static func edit(_ repo: RepoBuilder) throws {
        // two lines above the changed ones move them down by two
        var helpers = try lines(of: "src/helpers.txt", in: repo)
        helpers.insert(contentsOf: ["# Helpers\n", "Greek letters, one per line.\n"], at: 0)
        try repo.write("src/helpers.txt", helpers.joined())

        var main = try lines(of: "src/app/main.txt", in: repo)
        main[2] = "let sum = a + b\n"
        try repo.write("src/app/main.txt", main.joined())

        let todo = try lines(of: "notes/todo.md", in: repo)
        try repo.write("notes/todo.md", (todo + ["- Reply to each comment\n"]).joined())
    }

    private static func lines(of path: String, in repo: RepoBuilder) throws -> [String] {
        let text = try String(contentsOf: repo.root.appendingPathComponent(path), encoding: .utf8)
        return text.split(separator: "\n", omittingEmptySubsequences: false).dropLast().map { "\($0)\n" }
    }

    private static func build(_ repo: RepoBuilder) throws {
        var main = mainLines
        main[2] = "let total = a + b\n"
        try repo.write("README.md", "# Scripted\n\nThe history the Heres fixtures are recorded from.\n")
        try repo.write("src/app/main.txt", main.joined())
        try repo.write("src/util.txt", utilLines.joined())
        try repo.write("assets/logo.png", bytes: Data(pngHeader))
        try repo.write(".gitattributes", "*.lfs.bin -text diff=lfs\n")
        try repo.commit("Initial commit")

        // two hunks: a word change, and far below it an indentation-only change
        main[2] = "let total = a + c\n"
        main[15] = "    line 16\n"
        try repo.write("src/app/main.txt", main.joined())
        try repo.commit("Edit main")

        var helpers = utilLines
        helpers[3] = "DELTA\n"
        try repo.move("src/util.txt", to: "src/helpers.txt")
        try repo.write("src/helpers.txt", helpers.joined())
        try repo.commit("Rename util")
        try repo.tag("v0.1")

        try repo.branch("feature/a")
        try repo.checkout("feature/a")
        try repo.write("docs/a.md", "# Feature A\n\nWhat feature A does.\n")
        try repo.commit("Add feature A\n\nDocuments feature A.\n\nCo-Authored-By: Claude Sonnet 5 <noreply@anthropic.com>")
        // git detects a copy only when its source also changes in the commit (without --find-copies-harder)
        try repo.write("src/app/copy.txt", main.joined())
        main.append("line 21\n")
        try repo.write("src/app/main.txt", main.joined())
        try repo.commit("Copy main\n\nCopies main.txt and adds a line.\n\nCo-authored-by: Jane Doe <jane@example.com>")
        try repo.checkout("main")
        try repo.merge(["feature/a"], message: "Merge feature/a")

        // agent commits by an author name (Aider), an author email (Copilot), and a co-author the heres.agent pattern matches
        try repo.config("heres.agent", "*@corp.example")
        let octopus: [(name: String, message: String, author: String?)] = [
            ("b", "Add b", "Test Author (aider) <author@example.com>"),
            ("c", "Add c", "Copilot <198982749+Copilot@users.noreply.github.com>"),
            ("d", "Add d\n\nAdds d.txt.\n\nCo-authored-by: Corp Bot <bot@corp.example>", nil),
        ]
        for (name, message, author) in octopus {
            try repo.branch(name, at: "main")
            try repo.checkout(name)
            try repo.write("\(name).txt", "\(name)\n")
            try repo.commit(message, author: author)
        }
        try repo.checkout("main")
        let octopusMerge = try repo.merge(["b", "c", "d"], message: "Octopus merge")

        try repo.branch("x")
        try repo.branch("y")
        try repo.checkout("x")
        try repo.write("x.txt", "x\n")
        let x = try repo.commit(
            "Work on x\n\nAdds x.txt.\n\nCo-authored-by: Codex <noreply@openai.com>\nCo-authored-by: Jane Doe <jane@example.com>"
        )
        try repo.checkout("y")
        try repo.write("y.txt", "y\n")
        try repo.commit("Work on y")
        try repo.checkout("x")
        try repo.merge(["y"], message: "Merge y into x")
        try repo.checkout("y")
        try repo.merge([x], message: "Merge x into y")
        try repo.checkout("main")

        try repo.write("assets/logo.png", bytes: Data(pngHeader + [0x00, 0x00, 0x00, 0x10]))
        try repo.write("models/hull.lfs.bin", lfsPointer(oid: String(repeating: "1a2b", count: 16), size: 12345))
        try repo.commit("Binary and LFS")

        try repo.write("models/hull.lfs.bin", lfsPointer(oid: String(repeating: "3c4d", count: 16), size: 23456))
        try repo.commit("Update LFS")

        try repo.chmod("README.md", 0o755)
        try repo.commit("Make script executable")

        try repo.delete("docs/a.md")
        try repo.commit("Delete docs")
        try repo.updateRef("refs/remotes/origin/main", to: "HEAD")
        try repo.symbolicRef("refs/remotes/origin/HEAD", to: "refs/remotes/origin/main")
        // config only, never fetched: main tracks origin/main and ends 4 commits ahead of it
        try repo.config("remote.origin.url", "/fixtures/origin.git")
        try repo.config("remote.origin.fetch", "+refs/heads/*:refs/remotes/origin/*")
        try repo.config("branch.main.remote", "origin")
        try repo.config("branch.main.merge", "refs/heads/main")
        // b tracks origin/b and is behind it, not ahead; no local branch tracks origin/remote-only
        try repo.updateRef("refs/remotes/origin/b", to: octopusMerge)
        try repo.config("branch.b.remote", "origin")
        try repo.config("branch.b.merge", "refs/heads/b")
        try repo.updateRef("refs/remotes/origin/remote-only", to: "refs/remotes/origin/main~1")
        try repo.tag("v1.0", message: "Release 1.0")

        // empty, so the fixtures hold an added file without content
        try repo.write("données/naïve.txt", "")
        try repo.commit("Café ☕")

        helpers.append("eta\n")
        try repo.write("src/helpers.txt", helpers.joined())
        try repo.commit("")

        try repo.write("big.txt", (1...4000).map { "Line \($0)\n" }.joined())
        let large = try repo.commit("Large file")

        try repo.commit("Empty commit", allowEmpty: true)

        try worktrees(repo, at: large)
        try dirty(repo, main: main, helpers: helpers)
    }

    // linked worktrees of each kind beside the repo; only the agent-detached worktree's HEAD reaches "Detached work"
    private static func worktrees(_ repo: RepoBuilder, at large: String) throws {
        let y = repo.builder(forWorktree: try repo.addWorktree(checkingOut: "y", folder: "y"))
        try repo.lockWorktree(try repo.addWorktree(checkingOut: "x", folder: "x"), reason: "agent running")

        try repo.branch("scratch", at: large)
        try repo.checkout("scratch")
        try repo.write("scratch.txt", "scratch\n")
        let detached = try repo.commit("Detached work")
        try repo.checkout("main")
        _ = try repo.addWorktree(detachedAt: detached, folder: "agent-detached")
        try repo.deleteBranch("scratch")

        try FileManager.default.removeItem(at: try repo.addWorktree(detachedAt: "HEAD", folder: "stale"))

        // the overview's states, committed after the history above so its hashes stay: y and z both change main.txt since origin/main
        try repo.config("branch.y.description", "Merges x into y and y into x.")
        var main = try lines(of: "src/app/main.txt", in: y)
        main[4] = "line 5, edited in y\n"
        try y.write("src/app/main.txt", main.joined())
        try y.write("y-notes.md", "# Notes on y\n")
        for path in ["src/app/main.txt", "y-notes.md"] { try y.touch(path) }

        // from origin/main's commit, so z doesn't track it; it tracks origin/z, which was deleted: Clean Up's unmerged worktree with a gone upstream
        try repo.branch("z", at: try repo.revParse("refs/remotes/origin/main"))
        try repo.config("branch.z.remote", "origin")
        try repo.config("branch.z.merge", "refs/heads/z")
        let z = repo.builder(forWorktree: try repo.addWorktree(checkingOut: "z", folder: "z"))
        main = try lines(of: "src/app/main.txt", in: z)
        main[9] = "line 10, edited in z\n"
        try z.write("src/app/main.txt", main.joined())
        let workOnZ = try z.commit("Work on z")
        // a second label on z's commit, whose upstream branch was deleted: Clean Up's unmerged branch with a gone upstream
        try repo.branch("abandoned", at: workOnZ)
        try repo.config("branch.abandoned.remote", "origin")
        try repo.config("branch.abandoned.merge", "refs/heads/abandoned")

        // squashed's commit writes the LFS pointer as "Update LFS" does, and its upstream branch was deleted
        try repo.branch("squashed", at: "refs/remotes/origin/main~3")
        let squashed = repo.builder(forWorktree: try repo.addWorktree(checkingOut: "squashed", folder: "squashed"))
        try squashed.write("models/hull.lfs.bin", lfsPointer(oid: String(repeating: "3c4d", count: 16), size: 23456))
        try squashed.commit("Update the hull")
        try repo.config("branch.squashed.remote", "origin")
        try repo.config("branch.squashed.merge", "refs/heads/squashed")
    }

    // uncommitted changes of each kind after the last commit, which leave the commits and their fixtures as they are
    private static func dirty(_ repo: RepoBuilder, main: [String], helpers: [String]) throws {
        var main = main
        main[2] = "let sum = a + c\n"
        try repo.write("src/app/main.txt", main.joined())

        var helpers = helpers
        helpers[0] = "ALPHA\n"
        try repo.write("src/helpers.txt", helpers.joined())
        try repo.stage("src/helpers.txt")
        helpers[5] = "ZETA\n"
        try repo.write("src/helpers.txt", helpers.joined())

        try repo.stageMove("src/app/copy.txt", to: "src/app/copied.txt")
        try repo.delete("c.txt")
        try repo.stageDeletion("d.txt")
        try repo.chmod("README.md", 0o644)
        try repo.write("assets/logo.png", bytes: Data(pngHeader + [0x00, 0x00, 0x00, 0x20, 0x49, 0x44, 0x41, 0x54]))
        try repo.write("models/hull.lfs.bin", lfsPointer(oid: String(repeating: "5e6f", count: 16), size: 34567))
        try repo.conflict("b.txt", ours: "b ours\n", theirs: "b theirs\n")

        try repo.write("notes/todo.md", "# To do\n\n- Review the uncommitted changes\n")
        try repo.write("notes/data.bin", bytes: Data([0x68, 0x00, 0x69, 0x0a]))
        try repo.write("notes/empty.txt", "")
        try repo.write("logs/run.log", (1...3500).map { "Step \($0)\n" }.joined())
        try repo.symlink("latest.log", to: "logs/run.log")
        try repo.initRepository(in: "vendor/lib")
        try repo.write(".git/info/exclude", "*.tmp\n")
        try repo.write("build/out.tmp", "ignored\n")
        // a fixed date on each path status lists, so the overview's last activity records the same on each run
        let listed = [
            "src/app/main.txt", "src/helpers.txt", "src/app/copied.txt", "README.md", "assets/logo.png", "models/hull.lfs.bin", "b.txt", "notes/todo.md",
            "notes/data.bin", "notes/empty.txt", "logs/run.log", "latest.log", "vendor/lib",
        ]
        for path in listed { try repo.touch(path) }
        // restaged so its index entry matches its new date, and diff-index keeps its blob
        try repo.stage("src/app/copied.txt")
        // last, after the commands that write the index: a refresh of the index would clear it
        try repo.touch("big.txt")
    }

    private static func lfsPointer(oid: String, size: Int) -> String {
        "version https://git-lfs.github.com/spec/v1\noid sha256:\(oid)\nsize \(size)\n"
    }
}
