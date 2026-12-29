import Foundation
import GitCore
import RepoBuilder

let usage = """
    Usage: make-fixtures
               Records the scripted repo into web/test/fixtures/scripted.json, its note set into scripted-notes.json,
               its work tree after an agent's edits into scripted-edited.json, the Settings page's reply on the
               default settings into settings.json, the modes replies into modes.json, and the website repo into
               website.json.
           make-fixtures --from <repo> [--commits <n>] [--name <name>]
               Records a repo's refs, log and newest n commits (default 200) into web/dev-fixtures/<name>.json,
               named after the repo's folder by default.
    """

let webRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("web", isDirectory: true)

/// A failure of the tool, printed as its message.
struct ToolError: Error, CustomStringConvertible {
    let description: String
}

/// The command line: no options for the scripted repo, or `--from` with its options.
struct Options {
    var source: URL?
    var commits = 200
    var name: String?

    init(arguments: [String]) throws {
        var rest = arguments[...]
        var needsSource = false
        func value(of option: String) throws -> String {
            guard let value = rest.popFirst() else { throw ToolError(description: "\(option) needs a value.\n\(usage)") }
            return value
        }
        while let option = rest.popFirst() {
            switch option {
            case "--from": source = URL(fileURLWithPath: (try value(of: option) as NSString).expandingTildeInPath, isDirectory: true)
            case "--commits":
                guard let count = Int(try value(of: option)), count >= 0 else { throw ToolError(description: "--commits needs a count.\n\(usage)") }
                commits = count
                needsSource = true
            case "--name":
                let name = try value(of: option)
                guard !name.isEmpty, !name.contains("/"), !name.hasPrefix(".") else {
                    throw ToolError(description: "--name needs a file name without \"/\" or a leading \".\".")
                }
                self.name = name
                needsSource = true
            default: throw ToolError(description: "Unknown option \(option).\n\(usage)")
            }
        }
        if needsSource, source == nil {
            throw ToolError(description: "--commits and --name need --from.\n\(usage)")
        }
    }
}

/// Records bridge replies from one repo, one per distinct request, and writes them as a fixture file.
@MainActor
final class Recorder {
    private struct Entry: Encodable {
        let kind: String, params: [String: JSONValue], reply: JSONValue
    }

    private struct FixtureFile: Encodable {
        let version: Int, name: String, requests: [Entry]
    }

    private let client: GitClient
    private let name: String
    private let paths: [(real: String, recorded: String)]
    private var entries: [String: Entry] = [:]
    private(set) var failures: [String] = []

    /// Records from a client, writing each real folder path in `paths` as its mapped path in the `refs` reply's worktrees output and the replies holding paths.
    init(client: GitClient, name: String, paths: [String: String] = [:]) {
        self.client = client
        self.name = name
        self.paths = paths.sorted { $0.key.count > $1.key.count }.map { (real: $0.key, recorded: $0.value) }
    }

    /// Decodes a request as the bridge does, runs it and records its reply; returns the reply's data, or nil when it failed.
    @discardableResult
    func record(_ kind: String, _ params: [String: JSONValue] = [:]) async throws -> [String: JSONValue]? {
        let key = kind + " " + (try Self.canonical(params))
        if let entry = entries[key] { return Self.data(of: entry.reply) }

        let reply: BridgeReply
        switch try BridgeRequest.decode(kind: kind, params: params) {
        case .repoInfo:
            guard case .success(var data) = BridgeReply.repoInfo(client.repo) else { preconditionFailure("repo info always succeeds") }
            data["root"] = .string("/fixtures/\(name)")
            reply = .success(data)
        case .git(.refs):
            reply = recordingPaths(await BridgeReply.run(.refs, on: client))
        case .worktrees(let full):
            reply = recordingPaths(inData: await BridgeReply.worktrees(full: full, on: client))
        case .cleanupCandidates:
            reply = recordingPaths(inData: await BridgeReply.cleanupCandidates(on: client))
        case .git(let request):
            reply = await BridgeReply.run(request, on: client)
        case .prefs, .setPrefs, .copyText, .takeNavigation, .showWorktree, .setSelection, .sendSelection, .setReview, .sendReview, .takeReplies, .contextMenu,
             .revealInFinder, .link, .agentStatus, .takeAutoFetch, .mode, .turnOnTool, .revealSaved:
            throw ToolError(description: "\(kind) is answered by the bridge itself and isn't recorded.")
        case .action, .removeWorktree, .cleanUp, .switchBranch, .createBranch, .getBack, .undoGetBack, .saveCopy:
            throw ToolError(description: "\(kind) is an action that writes to the repo and isn't recorded.")
        }
        if case .failure(_, let message) = reply { failures.append("\(key): \(message)") }
        entries[key] = Entry(kind: kind, params: params, reply: reply.json)
        return Self.data(of: reply.json)
    }

