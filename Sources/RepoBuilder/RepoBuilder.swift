import Foundation
import GitCore

/// Builds a git repo in a temporary directory, with isolated config, fixed identities and a date that advances one minute per commit.
/// Test support: it runs git directly to write, outside GitCore's typed requests and actions.
public final class RepoBuilder {
    /// The temporary directory, also git's `HOME`; the repo is its `repo` folder.
    public let directory: URL
    /// The repo's top level, or the repo itself when bare.
    public let root: URL

    private let git: URL
    private let environment: [String: String]
    private let clock: Clock

    /// Creates an empty repo on branch `main`, or a bare one.
    public convenience init(bare: Bool = false) throws {
        try self.init(creatingWith: ["init", "-q", "-b", "main"] + (bare ? ["--bare"] : []))
    }

    /// Creates an empty repo on branch `main` in a directory that doesn't exist yet, for a repo whose paths must be the same on every run.
    public convenience init(in directory: URL) throws {
        try self.init(creatingWith: ["init", "-q", "-b", "main"], in: directory)
    }

    /// Clones a repo: its `origin` is the source, and its `main` tracks `origin/main`.
    public convenience init(cloning source: RepoBuilder) throws {
        try self.init(creatingWith: ["clone", "-q", "--", source.root.path, "."])
    }

    /// Clones a repo over file:// with a filter such as `blob:none`: a partial clone whose promisor remote is the source.
    public convenience init(partiallyCloning source: RepoBuilder, filter: String) throws {
        // without it the source ignores the filter and sends a complete clone
        try source.config("uploadpack.allowFilter", "true")
        try self.init(creatingWith: ["clone", "-q", "--filter=\(filter)", "--", source.root.absoluteString, "."])
    }

