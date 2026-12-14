import Foundation

/// Histories of folders outside any repository: git dirs in Heres' Application Support folder, each with the folder as its work tree.
public enum FolderHistory {
    /// `Versions` in Heres' Application Support folder, beside `selection.json`.
    public static var folderURL: URL {
        SelectionSnapshot.fileURL.deletingLastPathComponent().appendingPathComponent("Versions", isDirectory: true)
    }
    public static let fileLimit = 20_000
    public static let byteLimit: Int64 = 2 << 30
    /// The names the history ignores besides the folder's .gitignore, written to its info/exclude.
    public static let excludes = [".DS_Store", "~$*", ".~lock.*#"]

    /// Creates a folder's history and records its first version; throws `folderTooBig`, deleting what it created, when the folder exceeds a limit.
    public static func create(for folder: URL, in histories: URL, runner: GitRunner, at date: Date) async throws(GitError) -> GitClient {
        try await create(for: folder, in: histories, runner: runner, at: date, sizeOf: nil)
    }

    /// `create`, reading each file's size with `sizeOf` in place of the working file's.
    static func create(
        for folder: URL, in histories: URL, runner: GitRunner, at date: Date, sizeOf: ((RepoPath) -> Int?)?
    ) async throws(GitError) -> GitClient {
        let key = RepoKey(root: folder.path), workTree = URL(fileURLWithPath: key.path, isDirectory: true)
        guard isFolder(workTree) else { throw .failed(exitCode: -1, stderr: "Heres couldn't keep versions of \(folder.path): it isn't a folder.") }
        let history = url(of: key, in: histories)
        guard !FileManager.default.fileExists(atPath: history.path) else {
            throw .failed(exitCode: -1, stderr: "Heres already keeps a history of \(key.path), at \(history.path).")
        }
        // the runner's git dir must exist before git init fills it
        try createFolder(history)
        do {
            let historyRunner = runner.withGitDir(history)
            _ = try await historyRunner.run(.initHistory(folder: workTree), in: workTree)
            try write(excludes.joined(separator: "\n") + "\n", to: history.appendingPathComponent("info/exclude"))
            let client = try await GitClient.open(workTree, runner: historyRunner, history: "heres")
            try await checkSize(of: client, sizeOf: sizeOf)
            _ = try await client.recordVersion(VersionRequest(trigger: .opened, agent: nil, at: date, temporaryFolder: histories))
            return client
        } catch {
            try? FileManager.default.removeItem(at: history)
            throw error
        }
    }

    /// The history of the folder or of the nearest folder containing it, nil without one.
    public static func find(for folder: URL, in histories: URL) -> URL? {
        var path = RepoKey(root: folder.path).path
        while true {
            let history = url(of: RepoKey(root: path), in: histories)
            if isFolder(history) { return history }
            guard let slash = path.lastIndex(of: "/"), path != "/" else { return nil }
            path = slash == path.startIndex ? "/" : String(path[..<slash])
        }
    }