    /// Writes the recorded requests, sorted by kind then params, as a fixture file.
    func write(to file: URL) throws {
        let requests = entries.sorted { $0.key < $1.key }.map(\.value)
        try writeFixture(FixtureFile(version: 1, name: name, requests: requests), to: file)
    }

    private func recordingPaths(_ reply: BridgeReply) -> BridgeReply {
        guard case .success(var data) = reply, case .string(let worktrees) = data["worktrees"] else { return reply }
        let lines = worktrees.split(separator: "\0", omittingEmptySubsequences: false).map { line in
            guard line.hasPrefix("worktree ") else { return String(line) }
            let path = String(line.dropFirst("worktree ".count))
            // the longest real path comes first, so the repo's own folder wins over the folder holding it
            guard let match = paths.first(where: { path == $0.real || path.hasPrefix($0.real + "/") }) else { return String(line) }
            return "worktree " + match.recorded + path.dropFirst(match.real.count)
        }
        data["worktrees"] = .string(lines.joined(separator: "\0"))
        return .success(data)
    }

    private func recordingPaths(inData reply: BridgeReply) -> BridgeReply {
        guard case .success(let data) = reply else { return reply }
        return .success(data.mapValues(recordingPaths(in:)))
    }

    private func recordingPaths(in value: JSONValue) -> JSONValue {
        switch value {
        // the longest real path comes first, so the repo's own folder wins over the folder holding it
        case .string(let text): .string(paths.reduce(text) { $0.replacingOccurrences(of: $1.real, with: $1.recorded) })
        case .array(let items): .array(items.map(recordingPaths(in:)))
        case .object(let object): .object(object.mapValues(recordingPaths(in:)))
        case .null, .bool, .number: value
        }
    }

    private static func canonical(_ params: [String: JSONValue]) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(params), as: UTF8.self)
    }

    private static func data(of reply: JSONValue) -> [String: JSONValue]? {
        guard case .object(let reply) = reply, case .object(let data) = reply["data"] else { return nil }
        return data
    }
}

/// One file a commit changes: its paths, old mode and blobs from git's diff-tree raw entry.
struct Change {
    let path: String, oldPath: String?, oldMode: String, oldBlob: String, newBlob: String

    /// Reads the raw entries of `diff-tree -z --raw --numstat` output, which come before its numstat entries.
    static func parse(_ output: String) throws -> [Change] {
        var fields = output.split(separator: "\0", omittingEmptySubsequences: false).map(String.init)[...]
        func path() throws -> String {
            guard let field = fields.popFirst(), !field.isEmpty else { throw ToolError(description: "diff-tree output ended inside an entry: \(output)") }
            return field
        }

        var changes: [Change] = []
        while let meta = fields.first, meta.hasPrefix(":") {
            fields.removeFirst()
            let parts = meta.split(separator: " ").map(String.init)
            guard parts.count == 5, let status = parts[4].first else { throw ToolError(description: "Unexpected diff-tree raw entry: \(meta)") }
            let oldPath = try "RC".contains(status) ? path() : nil
            changes.append(Change(path: try path(), oldPath: oldPath, oldMode: String(parts[0].dropFirst()), oldBlob: parts[2], newBlob: parts[3]))
        }
        return changes
    }
}

