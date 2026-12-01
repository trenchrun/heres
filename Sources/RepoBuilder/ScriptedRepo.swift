import Foundation

/// The repo the web fixtures are recorded from, holding the history shapes and change kinds the UI handles.
/// Later tests find its commits by subject, so the subjects are part of its contract.
public enum ScriptedRepo {
    private static let mainLines = (1...20).map { "line \($0)\n" }
    private static let utilLines = ["alpha\n", "beta\n", "gamma\n", "delta\n", "epsilon\n", "zeta\n"]
    private static let pngHeader: [UInt8] = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52]

    /// Builds the history in a new temporary repo, on branch `main`.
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
        try repo.commit("Add feature A")
        // git detects a copy only when its source also changes in the commit (without --find-copies-harder)
        try repo.write("src/app/copy.txt", main.joined())
        main.append("line 21\n")
        try repo.write("src/app/main.txt", main.joined())
        try repo.commit("Copy main")
        try repo.checkout("main")
        try repo.merge(["feature/a"], message: "Merge feature/a")

        for name in ["b", "c", "d"] {
            try repo.branch(name, at: "main")
            try repo.checkout(name)
            try repo.write("\(name).txt", "\(name)\n")
            try repo.commit("Add \(name)")
        }
        try repo.checkout("main")
        try repo.merge(["b", "c", "d"], message: "Octopus merge")

        try repo.branch("x")
        try repo.branch("y")
        try repo.checkout("x")
        try repo.write("x.txt", "x\n")
        let x = try repo.commit("Work on x")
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
        try repo.tag("v1.0", message: "Release 1.0")

        // empty, so the fixtures hold an added file without content
        try repo.write("données/naïve.txt", "")
        try repo.commit("Café ☕")

        helpers.append("eta\n")
        try repo.write("src/helpers.txt", helpers.joined())
        try repo.commit("")

        try repo.write("big.txt", (1...4000).map { "Line \($0)\n" }.joined())
        try repo.commit("Large file")

        try repo.commit("Empty commit", allowEmpty: true)
    }

    private static func lfsPointer(oid: String, size: Int) -> String {
        "version https://git-lfs.github.com/spec/v1\noid sha256:\(oid)\nsize \(size)\n"
    }
}