    /// Every history in the folder, with the folder its config names.
    public static func all(in histories: URL) throws(GitError) -> [(history: URL, folder: URL)] {
        guard isFolder(histories) else { return [] }
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: histories.path)
        } catch {
            throw .failed(exitCode: -1, stderr: "Could not list Heres' histories in \(histories.path): \(error.localizedDescription)")
        }
        var found: [(history: URL, folder: URL)] = []
        for name in names.sorted() where name.hasSuffix(".git") {
            let history = histories.appendingPathComponent(name, isDirectory: true)
            guard isFolder(history) else { continue }
            let config = try? String(contentsOf: history.appendingPathComponent("config"), encoding: .utf8)
            guard let worktree = config.flatMap(worktree(inConfig:)), !worktree.isEmpty else {
                throw .failed(exitCode: -1, stderr: "Heres' history \(history.path) names no folder: its config has no core.worktree.")
            }
            found.append((history, URL(fileURLWithPath: worktree, isDirectory: true)))
        }
        return found
    }

    /// The last `core.worktree` value in a config file's text, read with git's quotes, escapes and comments; nil without one.
    static func worktree(inConfig text: String) -> String? {
        var section = "", worktree: String?
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.drop { $0 == " " || $0 == "\t" }
            if trimmed.hasPrefix("[") {
                section = String(trimmed.dropFirst().prefix { $0 != "]" && $0 != " " && $0 != "\"" }).lowercased()
            } else if section == "core", let equals = trimmed.firstIndex(of: "="),
                trimmed[..<equals].trimmingCharacters(in: .whitespaces).lowercased() == "worktree" {
                worktree = configValue(trimmed[trimmed.index(after: equals)...])
            }
        }
        return worktree
    }

    private static func configValue(_ raw: Substring) -> String {
        // `kept` ends the value before trailing blanks outside quotes, which git drops
        var value: [Character] = [], kept = 0, quoted = false, escaping = false
        for character in raw.drop(while: { $0 == " " || $0 == "\t" }) {
            if escaping {
                value.append(["n": "\n", "t": "\t", "b": "\u{8}"][character] ?? character)
                (kept, escaping) = (value.count, false)
            } else if character == "\\" {
                escaping = true
            } else if character == "\"" {
                (quoted, kept) = (!quoted, value.count)
            } else if !quoted && (character == ";" || character == "#") {
                break
            } else {
                value.append(character)
                if quoted || (character != " " && character != "\t") { kept = value.count }
            }
        }
        return String(value.prefix(kept))
    }

    private static func checkSize(of client: GitClient, sizeOf: ((RepoPath) -> Int?)?) async throws(GitError) {
        let folder = client.repo.root, listing: String
        do {
            listing = try await client.git(.unignoredFiles([]))
        } catch .timeout, .outputTooLarge {
            throw .folderTooBig(path: folder)
        }
        let files = listing.split(separator: "\u{0}")
        guard files.count <= fileLimit else { throw .folderTooBig(path: folder) }
        var bytes: Int64 = 0
        // an embedded repository is listed as its folder, ending in a slash
        for file in files where !file.hasSuffix("/") {
            let path = try RepoPath(String(file))
            let size = if let sizeOf { sizeOf(path) } else { try client.workingSize(path) }
            bytes += Int64(size ?? 0)
            guard bytes <= byteLimit else { throw .folderTooBig(path: folder) }
        }
    }

    private static func url(of folder: RepoKey, in histories: URL) -> URL {
        histories.appendingPathComponent(KeptVersions.folderID(folder) + ".git", isDirectory: true)
    }

    private static func isFolder(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private static func createFolder(_ url: URL) throws(GitError) {
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            throw .failed(exitCode: -1, stderr: "Could not create \(url.path): \(error.localizedDescription)")
        }
    }

    private static func write(_ text: String, to file: URL) throws(GitError) {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        } catch {
            throw .failed(exitCode: -1, stderr: "Could not write \(file.path): \(error.localizedDescription)")
        }
    }
}

extension GitClient {
    /// Deletes this folder's history; only for a client opened on one.
    public func deleteHistory() throws(GitError) {
        try requireHistory()
        do {
            try FileManager.default.removeItem(atPath: repo.gitDir)
        } catch {
            throw .failed(exitCode: -1, stderr: "Could not delete Heres' history at \(repo.gitDir): \(error.localizedDescription)")
        }
    }

    /// Runs `git init` in a folder outside any repository, on the user's `init.defaultBranch` or `main`, and opens the new repository.
    public static func initRepository(_ folder: URL, runner: GitRunner) async throws(GitError) -> GitClient {
        try await initGit(in: folder, runner: runner.withoutGitDir)
        return try await open(folder, runner: runner.withoutGitDir)
    }

    /// Runs `git init` in the folder, brings the history's versions into it, deletes the history, and opens the new repository.
    public func startTracking() async throws(GitError) -> GitClient {
        try requireHistory()
        try Self.requireNoGit(in: root)
        // the folder's own commands find the new repository from the folder
        let folderRunner = runner.withoutGitDir
        do {
            try await Self.initGit(in: root, runner: folderRunner)
            _ = try await folderRunner.run(.fetchVersions(from: URL(fileURLWithPath: repo.gitDir, isDirectory: true)), in: root)
        } catch {
            let gitFolder = root.appendingPathComponent(".git")
            guard (try? FileManager.default.attributesOfItem(atPath: gitFolder.path)) != nil,
                case .failure(_, let message) = BridgeReply(error)
            else { throw error }
            throw .failed(exitCode: -1, stderr: "\(message)\nThe new repository “\(gitFolder.path)” stays in the folder.")
        }
        try deleteHistory()
        return try await GitClient.open(root, runner: folderRunner)
    }

    private static func initGit(in root: URL, runner: GitRunner) async throws(GitError) {
        try requireNoGit(in: root)
        let configured = try await runner.run(.defaultBranch, in: root).trimmingCharacters(in: .newlines)
        _ = try await runner.run(.initRepository(branch: configured.isEmpty ? "main" : configured), in: root)
    }

    private static func requireNoGit(in root: URL) throws(GitError) {
        let gitFolder = root.appendingPathComponent(".git")
        guard (try? FileManager.default.attributesOfItem(atPath: gitFolder.path)) == nil else {
            throw .failed(exitCode: -1, stderr: "Heres can't start tracking \(root.path) with Git: “\(gitFolder.path)” already exists.")
        }
    }

    private func requireHistory() throws(GitError) {
        guard repo.history == "heres" else {
            throw .failed(exitCode: -1, stderr: "\(repo.root) is a Git repository, not a folder Heres keeps a history of.")
        }
    }
}