    private init(creatingWith arguments: [String], in directory: URL? = nil) throws {
        git = try GitLocator.find()
        self.directory = directory ?? FileManager.default.temporaryDirectory.appendingPathComponent("heres-\(UUID().uuidString)", isDirectory: true)
        root = self.directory.appendingPathComponent("repo", isDirectory: true)
        environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }.merging([
            "HOME": self.directory.path, "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_AUTHOR_NAME": "Test Author", "GIT_AUTHOR_EMAIL": "author@example.com",
            "GIT_COMMITTER_NAME": "Test Committer", "GIT_COMMITTER_EMAIL": "committer@example.com",
        ]) { $1 }
        clock = Clock()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try run(arguments)
    }

    private init(worktree: URL, of repo: RepoBuilder) {
        git = repo.git
        directory = repo.directory
        root = worktree
        environment = repo.environment
        clock = repo.clock
    }

    /// A builder working in a linked worktree's folder, sharing this one's config, identities and commit dates.
    public func builder(forWorktree folder: URL) -> RepoBuilder {
        RepoBuilder(worktree: folder, of: self)
    }

    /// Writes a UTF-8 text file at a path relative to the root, creating its folders.
    public func write(_ path: String, _ text: String) throws {
        try write(path, bytes: Data(text.utf8))
    }

    /// Writes a file's bytes at a path relative to the root, creating its folders.
    public func write(_ path: String, bytes: Data) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: url)
    }

    /// Moves a file in the work tree, creating the destination's folders.
    public func move(_ path: String, to newPath: String) throws {
        let destination = root.appendingPathComponent(newPath)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: root.appendingPathComponent(path), to: destination)
    }

    /// Deletes a file from the work tree.
    public func delete(_ path: String) throws {
        try FileManager.default.removeItem(at: root.appendingPathComponent(path))
    }

    /// Sets a file's POSIX permissions, such as `0o755` to make it executable.
    public func chmod(_ path: String, _ permissions: Int) throws {
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: root.appendingPathComponent(path).path)
    }

    /// Sets a file's, folder's or symlink's own modification time, a fixed past date by default, without changing its content, so git sees it as stat-dirty.
    public func touch(_ path: String, at date: Date = Date(timeIntervalSince1970: 1_600_000_000)) throws {
        let time = timeval(tv_sec: Int(date.timeIntervalSince1970.rounded(.down)), tv_usec: 0)
        guard lutimes(root.appendingPathComponent(path).path, [time, time]) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    /// Creates a symbolic link at a path relative to the root, pointing at a destination as given, creating its folders.
    public func symlink(_ path: String, to destination: String) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: url.path, withDestinationPath: destination)
    }

    /// Creates an empty repository in a folder of the work tree, creating the folder.
    public func initRepository(in folder: String) throws {
        try run(["init", "-q", "-b", "main", folder])
    }

    /// Stages a file's changes without committing them.
    public func stage(_ path: String) throws {
        try run(["add", "--", path])
    }

    /// Moves a file with `git mv`, staging the move, and creates the destination's folders.
    public func stageMove(_ path: String, to newPath: String) throws {
        try FileManager.default.createDirectory(at: root.appendingPathComponent(newPath).deletingLastPathComponent(), withIntermediateDirectories: true)
        try run(["mv", "--", path, newPath])
    }

    /// Deletes a file with `git rm`, staging the deletion.
    public func stageDeletion(_ path: String) throws {
        try run(["rm", "-q", "--", path])
    }

    /// Leaves a path unmerged as a conflicted merge would: HEAD's version as the base when it has one, both sides staged, and markers in the work tree.
    public func conflict(_ path: String, ours: String, theirs: String) throws {
        let base = try? revParse("HEAD:" + path)
        let (oursId, theirsId) = (try hashObject(ours), try hashObject(theirs))
        let stages = (base.map { "100644 \($0) 1\t\(path)\n" } ?? "") + "100644 \(oursId) 2\t\(path)\n100644 \(theirsId) 3\t\(path)\n"
        try run(["update-index", "--index-info"], input: "0 \(String(repeating: "0", count: 40))\t\(path)\n" + stages)
        try write(path, "<<<<<<< ours\n\(ours)=======\n\(theirs)>>>>>>> theirs\n")
    }

    /// Stages every change, commits it, by `author` (`Name <email>`) when given, and returns its hash; `allowEmpty` permits a commit without changes.
    @discardableResult
    public func commit(_ message: String, allowEmpty: Bool = false, author: String? = nil) throws -> String {
        try run(["add", "-A"])
        clock.commits += 1
        try run(
            ["commit", "-q", "-m", message] + (allowEmpty ? ["--allow-empty"] : []) + (message.isEmpty ? ["--allow-empty-message"] : [])
                + (author.map { ["--author=" + $0] } ?? [])
        )
        return try revParse("HEAD")
    }

    /// Creates a branch at HEAD or at a revision, without checking it out.
    public func branch(_ name: String, at revision: String = "HEAD") throws {
        try run(["branch", name, revision])
    }

    /// Deletes a branch, merged or not.
    public func deleteBranch(_ name: String) throws {
        try run(["branch", "-D", name])
    }

    /// Checks out a branch or a revision.
    public func checkout(_ revision: String) throws {
        try run(["checkout", "-q", revision])
    }

    /// Checks out a new branch with no commits, keeping the index and work tree; HEAD is unborn until the next commit.
    public func checkoutOrphan(_ branch: String) throws {
        try run(["checkout", "-q", "--orphan", branch])
    }

    /// Adds a linked worktree on a new branch, in a folder beside the repo, and returns its top level.
    public func addWorktree(branch: String) throws -> URL {
        let folder = directory.appendingPathComponent(branch, isDirectory: true)
        try run(["worktree", "add", "-q", "-b", branch, folder.path])
        return folder
    }

    /// Adds a linked worktree on an existing branch, in a named folder beside the repo, and returns its top level.
    public func addWorktree(checkingOut branch: String, folder name: String) throws -> URL {
        let folder = directory.appendingPathComponent(name, isDirectory: true)
        try run(["worktree", "add", "-q", folder.path, branch])
        return folder
    }

    /// Adds a linked worktree on a detached HEAD at a revision, in a named folder beside the repo, and returns its top level.
    public func addWorktree(detachedAt revision: String, folder name: String) throws -> URL {
        let folder = directory.appendingPathComponent(name, isDirectory: true)
        try run(["worktree", "add", "-q", "--detach", folder.path, revision])
        return folder
    }

    /// Locks a linked worktree, with a reason or without one.
    public func lockWorktree(_ folder: URL, reason: String?) throws {
        try run(["worktree", "lock"] + (reason.map { ["--reason", $0] } ?? []) + [folder.path])
    }

    /// Merges branches into the current branch with a merge commit, an octopus merge for several, by `author` (`Name <email>`) when given; returns its hash.
    @discardableResult
    public func merge(_ branches: [String], message: String, author: String? = nil) throws -> String {
        clock.commits += 1
        try run(["merge", "-q", "--no-ff", "-m", message] + branches, identity: try author.map(Self.authorEnvironment) ?? [:])
        return try revParse("HEAD")
    }

    /// Commits a branch's changes since its merge base as one commit on the current branch, without a second parent, by `author` when given; returns its hash.
    @discardableResult
    public func squashMerge(_ branch: String, message: String, author: String? = nil) throws -> String {
        try run(["merge", "-q", "--squash", branch])
        return try commit(message, author: author)
    }

    /// Creates a lightweight tag, or an annotated one when given a message.
    public func tag(_ name: String, at revision: String = "HEAD", message: String? = nil) throws {
        try run(["tag"] + (message.map { ["-a", "-m", $0] } ?? []) + [name, revision])
    }

    /// Points a ref at a revision, such as a remote branch that was never fetched.
    public func updateRef(_ ref: String, to revision: String) throws {
        try run(["update-ref", ref, revision])
    }

    /// Points a symbolic ref at another ref, such as `refs/remotes/origin/HEAD` at `refs/remotes/origin/main`.
    public func symbolicRef(_ ref: String, to target: String) throws {
        try run(["symbolic-ref", ref, target])
    }

    /// Sets a key in the repo's own config.
    public func config(_ key: String, _ value: String) throws {
        try run(["config", key, value])
    }

    /// Adds a value to a multi-valued key in the repo's own config.
    public func addConfig(_ key: String, _ value: String) throws {
        try run(["config", "--add", key, value])
    }

    /// Returns a key's value in the config git reads in the repo, or nil when it is unset.
    public func configValue(_ key: String) throws -> String? {
        do {
            return try run(["config", "--get", key]).trimmingCharacters(in: .newlines)
        } catch let error as RepoBuilderError where error.exitCode == 1 {
            return nil
        }
    }

    /// Returns the checked-out branch's full ref name, or nil when HEAD is detached.
    public func checkedOutBranch() throws -> String? {
        do {
            return try run(["symbolic-ref", "-q", "HEAD"]).trimmingCharacters(in: .newlines)
        } catch let error as RepoBuilderError where error.exitCode == 1 {
            return nil
        }
    }

    /// Returns the stash entries' subjects, newest first.
    public func stashList() throws -> [String] {
        try run(["stash", "list", "--format=%gs"]).split(separator: "\n").map(String.init)
    }

    /// Marks a tracked file assume-unchanged, so git no longer sees its changes in the work tree.
    public func assumeUnchanged(_ path: String) throws {
        try run(["update-index", "--assume-unchanged", "--", path])
    }

    /// Returns the object id a revision names, such as `HEAD~1` or `HEAD:README.md`.
    public func revParse(_ revision: String) throws -> String {
        try run(["rev-parse", "--verify", "-q", revision]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Deletes the temporary directory and the repo in it.
    public func remove() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func hashObject(_ text: String) throws -> String {
        try run(["hash-object", "-w", "--stdin"], input: text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func authorEnvironment(_ author: String) throws -> [String: String] {
        guard let match = author.wholeMatch(of: /(.+) <([^<>]+)>/) else {
            throw RepoBuilderError(arguments: ["--author=" + author], exitCode: 1, output: "expected an author as Name <email>")
        }
        return ["GIT_AUTHOR_NAME": String(match.1), "GIT_AUTHOR_EMAIL": String(match.2)]
    }

    @discardableResult
    private func run(_ arguments: [String], input: String? = nil, identity: [String: String] = [:]) throws -> String {
        let date = "@\(1_700_000_000 + clock.commits * 60) +0000"
        let process = Process()
        process.executableURL = git
        process.arguments = arguments
        process.currentDirectoryURL = root
        process.environment = environment.merging(identity.merging(["GIT_AUTHOR_DATE": date, "GIT_COMMITTER_DATE": date]) { $1 }) { $1 }
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        if let input {
            // written before git starts: the helpers' inputs fit in a pipe's buffer
            let inputPipe = Pipe()
            try inputPipe.fileHandleForWriting.write(contentsOf: Data(input.utf8))
            try inputPipe.fileHandleForWriting.close()
            process.standardInput = inputPipe
        } else {
            process.standardInput = FileHandle.nullDevice
        }
        try process.run()
        let output = String(decoding: try pipe.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw RepoBuilderError(arguments: arguments, exitCode: process.terminationStatus, output: output)
        }
        return output
    }
}

// shared by a repo's builder and its worktrees' builders, so their commits' dates keep advancing
private final class Clock {
    var commits = 0
}

/// A git command the builder ran exited with a non-zero code.
public struct RepoBuilderError: Error, CustomStringConvertible {
    public let arguments: [String]
    public let exitCode: Int32
    public let output: String

    public var description: String {
        "git \(arguments.joined(separator: " ")) exited with \(exitCode): \(output)"
    }
}