/// Reads each ref's name, and whether HEAD is that branch, from `refs` data.
func refEntries(_ data: [String: JSONValue]?) throws -> [(name: String, isHead: Bool)] {
    guard case .string(let output) = data?["forEachRef"] else { throw ToolError(description: "The refs reply has no forEachRef output.") }
    return try output.split(separator: "\n").map { line in
        let fields = line.split(separator: "\0", omittingEmptySubsequences: false)
        guard fields.count == 5 else { throw ToolError(description: "Unexpected for-each-ref line: \(line)") }
        return (name: String(fields[2]), isHead: fields[4] == "*")
    }
}

/// Reads the upstream of HEAD's branch from `refs` data, or nil when HEAD is detached, its branch has none or the upstream ref is gone.
func headUpstream(_ data: [String: JSONValue]) throws -> String? {
    let refs = try refEntries(data)
    guard let head = refs.first(where: \.isHead)?.name else { return nil }
    guard case .string(let output) = data["upstreams"] else { throw ToolError(description: "The refs reply has no upstreams output.") }
    for line in output.split(separator: "\n") {
        let fields = line.split(separator: "\0", omittingEmptySubsequences: false)
        guard fields.count == 2 else { throw ToolError(description: "Unexpected upstreams line: \(line)") }
        if fields[0] == head { return refs.contains { $0.name == fields[1] } ? String(fields[1]) : nil }
    }
    return nil
}

/// Reads each commit's hash, parents and subject from `log` data, in the log's order.
func commits(_ data: [String: JSONValue]?) throws -> [(hash: String, parents: [String], subject: String)] {
    guard case .string(let output) = data?["log"] else { throw ToolError(description: "The log reply has no log output.") }
    var fields = output.split(separator: "\0", omittingEmptySubsequences: false)
    if fields.count % 7 == 1, fields.last == "" { fields.removeLast() }
    guard fields.count % 7 == 0 else { throw ToolError(description: "Unexpected log output: expected groups of 7 fields.") }
    return stride(from: 0, to: fields.count, by: 7).map { (at: Int) -> (hash: String, parents: [String], subject: String) in
        (hash: String(fields[at]), parents: fields[at + 1].split(separator: " ").map(String.init), subject: String(fields[at + 5]))
    }
}

/// Records a commit's details, its changes against each parent, and the diff and blobs of each change.
@MainActor
func recordCommit(_ commit: (hash: String, parents: [String], subject: String), with recorder: Recorder) async throws {
    try await recorder.record("commit", ["hash": .string(commit.hash)])
    for parent in commit.parents.isEmpty ? ["empty"] : commit.parents {
        try await recordChanges(of: commit.hash, against: parent, with: recorder)
    }
}

/// Records a commit's changes against a parent, or any base commit, and the diff and blobs of each change.
@MainActor
func recordChanges(of commit: String, against parent: String, with recorder: Recorder) async throws {
    let hash = JSONValue.string(commit)
    guard case .string(let diffTree) = try await recorder.record("changes", ["hash": hash, "parent": .string(parent)])?["diffTree"] else { return }
    for change in try Change.parse(diffTree) {
        var params: [String: JSONValue] = ["hash": hash, "parent": .string(parent), "path": .string(change.path)]
        if let oldPath = change.oldPath { params["oldPath"] = .string(oldPath) }
        try await recorder.record("fileDiff", params)
        let ids = [change.oldBlob, change.newBlob].filter { !$0.allSatisfy { $0 == "0" } }
        // every change, not only binary ones: an LFS pointer under `diff=lfs` without a driver diffs as text
        if !ids.isEmpty { try await recorder.record("blobs", ["ids": .array(ids.map(JSONValue.string))]) }
    }
}

/// Records the uncommitted changes against HEAD or a base commit, the diff of each one and the blob of each tracked change's old side.
@MainActor
func recordUncommitted(against base: String? = nil, with recorder: Recorder) async throws {
    guard let data = try await recorder.record("uncommitted", base.map { ["base": .string($0)] } ?? [:]) else { return }
    guard case .string(let head) = data["head"], case .string(let status) = data["status"], case .string(let diffIndex) = data["diffIndex"] else {
        throw ToolError(description: "The uncommitted reply lacks its head, status or diffIndex output.")
    }
    let parent = JSONValue.string(base ?? (head.isEmpty ? "empty" : head.trimmingCharacters(in: .newlines)))
    // diff-index prints diff-tree's raw format
    for change in try Change.parse(diffIndex) {
        var params: [String: JSONValue] = ["parent": parent, "path": .string(change.path)]
        if let oldPath = change.oldPath { params["oldPath"] = .string(oldPath) }
        try await recorder.record("uncommittedDiff", params)
        if !change.oldBlob.allSatisfy({ $0 == "0" }), change.oldMode != "160000" {
            try await recorder.record("blobs", ["ids": .array([.string(change.oldBlob)])])
        }
    }
    for record in status.split(separator: "\0") where record.hasPrefix("? ") && !record.hasSuffix("/") {
        try await recorder.record("untrackedDiff", ["path": .string(String(record.dropFirst(2)))])
    }
}

