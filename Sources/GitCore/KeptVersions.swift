import Foundation

/// Why Heres recorded a version: the files settled, kept changing, a Claude Code turn ended, the folder was opened or turned on,
/// or Get back kept the files before and after getting a version back, or after its Undo.
public enum VersionTrigger: String, Sendable, Codable { case settled, continuing, turn, opened, beforeGetBack, gotBack, undoneGetBack }

/// A recording as the keeper asks for it.
public struct VersionRequest: Sendable, Equatable {
    public let trigger: VersionTrigger
    /// The agent the version is credited to, or nil for Heres.
    public let agent: String?
    public let at: Date
    /// An existing folder outside the repository, where the temporary index lives while recording; a folder's history uses its own index.
    public let temporaryFolder: URL
    /// The author time of the version Get back took files from, for its versions before and after.
    public let from: Date?

    public init(trigger: VersionTrigger, agent: String?, at: Date, temporaryFolder: URL, from: Date? = nil) {
        self.trigger = trigger
        self.agent = agent
        self.at = at
        self.temporaryFolder = temporaryFolder
        self.from = from
    }
}

/// A version just recorded.
public struct KeptVersion: Sendable, Equatable {
    public let hash: CommitHash, ref: RefName, tree: String
    /// The version or commit it was compared with; nil for the empty tree.
    public let base: CommitHash?
    /// The number of paths that differ from the base.
    public let changeCount: Int
    /// The number of untracked files left out for their size.
    public let leftOut: Int
}

/// Heres' versions: commits of a worktree's files under `refs/heres/versions/<folder id>/<hash>`.
public enum KeptVersions {
    public static let refPrefix = "refs/heres/versions/"
    /// The size in bytes above which an untracked file is left out of a version.
    public static let largeFileLimit = 50 << 20
    /// The most changes a version's message lists; it counts the rest.
    public static let recordedChanges = 50
    static let subject = "Version kept by Heres"
    // the leave-out pathspecs' bytes, well within the argument list's limit
    private static let leftOutLimit = 256 << 10
    // the longest `delete <ref> <hash>` line, with 64-digit hashes, takes 174 bytes of update-ref's stdin
    static let deleteBatch = GitRunner.inputLimit / 174

    /// The 64-bit FNV-1a hash of a folder's RepoKey path, as 16 lowercase hex digits.
    public static func folderID(_ folder: RepoKey) -> String {
        hashDigits(folder.path)
    }

    /// The 64-bit FNV-1a hash of a text's UTF-8, as 16 lowercase hex digits.
    static func hashDigits(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        let digits = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - digits.count) + digits
    }

    /// The ref that keeps a folder's version.
    public static func ref(of folder: RepoKey, _ version: CommitHash) -> RefName {
        RefName(kept: refPrefix + folderID(folder) + "/" + version.value)
    }

    /// The version's message: the subject, then one JSON line, its changes cut to what fits git's stdin.
    static func message(folder: RepoKey, request: VersionRequest, changes: [TreeChange], leftOut: Int) -> String {
        let from = request.from.map { ",\"from\":\(Int($0.timeIntervalSince1970.rounded(.down)))" } ?? ""
        let head = "\(subject)\n\n{\"heres\":1,\"folder\":\(json(folder.path)),\"trigger\":\(json(request.trigger.rawValue))\(from),"
            + "\"agent\":\(request.agent.map(json) ?? "null"),\"changes\":["
        // the tail with every change counted as more is the longest it gets
        let longestTail = "],\"more\":\(changes.count),\"leftOut\":\(leftOut)}\n".utf8.count
        var listed: [String] = [], size = head.utf8.count + longestTail
        for change in changes.prefix(recordedChanges) {
            let entry = "[\(json(change.status)),\(json(change.path))]"
            let added = entry.utf8.count + (listed.isEmpty ? 0 : 1)
            guard size + added <= GitRunner.inputLimit else { break }
            listed.append(entry)
            size += added
        }
        return head + listed.joined(separator: ",") + "],\"more\":\(changes.count - listed.count),\"leftOut\":\(leftOut)}\n"
    }

    /// Throws `failed` naming the first path whose pathspec would take the leave-out arguments past their limit.
    static func checkLeftOut(_ paths: [RepoPath]) throws(GitError) {
        var size = 0
        for path in paths {
            size += ":(exclude,literal)".utf8.count + path.value.utf8.count + 1
            guard size <= leftOutLimit else {
                throw .failed(exitCode: 0, stderr: "Heres couldn't leave out “\(path.value)” from the version: too many large files to leave out.")
            }
        }
    }

    private static func json(_ text: String) -> String {
        var escaped = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": escaped += "\\\""
            case "\\": escaped += "\\\\"
            case "\n": escaped += "\\n"
            case "\t": escaped += "\\t"
            case _ where scalar.value < 0x20: escaped += String(format: "\\u%04x", scalar.value)
            default: escaped.unicodeScalars.append(scalar)
            }
        }
        return escaped + "\""
    }
}

/// Which of a folder's versions Heres keeps.
public enum VersionRetention {
    private static let day: TimeInterval = 86_400

    /// The versions to delete: all but every one from the last 24 hours, the newest of each hour for 7 days, the newest of each day for 90 days.
    public static func expired(_ versions: [(hash: CommitHash, time: Date)], now: Date, calendar: Calendar) -> Set<CommitHash> {
        // versions after now are kept, and don't count as the newest of their hour or day
        let past = versions.filter { $0.time <= now }.sorted { $0.time != $1.time ? $0.time > $1.time : $0.hash.value > $1.hash.value }
        var kept = Set(past.filter { now.timeIntervalSince($0.time) <= day }.map(\.hash))
        kept.formUnion(newest(of: past, within: 7 * day, by: [.era, .year, .month, .day, .hour], now: now, calendar: calendar))
        kept.formUnion(newest(of: past, within: 90 * day, by: [.era, .year, .month, .day], now: now, calendar: calendar))
        return Set(past.map(\.hash)).subtracting(kept)
    }

    // the first of each calendar period among versions sorted newest first, over the span before now
    private static func newest(
        of versions: [(hash: CommitHash, time: Date)], within span: TimeInterval, by period: Set<Calendar.Component>, now: Date, calendar: Calendar
    ) -> [CommitHash] {
        var periods: Set<DateComponents> = [], newest: [CommitHash] = []
        for version in versions where now.timeIntervalSince(version.time) <= span {
            if periods.insert(calendar.dateComponents(period, from: version.time)).inserted { newest.append(version.hash) }
        }
        return newest
    }
}

/// A Heres version's ref, as `versionTimes` lists it.
struct VersionRef {
    let ref: RefName, hash: CommitHash, folderID: String, time: Date

    /// Reads `versionTimes`; throws `failed` naming the ref of a line that isn't a version's.
    static func list(parsing output: String) throws(GitError) -> [VersionRef] {
        guard output.isEmpty || output.hasSuffix("\n") else { throw GitClient.malformed("for-each-ref", "each version on a line ending in a newline") }
        var refs: [VersionRef] = []
        for line in output.split(separator: "\n") {
            let fields = line.split(separator: "\u{0}", omittingEmptySubsequences: false)
            let name = fields[0], parts = name.dropFirst(KeptVersions.refPrefix.utf8.count).split(separator: "/", omittingEmptySubsequences: false)
            guard name.hasPrefix(KeptVersions.refPrefix), parts.count == 2, parts[0].wholeMatch(of: /[0-9a-f]{16}/) != nil,
                GitClient.fullHash(parts[1]) != nil, fields.count == 3, let hash = GitClient.fullHash(fields[1]), let seconds = Int(fields[2])
            else {
                throw GitClient.malformed("for-each-ref", "a Heres version's ref, commit and committer time, got \(name)")
            }
            refs.append(VersionRef(
                ref: RefName(kept: String(name)), hash: hash, folderID: String(parts[0]), time: Date(timeIntervalSince1970: TimeInterval(seconds))
            ))
        }
        return refs
    }
}

/// One path a version changes: git's status letter and the path.
struct TreeChange: Equatable {
    let status: String
    let path: String