/// Records every request the scripted repo's UI can make into the committed fixtures, and the working-tree requests once it is edited.
@MainActor
func recordScripted() async throws {
    let repo = try ScriptedRepo.make()
    defer { try? repo.remove() }
    let client = try await isolatedClient(repo)
    // git prints worktree paths as real paths, like the top level it reports; linked worktrees sit beside the repo
    let root = URL(fileURLWithPath: client.repo.root)
    let recorder = Recorder(
        client: client, name: "scripted", paths: [root.path: "/fixtures/scripted", root.deletingLastPathComponent().path: "/fixtures"]
    )

    try await recorder.record("repoInfo")
    let refs = try refEntries(try await recorder.record("refs"))
    try await recorder.record("aheadBehind", ["upstream": .string("refs/remotes/origin/main")])
    try await recorder.record("tracks")
    for full in [false, true] { try await recorder.record("worktrees", ["full": .bool(full)]) }
    try await recorder.record("cleanupCandidates")
    let log = try await recorder.record("log", ["scope": .string("all")])
    // the page adds the other worktrees' detached HEADs to the All branches log
    let detachedHead = JSONValue.string(try repo.revParse("worktrees/agent-detached/HEAD"))
    let withHeads = try await recorder.record("log", ["scope": .string("all"), "heads": .array([detachedHead])])
    try await recorder.record("log", ["scope": .string("head")])
    for ref in refs { try await recorder.record("log", ["scope": .string(ref.name)]) }
    let all = try commits(log)
    for commit in try commits(withHeads) { try await recordCommit(commit, with: recorder) }
    try await recordUncommitted(with: recorder)

    func hash(of subject: String) throws -> String {
        guard let commit = all.first(where: { $0.subject == subject }) else {
            throw ToolError(description: "The scripted log has no commit \"\(subject)\".")
        }
        return commit.hash
    }
    let base = try hash(of: "Rename util"), tip = try hash(of: "Empty commit")
    try await recorder.record("log", ["scope": .string("range"), "base": .string(base), "head": .string(tip)])
    try await recordChanges(of: tip, against: base, with: recorder)
    try await recorder.record("log", ["scope": .string("range"), "base": .string(base)])
    try await recordUncommitted(against: base, with: recorder)
    try await recorder.record("log", ["scope": .string("range"), "base": .string(tip), "head": .string(tip)])
    try await recordChanges(of: tip, against: tip, with: recorder)

    guard recorder.failures.isEmpty else {
        throw ToolError(description: "Requests failed on the scripted repo:\n" + recorder.failures.joined(separator: "\n"))
    }
    let file = webRoot.appendingPathComponent("test/fixtures/scripted.json")
    try recorder.write(to: file)
    print("Wrote \(file.path)")

    let notesFile = webRoot.appendingPathComponent("test/fixtures/scripted-notes.json")
    try writeFixture(try scriptedNotes(hash: hash), to: notesFile)
    print("Wrote \(notesFile.path)")

    try ScriptedRepo.edit(repo)
    let edited = Recorder(client: client, name: "scripted-edited")
    try await recordUncommitted(with: edited)
    try await recordUncommitted(against: base, with: edited)
    guard edited.failures.isEmpty else {
        throw ToolError(description: "Requests failed on the scripted repo's edited work tree:\n" + edited.failures.joined(separator: "\n"))
    }
    let editedFile = webRoot.appendingPathComponent("test/fixtures/scripted-edited.json")
    try edited.write(to: editedFile)
    print("Wrote \(editedFile.path)")
}