    /// Reads `diff-tree -z --name-status --no-renames`; throws `failed` naming what was expected.
    static func list(parsing output: String) throws(GitError) -> [TreeChange] {
        var fields = output.split(separator: "\u{0}", omittingEmptySubsequences: false)
        guard fields.removeLast().isEmpty, fields.count.isMultiple(of: 2) else {
            throw GitClient.malformed("diff-tree", "a status and a path, each ending in NUL")
        }
        var changes: [TreeChange] = []
        for index in stride(from: 0, to: fields.count, by: 2) {
            let (status, path) = (fields[index], fields[index + 1])
            guard ["A", "D", "M", "T"].contains(status), !path.isEmpty else {
                throw GitClient.malformed("diff-tree", "a status A, D, M or T and a path, got \(status) \(path)")
            }
            changes.append(TreeChange(status: String(status), path: String(path)))
        }
        return changes
    }
}

extension RefName {
    // GitCore's own refs, named from hex digits
    fileprivate init(kept value: String) {
        self.value = value
    }
}

extension GitClient {
    /// Records the worktree's files as a version, which a folder's history makes its HEAD and index; nil when they equal the version they compare with.
    public func recordVersion(_ request: VersionRequest) async throws(GitError) -> KeptVersion? {
        let folder = RepoKey(root: repo.root), inHistory = repo.history == "heres"
        let index = inHistory
            ? URL(fileURLWithPath: repo.gitDir).appendingPathComponent("index")
            : request.temporaryFolder.appendingPathComponent("heres-index-\(UUID().uuidString)")
        defer {
            if !inHistory {
                for file in [index.path, index.path + ".lock"] { try? FileManager.default.removeItem(atPath: file) }
            }
        }
        if !inHistory { try copyIndex(to: index) }
        let (tree, large) = try await stageWorktree(index: index)

        let head = try await resolveCommit(Revision("HEAD"))
        let base = inHistory ? head : try await newestVersion(of: folder, recordedOn: head) ?? head
        let changes = try TreeChange.list(parsing: try await git(.treeChanges(from: base.map(Parent.commit) ?? .emptyTree, to: tree, emptyTree: emptyTree)))
        guard !changes.isEmpty else { return nil }

        let message = KeptVersions.message(folder: folder, request: request, changes: changes, leftOut: large.count)
        let parent = inHistory ? nil : head
        let hash = try Self.objectID(try await git(.commitTree(tree, parent: parent, message: message, at: request.at)), command: "commit-tree")
        let ref = KeptVersions.ref(of: folder, hash)
        _ = try await git(.createRef(ref, at: hash))
        if inHistory { _ = try await git(.moveHead(to: hash)) }
        return KeptVersion(hash: hash, ref: ref, tree: tree.value, base: base, changeCount: changes.count, leftOut: large.count)
    }

    /// The tree of the worktree's files as recording would take them, written with a temporary index; writes objects only.
    public func currentTree(temporaryFolder: URL) async throws(GitError) -> String {
        try await worktreeTree(temporaryFolder: temporaryFolder).value
    }

    /// `currentTree` as an object id.
    func worktreeTree(temporaryFolder: URL) async throws(GitError) -> CommitHash {
        let index = temporaryFolder.appendingPathComponent("heres-index-\(UUID().uuidString)")
        defer {
            for file in [index.path, index.path + ".lock"] { try? FileManager.default.removeItem(atPath: file) }
        }
        try copyIndex(to: index)
        return try await stageWorktree(index: index).tree
    }

    /// Deletes, per folder, the versions retention doesn't keep, then prunes a folder's history; returns how many it deleted.
    public func pruneVersions(now: Date, calendar: Calendar) async throws(GitError) -> Int {
        var expired: [VersionRef] = []
        for folder in Dictionary(grouping: try VersionRef.list(parsing: try await git(.versionTimes)), by: \.folderID).values {
            let hashes = VersionRetention.expired(folder.map { (hash: $0.hash, time: $0.time) }, now: now, calendar: calendar)
            expired += folder.filter { hashes.contains($0.hash) }
        }
        try await delete(expired)
        if repo.history == "heres" && !expired.isEmpty { try await collectGarbage() }
        return expired.count
    }

    /// The number of Heres versions in the repository, every folder's.
    public func versionCount() async throws(GitError) -> Int {
        let output = try await git(.versions)
        // each record ends in NUL and a newline, which no field holds
        guard output.isEmpty || output.hasSuffix("\u{0}\n") else { throw Self.malformed("for-each-ref", "each version ending in NUL and a newline") }
        return output.ranges(of: "\u{0}\n").count
    }

    /// Deletes every Heres version in the repository.
    public func deleteVersions() async throws(GitError) {
        try await delete(try VersionRef.list(parsing: try await git(.versionTimes)))
    }

    private func delete(_ versions: [VersionRef]) async throws(GitError) {
        for start in stride(from: 0, to: versions.count, by: KeptVersions.deleteBatch) {
            let batch = versions[start..<min(start + KeptVersions.deleteBatch, versions.count)]
            _ = try await git(.deleteRefs(batch.map { (ref: $0.ref, hash: $0.hash) }))
        }
    }

    private func collectGarbage() async throws(GitError) {
        precondition(repo.history == "heres", "gc runs only in Heres' histories, never in the user's repositories")
        _ = try await git(.collectGarbage)
    }

    private func copyIndex(to copy: URL) throws(GitError) {
        let index = URL(fileURLWithPath: repo.gitDir).appendingPathComponent("index")
        guard FileManager.default.fileExists(atPath: index.path) else { return }
        do {
            try FileManager.default.copyItem(at: index, to: copy)
        } catch {
            throw .failed(exitCode: -1, stderr: "Could not copy the index to \(copy.path): \(error.localizedDescription)")
        }
    }

    // stages the worktree's files into the index, leaving out large untracked files and unborn embedded repositories, and writes its tree
    private func stageWorktree(index: URL) async throws(GitError) -> (tree: CommitHash, large: [RepoPath]) {
        let (large, unborn) = try await untrackedToLeaveOut(index: index.path)
        try KeptVersions.checkLeftOut(large + unborn)
        _ = try await git(.addAll(index: index.path, leavingOut: large + unborn))
        return (try Self.objectID(try await git(.writeTree(index: index.path)), command: "write-tree"), large)
    }

    // untracked files over the limit, and embedded repositories without a commit, which `add` refuses
    private func untrackedToLeaveOut(index: String) async throws(GitError) -> (large: [RepoPath], unborn: [RepoPath]) {
        var large: [RepoPath] = [], unborn: [RepoPath] = []
        for record in try StatusRecord.list(parsing: try await git(.untrackedStatus(index: index))) where record.kind == .untracked {
            let path = try RepoPath(record.path)
            if let size = try workingSize(path) {
                if size > KeptVersions.largeFileLimit { large.append(path) }
            } else if Self.attributes(of: path, in: root)?[.type] as? FileAttributeType == .typeDirectory,
                try await runner.withoutGitDir.run(.head, in: root.appendingPathComponent(path.value, isDirectory: true)).isEmpty {
                unborn.append(path)
            }
        }
        return (large, unborn)
    }

    func newestVersion(of folder: RepoKey, recordedOn head: CommitHash?) async throws(GitError) -> CommitHash? {
        let output = try await git(.newestVersion(of: folder))
        guard !output.isEmpty else { return nil }
        let fields = output.dropLast().split(separator: "\u{0}", omittingEmptySubsequences: false)
        guard output.hasSuffix("\n"), fields.count == 2, let version = Self.fullHash(fields[0]), fields[1].isEmpty || Self.fullHash(fields[1]) != nil else {
            throw Self.malformed("for-each-ref", "a version's hash, NUL and its parent on one line")
        }
        return String(fields[1]) == (head?.value ?? "") ? version : nil
    }

    private static func objectID(_ output: String, command: String) throws(GitError) -> CommitHash {
        guard output.hasSuffix("\n"), let id = fullHash(output.dropLast()) else { throw malformed(command, "an object id on one line") }
        return id
    }
}