/// Records the website repo's history, worktrees and uncommitted changes into the committed fixtures.
@MainActor
func recordWebsite() async throws {
    let repo = try WebsiteRepo.make()
    defer { try? repo.remove() }
    let client = try await isolatedClient(repo)
    let root = URL(fileURLWithPath: client.repo.root)
    let recorder = Recorder(
        client: client, name: "website", paths: [root.path: "/fixtures/website", root.deletingLastPathComponent().path: "/fixtures"]
    )

    try await recorder.record("repoInfo")
    try await recorder.record("refs")
    try await recorder.record("aheadBehind", ["upstream": .string("refs/remotes/origin/main")])
    try await recorder.record("tracks")
    for full in [false, true] { try await recorder.record("worktrees", ["full": .bool(full)]) }
    try await recorder.record("cleanupCandidates")
    let detachedHead = JSONValue.string(try repo.revParse("worktrees/quiet-river/HEAD"))
    let log = try await recorder.record("log", ["scope": .string("all"), "heads": .array([detachedHead])])
    for commit in try commits(log) { try await recordCommit(commit, with: recorder) }
    try await recordUncommitted(with: recorder)

    guard recorder.failures.isEmpty else {
        throw ToolError(description: "Requests failed on the website repo:\n" + recorder.failures.joined(separator: "\n"))
    }
    let file = webRoot.appendingPathComponent("test/fixtures/website.json")
    try recorder.write(to: file)
    print("Wrote \(file.path)")
}

/// Opens a client on a built repo, with git's home in its temporary folder so the user's own config stays out.
func isolatedClient(_ repo: RepoBuilder) async throws -> GitClient {
    let environment = ProcessInfo.processInfo.environment.merging(["HOME": repo.directory.path, "XDG_CONFIG_HOME": repo.directory.path]) { $1 }
    return try await GitClient.open(repo.root, runner: GitRunner(git: try GitLocator.find(), environment: environment))
}

/// The mock note set on the scripted repo's commits, found by subject: a note for each placement and Markdown form the page draws.
func scriptedNotes(hash: (String) throws -> String) throws -> NoteSet {
    // a nil commit is a note on the uncommitted changes
    func note(_ commit: String?, base: String? = nil, file: String? = nil, lines: String? = nil, side: LineRange.Side = .new, _ text: String) throws -> Note {
        let anchor = try NoteAnchor(
            commit: try commit.map { try CommitHash(hash($0)) }, uncommitted: commit == nil, base: try base.map { try CommitHash(hash($0)) },
            file: try file.map(RepoPath.init), lines: try lines.map { try LineRange($0, side: side) }
        )
        return try Note(anchor: anchor, text: text)
    }
    let main = "src/app/main.txt"
    return try NoteSet(title: "A tour of the scripted repo", notes: [
        note(
            "Edit main",
            "This commit edits main.txt in two hunks.\nThe notes after this one walk through them.\n\n"
                + "- a word change on line 3\n- an indentation change on line 16"
        ),
        note("Edit main", file: main, lines: "3", "The sum now adds `c` in place of `b`: **one word changes**, which the word diff highlights."),
        note("Edit main", file: main, lines: "3", "A second note on the same line stacks *after the first one*, in the set's order."),
        note(
            "Edit main", file: main, lines: "3", side: .old,
            "The removed line, on the old side:\n1. it added `b`\n2. the split layout shows this card in the old column"
        ),
        note("Edit main", file: main, lines: "5-9", "Lines 5 to 9 run past the first hunk, so this card sits under line 6, the last of them the diff shows."),
        note("Edit main", file: main, lines: "9-10", "Lines 9 and 10 fall between the two hunks, so this card waits at the top of the diff."),
        note("Edit main", file: "README.md", "This commit doesn't change the README, so this card waits in the details pane."),
        note("Empty commit", base: "Rename util", file: main, lines: "21", "Across the range, main.txt gains one line:\n\n```text\nline 21\n```"),
        note("Copy main", file: "src/app/copy.txt", "A note on a file without lines shows at the top of its diff, and the range stays open."),
        note("Binary and LFS", file: "assets/logo.png", lines: "1", "The logo is binary, so its diff shows no rows and this card goes to the top."),
        note(
            "Large file", file: "big.txt", lines: "2000-2002",
            "This file adds 4,000 lines, more than the diff shows before you ask for it, so this card waits at the top until the diff is shown. "
                + "Once it is, the card moves under line 2002, the last of its lines, and wraps at the pane's width rather than scrolling sideways with them."
        ),
        note(nil, base: "Rename util", file: "src/helpers.txt", lines: "1", "In the working tree, the helpers' first line is now in capitals."),
        note(nil, file: main, lines: "3", "# Not a heading\nA [link](https://example.com) and an <b>HTML tag</b> stay as typed,\n> as does a quote."),
    ])
}

/// Records the Settings page's `settings` reply on the default settings into the committed fixtures.
func recordSettings() throws {
    let reply = BridgeReply.success(AgentSettings.defaults.replyData(skillsFailure: nil))
    let request: JSONValue = .object(["kind": .string("settings"), "params": .object([:]), "reply": reply.json])
    let file = webRoot.appendingPathComponent("test/fixtures/settings.json")
    try writeFixture(JSONValue.object(["version": .number(1), "name": .string("settings"), "requests": .array([request])]), to: file)
    print("Wrote \(file.path)")
}

/// Records the Settings page's `modes` reply on an empty modes file, and the window page's `mode` reply of a repository in each mode.
func recordModes() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heres-modes-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("modes.json"), commonDir = "/fixtures/scripted/.git"
    func entry(_ kind: String, _ params: [String: JSONValue], _ data: [String: JSONValue]) -> JSONValue {
        .object(["kind": .string(kind), "params": .object(params), "reply": BridgeReply.success(data).json])
    }

    let settings = try ModeSettings.read(from: url)
    let modes = entry("modes", [:], settings.settingsReply())
    let engineering = entry("mode", ["mode": .string("engineering")], settings.windowReply(commonDir: commonDir))
    let product = entry(
        "mode", ["mode": .string("product")], try ModeSettings.setRepositoryMode(.product, commonDir: commonDir, in: url).windowReply(commonDir: commonDir)
    )
    let file = webRoot.appendingPathComponent("test/fixtures/modes.json")
    try writeFixture(JSONValue.object(["version": .number(1), "name": .string("modes"), "requests": .array([engineering, product, modes])]), to: file)
    print("Wrote \(file.path)")
}

/// Writes a value as pretty-printed JSON with sorted keys and plain slashes, ending in a newline, as the fixture files are.
func writeFixture(_ value: some Encodable, to file: URL) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    var data = try encoder.encode(value)
    data.append(0x0a)
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: file)
}

/// Records a real repo's refs and log, and the requests of its newest commits, into the local dev fixtures.
@MainActor
func recordRepo(_ source: URL, commits count: Int, name: String?) async throws {
    let client = try await GitClient.open(source, runner: GitRunner(git: try GitLocator.find(), environment: ProcessInfo.processInfo.environment))
    let name = name ?? client.repo.name
    let recorder = Recorder(client: client, name: name, paths: [client.repo.root: "/fixtures/\(name)"])

    try await recorder.record("repoInfo")
    if let refs = try await recorder.record("refs"), let upstream = try headUpstream(refs) {
        try await recorder.record("aheadBehind", ["upstream": .string(upstream)])
    }
    let log = try await recorder.record("log", ["scope": .string("all")])
    for commit in try commits(log).prefix(count) { try await recordCommit(commit, with: recorder) }

    for failure in recorder.failures { FileHandle.standardError.write(Data("Recorded a failure: \(failure)\n".utf8)) }
    let file = webRoot.appendingPathComponent("dev-fixtures/\(name).json")
    try recorder.write(to: file)
    print("Wrote \(file.path)")
}

do {
    let options = try Options(arguments: Array(CommandLine.arguments.dropFirst()))
    if let source = options.source {
        try await recordRepo(source, commits: options.commits, name: options.name)
    } else {
        try await recordScripted()
        try await recordWebsite()
        try recordSettings()
        try recordModes()
    }
} catch {
    FileHandle.standardError.write(Data("make-fixtures: \(error)\n".utf8))
    exit(1)
}
