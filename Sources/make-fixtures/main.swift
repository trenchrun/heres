import CoreGraphics
import FilePreviews
import Foundation
import GitCore
import ImageIO
import PDFPages
import RepoBuilder
import UniformTypeIdentifiers

let usage = """
    Usage: make-fixtures
               Records the scripted repo into web/test/fixtures/scripted.json, its note set into scripted-notes.json,
               its work tree after an agent's edits into scripted-edited.json, the Settings page's reply on the
               default settings into settings.json, the modes replies into modes.json, the website repo into
               website.json, the book repo into book.json, its note set into book-notes.json, the data repo into
               data.json, its note set into data-notes.json, the office repo into office.json, its note set into
               office-notes.json, the media repo with macOS's pictures of its files into media.json, its note set into
               media-notes.json, the app repo with its kept notes into app.json, its note set into app-notes.json, the
               Next.js site's repo into nextsite.json, the folder without git, read through its history, into folder.json,
               and the mock picture into picture.json.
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
    private let pdfs: PDFReader
    private let previews: FilePreviewReader
    private let name: String
    private let root: String
    private let paths: [(real: String, recorded: String)]
    private let versionNotes: URL?
    private let sitePictures: URL?
    private var entries: [String: Entry] = [:]
    private(set) var failures: [String] = []
    /// The fingerprints of the pages whose drawing is recorded.
    var drawnPages: Set<String> = []

    /// Records from a client at `root`, `/fixtures/<name>` by default, mapping the real folder paths in `paths`, with the stores given.
    init(client: GitClient, name: String, root: String? = nil, paths: [String: String] = [:], versionNotes: URL? = nil, sitePictures: URL? = nil) {
        self.client = client
        self.versionNotes = versionNotes
        self.sitePictures = sitePictures
        self.pdfs = PDFReader(client: client)
        self.previews = FilePreviewReader(client: client, copies: PreviewCopies(folder: PreviewCopies.processFolder), side: recordedPictureSide)
        self.name = name
        self.root = root ?? "/fixtures/\(name)"
        self.paths = paths.sorted { $0.key.count > $1.key.count }.map { (real: $0.key, recorded: $0.value) }
    }

    /// Decodes a request as the bridge does, runs it and records its reply; returns the reply's data, or nil when it failed.
    @discardableResult
    func record(_ kind: String, _ params: [String: JSONValue] = [:]) async throws -> [String: JSONValue]? {
        let key = kind + " " + (try Self.canonical(params))
        if let entry = entries[key] { return Self.data(of: entry.reply) }

        let reply: BridgeReply
        let request = try BridgeRequest.decode(kind: kind, params: params)
        switch request {
        case .repoInfo:
            guard case .success(var data) = BridgeReply.repoInfo(client.repo) else { preconditionFailure("repo info always succeeds") }
            data["root"] = .string(root)
            reply = .success(data)
        case .git(.refs):
            reply = recordingPaths(await BridgeReply.run(.refs, on: client))
        case .git(.versions):
            reply = recordingPaths(inData: await BridgeReply.run(.versions, on: client))
        case .worktrees(let full):
            reply = recordingPaths(inData: await BridgeReply.worktrees(full: full, on: client))
        case .cleanupCandidates:
            reply = recordingPaths(inData: await BridgeReply.cleanupCandidates(on: client))
        case .combinedDrafts(let bases, let tips):
            reply = await BridgeReply.combinedDrafts(bases: bases, tips: tips, on: client)
        case .git(.commitReplies):
            throw ToolError(description: "\(kind) names a review's random code and isn't recorded.")
        case .git(let gitRequest):
            reply = await BridgeReply.run(gitRequest, on: client)
        case .pdf, .pdfPage:
            reply = await pdfs.reply(to: request)
        case .filePreview:
            reply = await previews.reply(to: request)
        case .versionNotes(let notesRequest):
            guard let versionNotes else { throw ToolError(description: "\(kind) reads a version notes store, which this recording has none of.") }
            reply = recordingPaths(inData: BridgeReply.versionNotes(notesRequest, commonDir: client.repo.commonDir, in: versionNotes))
        case .sitePictures(let hash):
            guard let sitePictures else { throw ToolError(description: "\(kind) reads a site pictures store, which this recording has none of.") }
            let tree = try await client.tree(of: hash)
            reply = .sitePictures(try SitePictures.pictures(tree: tree, commonDir: client.repo.commonDir, in: sitePictures))
        case .prefs, .setPrefs, .copyText, .takeNavigation, .showWorktree, .setSelection, .sendSelection, .setReview, .sendReview, .takeReplies, .contextMenu,
             .revealInFinder, .link, .agentStatus, .takeAutoFetch, .mode, .setTool, .preview, .previewCommand, .chooseSiteFolder, .screenshot,
             .discardScreenshots, .copyScreenshots, .importPicture, .choosePicture, .markPicture, .previewPinMode, .previewPins, .revealSaved,
             .keptVersions, .setKeptVersions, .servers, .startServer, .stopServer, .takeSitePicture, .keepSitePicture, .claudeCommand, .sendToCloud,
             .openCloudSession, .openQuickLook:
            throw ToolError(description: "\(kind) is answered by the bridge itself and isn't recorded.")
        case .activity:
            throw ToolError(description: "activity depends on when it's read and isn't recorded; the mock answers it from ?activity.")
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

/// One file a commit changes: its status letter, paths, modes and blobs from git's diff-tree raw entry.
struct Change {
    let status: Character, path: String, oldPath: String?, oldMode: String, newMode: String, oldBlob: String, newBlob: String

    var hasOldSide: Bool { oldMode != "000000" }
    var hasNewSide: Bool { newMode != "000000" }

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
            changes.append(Change(
                status: status, path: try path(), oldPath: oldPath, oldMode: String(parts[0].dropFirst()), newMode: parts[1], oldBlob: parts[2],
                newBlob: parts[3]
            ))
        }
        return changes
    }

    /// Applies the change to a tree's set of paths.
    func apply(to paths: inout Set<String>) {
        if status == "R", let oldPath { paths.remove(oldPath) }
        if hasNewSide { paths.insert(path) } else { paths.remove(path) }
    }
}

/// The kinds of file the page shows by a view, from a path's extension ignoring case, as `web/js/file-kinds.js` reads them, website pages,
/// files macOS draws a picture of, and Android's string resources by their whole path.
enum FileKind {
    case document, image, page, table, spreadsheet, settings, notebook, word, slides, pdf, code, translations, preview

    /// What the page reads to show a file: its whole-file patch, each side's `content`, `pdf` with its pages' drawings, or `filePreview`.
    enum Read {
        case patch, content, pages, picture
    }

    init?(path: String) {
        let components = path.split(separator: "/")
        let name = components.last ?? ""
        if name == "strings.xml", components.count >= 3, components[components.count - 3] == "res" {
            let folder = components[components.count - 2]
            if folder == "values" || folder.hasPrefix("values-") {
                self = .translations
                return
            }
        }
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return nil }
        switch name[name.index(after: dot)...].lowercased() {
        case "md", "markdown", "mdown", "mkd", "mkdn", "txt", "text": self = .document
        case "png", "jpg", "jpeg", "gif", "webp", "bmp", "ico", "tif", "tiff", "avif", "heic", "heif", "svg": self = .image
        case "html", "htm": self = .page
        case "csv", "tsv", "tab": self = .table
        case "xlsx", "xlsm": self = .spreadsheet
        case "json", "jsonc", "yaml", "yml": self = .settings
        case "ipynb": self = .notebook
        case "docx", "docm": self = .word
        case "pptx", "pptm": self = .slides
        case "pdf": self = .pdf
        case "js", "mjs", "cjs", "jsx", "ts", "mts", "cts", "tsx", "py", "swift", "kt", "kts": self = .code
        case "strings", "xcstrings": self = .translations
        case "rtf", "doc", "odt", "pages", "ppt", "pps", "odp", "key", "xls", "ods", "numbers",
             "psd", "psb", "ai", "sketch", "afdesign", "afphoto", "afpub", "exr", "hdr", "tga", "jp2", "icns",
             "dng", "cr2", "cr3", "nef", "arw", "raf", "orf", "rw2",
             "mov", "mp4", "m4v", "usdz", "usdc", "usd", "obj", "stl", "ply", "blend", "ttf", "otf", "ttc": self = .preview
        default: return nil
        }
    }

    var reads: Read {
        switch self {
        case .document, .table, .settings, .notebook, .code, .translations: .patch
        case .image, .page, .spreadsheet, .word, .slides: .content
        case .pdf: .pages
        case .preview: .picture
        }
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

/// Reads each commit's author time in seconds, by hash, from `log` data.
func commitTimes(_ data: [String: JSONValue]?) throws -> [String: Int] {
    guard case .string(let output) = data?["log"] else { throw ToolError(description: "The log reply has no log output.") }
    let fields = output.split(separator: "\0", omittingEmptySubsequences: false)
    return try Dictionary(uniqueKeysWithValues: stride(from: 0, to: fields.count - 6, by: 7).map { at in
        guard let time = Int(fields[at + 4]) else { throw ToolError(description: "Unexpected author time in the log: \(fields[at + 4])") }
        return (String(fields[at]), time)
    })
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
        switch FileKind(path: change.path)?.reads {
        case .patch: try await recorder.record("fileDiff", params.merging(["full": .bool(true)]) { $1 })
        case .content:
            if change.hasOldSide { try await recorder.record("content", ["hash": .string(parent), "path": .string(change.oldPath ?? change.path)]) }
            if change.hasNewSide { try await recorder.record("content", ["hash": hash, "path": .string(change.path)]) }
        case .pages:
            if change.hasOldSide { try await recordPages(at: .string(parent), path: change.oldPath ?? change.path, with: recorder) }
            if change.hasNewSide { try await recordPages(at: hash, path: change.path, with: recorder) }
        case .picture:
            if change.hasOldSide { try await recorder.record("filePreview", ["hash": .string(parent), "path": .string(change.oldPath ?? change.path)]) }
            if change.hasNewSide { try await recorder.record("filePreview", ["hash": hash, "path": .string(change.path)]) }
        case nil: break
        }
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
        switch FileKind(path: change.path)?.reads {
        case .patch: try await recorder.record("uncommittedDiff", params.merging(["full": .bool(true)]) { $1 })
        case .content:
            if change.hasOldSide { try await recorder.record("content", ["hash": parent, "path": .string(change.oldPath ?? change.path)]) }
            if change.hasNewSide { try await recorder.record("content", ["path": .string(change.path)]) }
        case .pages:
            if change.hasOldSide { try await recordPages(at: parent, path: change.oldPath ?? change.path, with: recorder) }
            if change.hasNewSide { try await recordPages(at: nil, path: change.path, with: recorder) }
        case .picture:
            if change.hasOldSide { try await recorder.record("filePreview", ["hash": parent, "path": .string(change.oldPath ?? change.path)]) }
            if change.hasNewSide { try await recorder.record("filePreview", ["path": .string(change.path)]) }
        case nil: break
        }
        if !change.oldBlob.allSatisfy({ $0 == "0" }), change.oldMode != "160000" {
            try await recorder.record("blobs", ["ids": .array([.string(change.oldBlob)])])
        }
    }
    for path in untrackedFiles(status) {
        try await recorder.record("untrackedDiff", ["path": .string(path)])
        switch FileKind(path: path)?.reads {
        case .content: try await recorder.record("content", ["path": .string(path)])
        case .pages: try await recordPages(at: nil, path: path, with: recorder)
        case .picture: try await recorder.record("filePreview", ["path": .string(path)])
        case .patch, nil: break
        }
    }
}

/// Records a PDF's `pdf` reply at a commit, or in the working tree without one, and each page drawn at the recorded width
/// unless a page with the same fingerprint was drawn before, whose drawing mock mode replays for it.
@MainActor
func recordPages(at hash: JSONValue?, path: String, with recorder: Recorder) async throws {
    var params: [String: JSONValue] = ["path": .string(path)]
    params["hash"] = hash
    guard let data = try await recorder.record("pdf", params), data["state"] == .string("pages") else { return }
    guard case .array(let pages) = data["pages"] else { throw ToolError(description: "The pdf reply for \(path) has no pages.") }
    for (index, page) in pages.enumerated() {
        guard case .object(let fields) = page, case .string(let fingerprint) = fields["fingerprint"] else {
            throw ToolError(description: "Page \(index + 1) of the pdf reply for \(path) has no fingerprint.")
        }
        guard recorder.drawnPages.insert(fingerprint).inserted else { continue }
        try await recorder.record("pdfPage", params.merging(["page": .number(Double(index + 1)), "width": .number(Double(recordedPageWidth))]) { $1 })
    }
}

/// The width in pixels each recorded page is drawn at, which mock mode replays at any width.
let recordedPageWidth = 600

/// The side in pixels of the box each recorded `filePreview` picture fits in, which mock mode replays as recorded.
let recordedPictureSide = 600

/// Reads the untracked files' paths from `status --porcelain=v2 -z` output, leaving out untracked repositories.
func untrackedFiles(_ status: String) -> [String] {
    status.split(separator: "\0").filter { $0.hasPrefix("? ") && !$0.hasSuffix("/") }.map { String($0.dropFirst(2)) }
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

/// Records the website repo's history, worktrees, uncommitted changes and Heres' versions into the committed fixtures.
@MainActor
func recordWebsite() async throws {
    let (repo, versions) = try await WebsiteRepo.make()
    defer { try? repo.remove() }
    let client = try await isolatedClient(repo)
    let root = URL(fileURLWithPath: client.repo.root)
    let folders = root.deletingLastPathComponent().path
    // versions name their folders by RepoKey, whose path can differ from git's, such as /tmp for /private/tmp
    let paths = [
        (root.path, "/fixtures/website"), (folders, "/fixtures"), (RepoKey(root: root.path).path, "/fixtures/website"), (RepoKey(root: folders).path, "/fixtures"),
    ]
    let recorder = Recorder(client: client, name: "website", paths: Dictionary(paths) { first, _ in first })

    try await recorder.record("repoInfo")
    try await recorder.record("refs")
    try await recorder.record("aheadBehind", ["upstream": .string("refs/remotes/origin/main")])
    try await recorder.record("tracks")
    for full in [false, true] { try await recorder.record("worktrees", ["full": .bool(full)]) }
    try await recorder.record("cleanupCandidates")
    let detachedHead = try repo.revParse("worktrees/quiet-river/HEAD")
    let log = try await recorder.record("log", ["scope": .string("all"), "heads": .array([.string(detachedHead)])])
    for commit in try commits(log) {
        try await recordCommit(commit, with: recorder)
        try await recordSiteReads(of: commit, with: recorder)
    }
    try await recordDraftStatus(log: log, detachedHeads: [detachedHead], with: recorder)
    try await recordUncommitted(with: recorder)
    try await recordUncommittedSiteReads(with: recorder)
    try await recorder.record("versions")
    for version in versions { try await recordChanges(of: version.hash.value, against: version.base?.value ?? "empty", with: recorder) }
    // the main folder's unsaved changes compare with its newest version
    let mainFolder = KeptVersions.folderID(RepoKey(root: root.path))
    if let newest = versions.last(where: { $0.ref.value.contains("/\(mainFolder)/") }) {
        try await recordUncommitted(against: newest.hash.value, with: recorder)
    }

    guard recorder.failures.isEmpty else {
        throw ToolError(description: "Requests failed on the website repo:\n" + recorder.failures.joined(separator: "\n"))
    }
    let file = webRoot.appendingPathComponent("test/fixtures/website.json")
    try recorder.write(to: file)
    print("Wrote \(file.path)")
}

/// The paths the preview's `entries` request reads to find a version's site, as `entriesPaths` in `web/js/site-preview.js` lists them:
/// the index page of each folder it looks in, then the `package.json` files a site can be built by.
let siteEntryPaths = [
    "index.html", "docs/index.html", "public/index.html", "site/index.html", "package.json", "docs/package.json", "site/package.json",
]

/// Records what the drafts' status reads: which tips that neither `main` nor `origin/main` reaches, newest first, each of them holds,
/// and the site's `entries` at `main`.
@MainActor
func recordDraftStatus(log: [String: JSONValue]?, detachedHeads: [String] = [], with recorder: Recorder) async throws {
    guard case .string(let refs) = try await recorder.record("refs")?["forEachRef"] else {
        throw ToolError(description: "The refs reply has no forEachRef output.")
    }
    var branches: [String: String] = [:]
    for line in refs.split(separator: "\n") {
        let fields = line.split(separator: "\0", omittingEmptySubsequences: false).map(String.init)
        guard fields.count == 5 else { throw ToolError(description: "Unexpected for-each-ref line: \(line)") }
        if ["refs/heads/", "refs/remotes/"].contains(where: fields[2].hasPrefix) { branches[fields[2]] = fields[0] }
    }
    guard let main = branches["refs/heads/main"], let onlineMain = branches["refs/remotes/origin/main"] else {
        throw ToolError(description: "The refs reply lacks main or origin/main.")
    }
    let commits = try commits(log), times = try commitTimes(log)
    let parents = Dictionary(uniqueKeysWithValues: commits.map { ($0.hash, $0.parents) })
    var reached: Set<String> = [], pending = [main, onlineMain]
    while let hash = pending.popLast() {
        if reached.insert(hash).inserted { pending += parents[hash] ?? [] }
    }
    let tips = Set(branches.values).union(detachedHeads).subtracting(reached).sorted { (times[$0] ?? 0, $0) > (times[$1] ?? 0, $1) }
    if !tips.isEmpty {
        let newest = tips.prefix(BridgeRequest.combinedTipsLimit)
        try await recorder.record("combinedDrafts", [
            "bases": .array([.string(main), .string(onlineMain)]), "tips": .array(newest.map(JSONValue.string)),
        ])
    }
    try await recorder.record("entries", ["hash": .string(main), "paths": .array(siteEntryPaths.map(JSONValue.string))])
}

/// Records the site reads the preview makes for a commit's changes against each parent, with the site at the top level.
@MainActor
func recordSiteReads(of commit: (hash: String, parents: [String], subject: String), with recorder: Recorder) async throws {
    for parent in commit.parents.isEmpty ? ["empty"] : commit.parents {
        let params: [String: JSONValue] = ["hash": .string(commit.hash), "parent": .string(parent)]
        guard case .string(let diffTree) = try await recorder.record("changes", params)?["diffTree"] else { continue }
        try await recordSiteReads(at: commit.hash, changed: try Change.parse(diffTree).flatMap { [$0.path] + [$0.oldPath].compactMap { $0 } }, with: recorder)
    }
}

/// Records the site reads the preview makes for the uncommitted changes against HEAD, untracked files among them.
@MainActor
func recordUncommittedSiteReads(with recorder: Recorder) async throws {
    guard let data = try await recorder.record("uncommitted"), case .string(let status) = data["status"], case .string(let diffIndex) = data["diffIndex"] else {
        throw ToolError(description: "The uncommitted reply lacks its status or diffIndex output.")
    }
    let changed = try Change.parse(diffIndex).flatMap { [$0.path] + [$0.oldPath].compactMap { $0 } } + untrackedFiles(status)
    try await recordSiteReads(at: nil, changed: changed, with: recorder)
}

/// Records `entries` of the site's paths at a version, then the `mentions` of the changed files' names and of the files naming them.
@MainActor
func recordSiteReads(at hash: String?, changed: [String], with recorder: Recorder) async throws {
    let version: [String: JSONValue] = hash.map { ["hash": .string($0)] } ?? [:]
    try await recorder.record("entries", version.merging(["paths": .array(siteEntryPaths.map(JSONValue.string))]) { $1 })
    let first = siteNames(changed, excluding: [])
    guard !first.isEmpty else { return }
    let data = try await recorder.record("mentions", version.merging(["names": .array(first.map(JSONValue.string))]) { $1 })
    guard case .string(let output) = data?["files"] else { return }
    let files = try output.split(separator: "\0").map { file in
        guard let hash else { return String(file) }
        guard file.hasPrefix(hash + ":") else { throw ToolError(description: "Unexpected git grep file \(file): expected \(hash): before its path.") }
        return String(file.dropFirst(hash.count + 1))
    }
    let second = siteNames(files, excluding: Set(first))
    guard !second.isEmpty else { return }
    try await recorder.record("mentions", version.merging(["names": .array(second.map(JSONValue.string))]) { $1 })
}

/// The base names of the paths that aren't pages and aren't excluded, deduplicated, in UTF-16 order as JavaScript sorts, at most 100.
func siteNames(_ paths: [String], excluding excluded: Set<String>) -> [String] {
    let names = Set(paths.compactMap { path -> String? in
        let name = String(path.split(separator: "/").last ?? "")
        let isPage = [".html", ".htm"].contains { name.lowercased().hasSuffix($0) }
        return isPage || excluded.contains(name) ? nil : name
    })
    return Array(names.sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) }.prefix(BridgeRequest.mentionsNamesLimit))
}

/// Records the book repo's history and uncommitted changes, with its images' contents at every commit and in the working tree, into the committed fixtures.
@MainActor
func recordBook() async throws {
    let repo = try BookRepo.make()
    defer { try? repo.remove() }
    let client = try await isolatedClient(repo)
    let root = URL(fileURLWithPath: client.repo.root)
    let recorder = Recorder(client: client, name: "book", paths: [root.path: "/fixtures/book", root.deletingLastPathComponent().path: "/fixtures"])

    try await recorder.record("repoInfo")
    try await recorder.record("refs")
    try await recorder.record("tracks")
    for full in [false, true] { try await recorder.record("worktrees", ["full": .bool(full)]) }
    let all = try commits(try await recorder.record("log", ["scope": .string("all")]))
    for commit in all { try await recordCommit(commit, with: recorder) }
    try await recordUncommitted(with: recorder)

    // rendered chapters show the images at their own version: the tree's paths follow each commit's changes, oldest first, in this linear history
    var tree: Set<String> = []
    for commit in all.reversed() {
        let params: [String: JSONValue] = ["hash": .string(commit.hash), "parent": .string(commit.parents.first ?? "empty")]
        guard case .string(let diffTree) = try await recorder.record("changes", params)?["diffTree"] else {
            throw ToolError(description: "The book's changes of \(commit.subject) have no diffTree output.")
        }
        for change in try Change.parse(diffTree) { change.apply(to: &tree) }
        for path in tree.sorted() where FileKind(path: path) == .image {
            try await recorder.record("content", ["hash": .string(commit.hash), "path": .string(path)])
        }
    }
    guard let uncommitted = try await recorder.record("uncommitted"), case .string(let diffIndex) = uncommitted["diffIndex"],
          case .string(let status) = uncommitted["status"]
    else {
        throw ToolError(description: "The book's uncommitted reply lacks its diffIndex or status output.")
    }
    for change in try Change.parse(diffIndex) { change.apply(to: &tree) }
    for path in tree.union(untrackedFiles(status)).sorted() where FileKind(path: path) == .image {
        try await recorder.record("content", ["path": .string(path)])
    }

    guard recorder.failures.isEmpty else {
        throw ToolError(description: "Requests failed on the book repo:\n" + recorder.failures.joined(separator: "\n"))
    }
    let file = webRoot.appendingPathComponent("test/fixtures/book.json")
    try recorder.write(to: file)
    print("Wrote \(file.path)")

    let notesFile = webRoot.appendingPathComponent("test/fixtures/book-notes.json")
    try writeFixture(try bookNotes(hash: { subject in
        guard let commit = all.first(where: { $0.subject == subject }) else { throw ToolError(description: "The book's log has no commit \"\(subject)\".") }
        return commit.hash
    }), to: notesFile)
    print("Wrote \(notesFile.path)")
}

/// Records the data repo's history and uncommitted changes, with its data files' whole-file patches and its workbooks' contents, into the committed fixtures.
@MainActor
func recordData() async throws {
    let repo = try DataRepo.make()
    defer { try? repo.remove() }
    let client = try await isolatedClient(repo)
    let root = URL(fileURLWithPath: client.repo.root)
    let recorder = Recorder(client: client, name: "data", paths: [root.path: "/fixtures/data", root.deletingLastPathComponent().path: "/fixtures"])

    try await recorder.record("repoInfo")
    try await recorder.record("refs")
    try await recorder.record("tracks")
    for full in [false, true] { try await recorder.record("worktrees", ["full": .bool(full)]) }
    let all = try commits(try await recorder.record("log", ["scope": .string("all")]))
    for commit in all { try await recordCommit(commit, with: recorder) }
    try await recordUncommitted(with: recorder)
    // an empty listing, which Product mode's timeline reads
    try await recorder.record("versions")

    guard recorder.failures.isEmpty else {
        throw ToolError(description: "Requests failed on the data repo:\n" + recorder.failures.joined(separator: "\n"))
    }
    let file = webRoot.appendingPathComponent("test/fixtures/data.json")
    try recorder.write(to: file)
    print("Wrote \(file.path)")

    let notesFile = webRoot.appendingPathComponent("test/fixtures/data-notes.json")
    try writeFixture(try dataNotes(hash: { subject in
        guard let commit = all.first(where: { $0.subject == subject }) else { throw ToolError(description: "The data repo's log has no commit \"\(subject)\".") }
        return commit.hash
    }), to: notesFile)
    print("Wrote \(notesFile.path)")
}

/// Records the Next.js site repo's history and uncommitted changes, with the preview's site reads, `package.json`'s contents, kept
/// pictures of each version's pages and the newest version's page files, into the committed fixtures.
@MainActor
func recordNextSite() async throws {
    let repo = try NextSiteRepo.make()
    let store = FileManager.default.temporaryDirectory.appendingPathComponent("heres-pictures-\(UUID().uuidString)", isDirectory: true)
    defer {
        try? repo.remove()
        try? FileManager.default.removeItem(at: store)
    }
    let client = try await isolatedClient(repo)
    let root = URL(fileURLWithPath: client.repo.root)
    let paths = [root.path: "/fixtures/nextsite", root.deletingLastPathComponent().path: "/fixtures"]
    let recorder = Recorder(client: client, name: "nextsite", paths: paths, sitePictures: store)
    let package = JSONValue.string("package.json")

    try await recorder.record("repoInfo")
    try await recorder.record("refs")
    try await recorder.record("tracks")
    for full in [false, true] { try await recorder.record("worktrees", ["full": .bool(full)]) }
    let all = try commits(try await recorder.record("log", ["scope": .string("all")]))
    try await keepNextSitePictures(in: store, client: client, commits: all)
    for commit in all {
        try await recordCommit(commit, with: recorder)
        try await recordSiteReads(of: commit, with: recorder)
        try await recorder.record("content", ["hash": .string(commit.hash), "path": package])
        try await recorder.record("sitePictures", ["hash": .string(commit.hash)])
    }
    if let newest = all.first {
        try await recorder.record("siteFiles", ["hash": .string(newest.hash), "folders": .array(nextPageFolders.map(JSONValue.string))])
    }
    try await recordUncommitted(with: recorder)
    try await recordUncommittedSiteReads(with: recorder)
    try await recorder.record("content", ["path": package])
    // an empty listing, which Product mode's timeline reads
    try await recorder.record("versions")

    guard recorder.failures.isEmpty else {
        throw ToolError(description: "Requests failed on the Next.js site repo:\n" + recorder.failures.joined(separator: "\n"))
    }
    let file = webRoot.appendingPathComponent("test/fixtures/nextsite.json")
    try recorder.write(to: file)
    print("Wrote \(file.path)")
}

// the folders `pageFolders` in web/js/site-routes.js gives a Next.js project at the top level, in its order
let nextPageFolders = ["app", "src/app", "pages", "src/pages"]

/// Keeps blank pictures of the pages of the Next.js site's versions in `store`, a minute apart from an hour after its first commit.
func keepNextSitePictures(in store: URL, client: GitClient, commits: [(hash: String, parents: [String], subject: String)]) async throws {
    let pages: [(subject: String, addresses: [String], cut: [String: [Int]])] = [
        ("Start the site", ["/", "/pricing"], [:]),
        ("Add an about page", ["/", "/pricing", "/about"], ["/about": [390]]),
        ("Clearer prices", ["/", "/pricing"], [:]),
    ]
    let images = try Dictionary(uniqueKeysWithValues: SitePictures.widths.map { ($0, try drawnPage(width: $0)) })
    var takenAt = Date(timeIntervalSince1970: 1_700_000_000 + 60 * 60)
    for (subject, addresses, cut) in pages {
        guard let commit = commits.first(where: { $0.subject == subject }) else {
            throw ToolError(description: "The Next.js site's log has no commit \"\(subject)\".")
        }
        let hash = try CommitHash(commit.hash), tree = try await client.tree(of: hash)
        for address in addresses {
            let picture = SitePicture(version: hash, address: address, takenAt: takenAt, cut: cut[address] ?? [])
            try SitePictures.keep(picture, images: images, tree: tree, commonDir: client.repo.commonDir, in: store)
            takenAt += 60
        }
    }
}

/// Records the office repo's history and uncommitted changes, with its Word documents' and decks' contents, into the committed fixtures.
@MainActor
func recordOffice() async throws {
    let repo = try OfficeRepo.make()
    defer { try? repo.remove() }
    let client = try await isolatedClient(repo)
    let root = URL(fileURLWithPath: client.repo.root)
    let recorder = Recorder(client: client, name: "office", paths: [root.path: "/fixtures/office", root.deletingLastPathComponent().path: "/fixtures"])

    try await recorder.record("repoInfo")
    try await recorder.record("refs")
    try await recorder.record("tracks")
    for full in [false, true] { try await recorder.record("worktrees", ["full": .bool(full)]) }
    let all = try commits(try await recorder.record("log", ["scope": .string("all")]))
    for commit in all { try await recordCommit(commit, with: recorder) }
    try await recordUncommitted(with: recorder)
    // an empty listing, which Product mode's timeline reads
    try await recorder.record("versions")

    guard recorder.failures.isEmpty else {
        throw ToolError(description: "Requests failed on the office repo:\n" + recorder.failures.joined(separator: "\n"))
    }
    let file = webRoot.appendingPathComponent("test/fixtures/office.json")
    try recorder.write(to: file)
    print("Wrote \(file.path)")

    let notesFile = webRoot.appendingPathComponent("test/fixtures/office-notes.json")
    try writeFixture(try officeNotes(hash: { subject in
        guard let commit = all.first(where: { $0.subject == subject }) else {
            throw ToolError(description: "The office repo's log has no commit \"\(subject)\".")
        }
        return commit.hash
    }), to: notesFile)
    print("Wrote \(notesFile.path)")
}

/// Records the media repo's history and uncommitted changes, with macOS's pictures of its files, into the committed fixtures.
@MainActor
func recordMedia() async throws {
    let repo = try MediaRepo.make()
    defer { try? repo.remove() }
    let client = try await isolatedClient(repo)
    let root = URL(fileURLWithPath: client.repo.root)
    let recorder = Recorder(client: client, name: "media", paths: [root.path: "/fixtures/media", root.deletingLastPathComponent().path: "/fixtures"])

    try await recorder.record("repoInfo")
    try await recorder.record("refs")
    try await recorder.record("tracks")
    for full in [false, true] { try await recorder.record("worktrees", ["full": .bool(full)]) }
    let all = try commits(try await recorder.record("log", ["scope": .string("all")]))
    for commit in all { try await recordCommit(commit, with: recorder) }
    try await recordUncommitted(with: recorder)
    // an empty listing, which Product mode's timeline reads
    try await recorder.record("versions")

    guard recorder.failures.isEmpty else {
        throw ToolError(description: "Requests failed on the media repo:\n" + recorder.failures.joined(separator: "\n"))
    }
    let file = webRoot.appendingPathComponent("test/fixtures/media.json")
    try recorder.write(to: file)
    print("Wrote \(file.path)")

    let notesFile = webRoot.appendingPathComponent("test/fixtures/media-notes.json")
    try writeFixture(try mediaNotes(hash: { subject in
        guard let commit = all.first(where: { $0.subject == subject }) else {
            throw ToolError(description: "The media repo's log has no commit \"\(subject)\".")
        }
        return commit.hash
    }), to: notesFile)
    print("Wrote \(notesFile.path)")
}

/// Records the app repo's history and uncommitted changes, with its code and translation files' whole-file patches, into the committed fixtures.
@MainActor
func recordApp() async throws {
    let repo = try AppRepo.make()
    defer { try? repo.remove() }
    let client = try await isolatedClient(repo)
    let root = URL(fileURLWithPath: client.repo.root)
    let store = FileManager.default.temporaryDirectory.appendingPathComponent("heres-app-notes-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: store) }
    let paths = [
        root.path: "/fixtures/app", root.deletingLastPathComponent().path: "/fixtures",
        VersionNotes.repositoryFolder(commonDir: client.repo.commonDir, in: store).path: "/fixtures/version-notes/app",
    ]
    let recorder = Recorder(client: client, name: "app", paths: paths, versionNotes: store)

    try await recorder.record("repoInfo")
    try await recorder.record("refs")
    try await recorder.record("aheadBehind", ["upstream": .string("refs/remotes/origin/main")])
    try await recorder.record("tracks")
    for full in [false, true] { try await recorder.record("worktrees", ["full": .bool(full)]) }
    let log = try await recorder.record("log", ["scope": .string("all")])
    let all = try commits(log)
    for commit in all { try await recordCommit(commit, with: recorder) }
    try await recordDraftStatus(log: log, with: recorder)
    try await recordUncommitted(with: recorder)
    // an empty listing, which Product mode's timeline reads
    try await recorder.record("versions")
    try await keepAppNotes(in: store, client: client, log: log)
    try await recordVersionNotes(with: recorder)

    guard recorder.failures.isEmpty else {
        throw ToolError(description: "Requests failed on the app repo:\n" + recorder.failures.joined(separator: "\n"))
    }
    let file = webRoot.appendingPathComponent("test/fixtures/app.json")
    try recorder.write(to: file)
    print("Wrote \(file.path)")

    let notesFile = webRoot.appendingPathComponent("test/fixtures/app-notes.json")
    try writeFixture(try appNotes(hash: { subject in
        guard let commit = all.first(where: { $0.subject == subject }) else { throw ToolError(description: "The app repo's log has no commit \"\(subject)\".") }
        return commit.hash
    }), to: notesFile)
    print("Wrote \(notesFile.path)")
}

/// Keeps the app repo's mock note sets in `store`: two with drawn screenshots and an unreadable one, on commits found by subject in `log`.
func keepAppNotes(in store: URL, client: GitClient, log: [String: JSONValue]?) async throws {
    guard case .string(let output) = log?["log"] else { throw ToolError(description: "The log reply has no log output.") }
    let fields = output.split(separator: "\0", omittingEmptySubsequences: false)
    func commit(_ subject: String) throws -> (hash: CommitHash, keptAt: Date) {
        // groups of 7 fields: the hash first, the author time fifth and the subject sixth
        guard let at = stride(from: 0, to: fields.count - 6, by: 7).first(where: { fields[$0 + 5] == subject }), let time = Double(fields[at + 4]) else {
            throw ToolError(description: "The app repo's log has no commit \"\(subject)\".")
        }
        return (try CommitHash(String(fields[at])), Date(timeIntervalSince1970: time + 60))
    }
    let repository = RepoKey(root: client.repo.commonDir).path
    let reminder = try commit("Friendlier renewal reminder"), german = try commit("Add German translations")

    let remindersPath = try RepoPath("server/reminders.py")
    guard let encoded = try await client.run(.content(at: reminder.hash, path: remindersPath)).outputs["content"],
          let content = Data(base64Encoded: encoded)
    else {
        throw ToolError(description: "The content reply of server/reminders.py has no content.")
    }
    let subject = "Good news: you can renew your pet's cover"
    let lines = String(decoding: content, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
    guard let line = lines.firstIndex(where: { $0.contains(subject) }) else {
        throw ToolError(description: "server/reminders.py has no line with the reminder's subject.")
    }
    let email = """
        An example reminder email, for a customer whose dog is Biscuit:

        ```
        Subject: \(subject)

        Good news: Biscuit can stay covered for another year. Renew by 14 March and nothing changes.
        ```
        """
    let reminderSet = try VersionNoteSet(
        id: UUID(uuidString: "5E0C1A2B-3D4F-4A6B-8C9D-0E1F2A3B4C5D")!, repository: repository, commit: reminder.hash, time: reminder.keptAt,
        title: "Renewal reminder", notes: [
            VersionNote(file: nil, lines: nil, text: "The reminder now leads with the good news and asks before renewing.", image: .png),
            VersionNote(file: remindersPath, lines: LineRange(side: .new, start: line + 1, end: line + 1), text: email, image: nil),
            VersionNote(file: nil, lines: nil, text: "Checks: the 12 reminder tests pass.", image: nil),
        ])
    try VersionNotes.keep(reminderSet, images: [0: try drawnScreen(header: (0.05, 0.45, 0.45), button: (0.15, 0.6, 0.3))], in: store)
    let germanSet = try VersionNoteSet(
        id: UUID(uuidString: "9A8B7C6D-5E4F-4A3B-9C2D-1E0F9A8B7C6D")!, repository: repository, commit: german.hash, time: german.keptAt, title: nil,
        notes: [VersionNote(file: nil, lines: nil, text: "The renewal screen in German.", image: .png)])
    try VersionNotes.keep(germanSet, images: [0: try drawnScreen(header: (0.25, 0.2, 0.55), button: (0.85, 0.45, 0.1))], in: store)

    // a set a later Heres wrote, which this one reads as unreadable
    let later = #"{"version": 2, "repository": "/fixtures/app/.git", "commit": "\#(reminder.hash.value)", "time": 0, "notes": [{"text": "x"}]}"#
    let laterFile = VersionNotes.repositoryFolder(commonDir: repository, in: store).appendingPathComponent(reminder.hash.value, isDirectory: true)
        .appendingPathComponent("2C3D4E5F-6A7B-4C8D-9E0F-1A2B3C4D5E6F.json", isDirectory: false)
    try Data(later.utf8).write(to: laterFile)
}

/// Records the version notes marks, each marked commit's sets and each image of their readable sets.
@MainActor
func recordVersionNotes(with recorder: Recorder) async throws {
    guard case .array(let marks) = try await recorder.record("versionNoteMarks")?["marks"] else {
        throw ToolError(description: "The versionNoteMarks reply has no marks.")
    }
    for case .object(let mark) in marks {
        guard case .string(let commit) = mark["commit"] else { throw ToolError(description: "A version notes mark has no commit.") }
        guard case .array(let sets) = try await recorder.record("versionNotes", ["commit": .string(commit)])?["sets"] else {
            throw ToolError(description: "The versionNotes reply of \(commit) has no sets.")
        }
        for case .object(let set) in sets {
            guard case .string(let id) = set["id"], case .array(let notes) = set["notes"] else { continue }
            for case .object(let note) in notes {
                guard case .object(let image) = note["image"], case .string(let name) = image["name"] else { continue }
                try await recorder.record("versionNoteImage", ["commit": .string(commit), "set": .string(id), "name": .string(name)])
            }
        }
    }
}

let drawnScreenWidth = 390, drawnScreenHeight = 844

/// A PNG of a phone screen drawn as shapes only: a header bar, bars standing for lines of text, and a button, in the given RGB colors.
func drawnScreen(header: (Double, Double, Double), button: (Double, Double, Double)) throws -> Data {
    let width = drawnScreenWidth, height = drawnScreenHeight
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
              data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
          )
    else {
        throw ToolError(description: "A drawing context for a screenshot couldn't be made.")
    }
    // whole-pixel rectangles without antialiasing, so every run draws the same pixels
    context.setShouldAntialias(false)
    func fill(_ color: (Double, Double, Double), _ x: Int, _ top: Int, _ w: Int, _ h: Int) {
        context.setFillColor(red: color.0, green: color.1, blue: color.2, alpha: 1)
        context.fill(CGRect(x: x, y: height - top - h, width: w, height: h))
    }
    fill((1, 1, 1), 0, 0, width, height)
    fill(header, 0, 0, width, 120)
    fill((1, 1, 1), 24, 70, 180, 22)
    let text = (0.78, 0.8, 0.82)
    for (index, length) in [320, 300, 250, 330, 180].enumerated() { fill(text, 24, 170 + index * 40, length, 16) }
    for (index, length) in [300, 270].enumerated() { fill(text, 24, 420 + index * 40, length, 16) }
    fill(button, 24, 720, width - 48, 56)
    fill((1, 1, 1), 135, 741, 120, 14)

    guard let image = context.makeImage() else { throw ToolError(description: "A screenshot couldn't be drawn.") }
    return try encoded(image, as: .png)
}

/// A JPEG of a blank page of a width, 100 px high.
func drawnPage(width: Int) throws -> Data {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
              data: nil, width: width, height: 100, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
          )
    else {
        throw ToolError(description: "A drawing context for a page couldn't be made.")
    }
    context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: 100))
    guard let image = context.makeImage() else { throw ToolError(description: "A page couldn't be drawn.") }
    return try encoded(image, as: .jpeg)
}

func encoded(_ image: CGImage, as type: UTType) throws -> Data {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
        throw ToolError(description: "An encoder for \(type.identifier) couldn't be made.")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw ToolError(description: "An image couldn't be encoded as \(type.identifier).") }
    return data as Data
}

/// Records the folder without git's history: its versions, each one's changes against the version before, and the unsaved changes.
@MainActor
func recordFolder() async throws {
    let (folder, client, versions) = try await FolderRepo.make()
    defer { try? FolderRepo.remove() }
    let recorded = "/fixtures/\(folder.lastPathComponent)"
    // versions name their folder by RepoKey, whose path can differ from git's, such as /tmp for /private/tmp
    let paths = [(client.repo.root, recorded), (RepoKey(root: client.repo.root).path, recorded)]
    let recorder = Recorder(client: client, name: "folder", root: recorded, paths: Dictionary(paths) { first, _ in first })

    try await recorder.record("repoInfo")
    try await recorder.record("refs")
    guard case .string(let listing) = try await recorder.record("versions")?["versions"] else {
        throw ToolError(description: "The folder's versions reply has no versions output.")
    }
    // each record is the ref, the hash, the parent, the time and the message, ending in NUL and a newline
    let listed = Set(listing.components(separatedBy: "\0\n").filter { !$0.isEmpty }.map { $0.components(separatedBy: "\0")[1] })
    guard listed == Set(versions.map(\.value)) else {
        throw ToolError(description: "The folder's history lists \(listed.sorted()), not the versions it recorded: \(versions.map(\.value)).")
    }
    // a history's versions have no base, so each compares with the one before it
    for (at, version) in versions.enumerated() {
        try await recordChanges(of: version.value, against: at == 0 ? "empty" : versions[at - 1].value, with: recorder)
    }
    // the unsaved changes compare with the newest version, which is the history's HEAD
    try await recordUncommitted(with: recorder)
    if let newest = versions.last { try await recordUncommitted(against: newest.value, with: recorder) }

    guard recorder.failures.isEmpty else {
        throw ToolError(description: "Requests failed on the folder's history:\n" + recorder.failures.joined(separator: "\n"))
    }
    let file = webRoot.appendingPathComponent("test/fixtures/folder.json")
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

/// The mock note set on the book repo's commits, found by subject: notes under a table row, a removed block, an image, a fold, text and the working tree.
func bookNotes(hash: (String) throws -> String) throws -> NoteSet {
    // a nil commit is a note on the uncommitted changes
    func note(_ commit: String?, file: String, lines: String? = nil, side: LineRange.Side = .new, _ text: String) throws -> Note {
        let anchor = try NoteAnchor(
            commit: try commit.map { try CommitHash(hash($0)) }, uncommitted: commit == nil, base: nil,
            file: try RepoPath(file), lines: try lines.map { try LineRange($0, side: side) }
        )
        return try Note(anchor: anchor, text: text)
    }
    let chapterTwo = "chapters/02-the-harbour.md"
    return try NoteSet(title: "Chapter two's changes", notes: [
        note("Revise chapter two", file: chapterTwo, lines: "18", "The **Night Mail** is new: the timetable now has four ships."),
        note(
            "Revise chapter two", file: chapterTwo, lines: "49", side: .old,
            "This paragraph was rewritten from scratch. The new version keeps the letter but moves Ada onto the sea wall."
        ),
        note("New cover and map", file: "images/cover.png", "The new cover is red and a little larger, with a clear corner for the title."),
        note("Fix a date in the appendix", file: "appendix.md", lines: "161", "Entry 80 was logged on the 11th, not the 1st."),
        note("Tighten the opening chapter", file: "notes.txt", lines: "5", "The pier was rebuilt in 1981, which chapter two relies on."),
        note(nil, file: "chapters/01-arrival.md", lines: "3", "*Not saved yet:* the opening line now says what Ada carries."),
    ])
}

/// The mock note set on the data repo's commits, found by subject: notes on a record spanning two lines, a setting, an unchanged setting,
/// a notebook cell and a workbook.
func dataNotes(hash: (String) throws -> String) throws -> NoteSet {
    func note(_ commit: String, file: String, lines: String? = nil, _ text: String) throws -> Note {
        let anchor = try NoteAnchor(
            commit: try CommitHash(hash(commit)), uncommitted: false, base: nil, file: try RepoPath(file), lines: try lines.map { try LineRange($0, side: .new) }
        )
        return try Note(anchor: anchor, text: text)
    }
    return try NoteSet(title: "The data folder's changes", notes: [
        note("Fix two claim amounts", file: "data/claims.csv", lines: "13-14", "Hazel's claim spans two lines: its status holds a line break, inside quotes."),
        note("Raise cat prices and add Premium", file: "site/prices.json", lines: "4", "Cats go from **12 to 14** a month, the first rise since launch."),
        note("Retitle the site and tidy settings", file: "config/site.yaml", lines: "3", "The language stays English: the Dutch site has its own file."),
        note("Rerun the claims analysis", file: "analysis/claims.ipynb", lines: "118", "The chart now colors each species, matching the site's palette."),
        note("Update the budget", file: "reports/budget.xlsx", "*Notes* is now *Assumptions*, and Q3's claims have a sheet of their own."),
    ])
}

/// The mock note set on the office repo's commits, found by subject: a file note on a Word document, a deck and two PDFs.
func officeNotes(hash: (String) throws -> String) throws -> NoteSet {
    func note(_ commit: String, file: String, _ text: String) throws -> Note {
        try Note(anchor: try NoteAnchor(commit: try CommitHash(hash(commit)), uncommitted: false, base: nil, file: try RepoPath(file), lines: nil), text: text)
    }
    return try NoteSet(title: "The office files' changes", notes: [
        note("Tighten the dental cover wording", file: "policy/wording.docx", "Dental cover now names **cleaning** as excluded, as the vets asked."),
        note("Refresh the pitch", file: "sales/pitch.pptx", "The *Results* slide stays hidden until Q3's numbers are in."),
        note(
            "Update the brochure prices", file: "marketing/brochure.pdf",
            "The new page 2 introduces dental cover, and the cover band takes the new brand color."
        ),
        note("Fix the claim form's address", file: "claims/claim-form.pdf", "Claims now go to the Leeds office."),
    ])
}

/// The mock note set on the media repo's commits, found by subject: a note on a rich text file's changed line and one on a Photoshop file.
func mediaNotes(hash: (String) throws -> String) throws -> NoteSet {
    func note(_ commit: String, file: String, lines: String? = nil, _ text: String) throws -> Note {
        let anchor = try NoteAnchor(
            commit: try CommitHash(hash(commit)), uncommitted: false, base: nil, file: try RepoPath(file), lines: try lines.map { try LineRange($0, side: .new) }
        )
        return try Note(anchor: anchor, text: text)
    }
    return try NoteSet(title: "The launch material's changes", notes: [
        note("Cover cats up to 15", file: "launch/brief.rtf", lines: "6", "Cats now stay covered **three years longer** than dogs."),
        note("Bigger badge", file: "art/badge.psd", "The badge fills more of its card, so it reads from across the waiting room."),
    ])
}

/// The mock note set on the app repo's commits, found by subject: notes on texts, on code without text, on a translation and on a whole file.
func appNotes(hash: (String) throws -> String) throws -> NoteSet {
    func note(_ commit: String, file: String, lines: String? = nil, _ text: String) throws -> Note {
        let anchor = try NoteAnchor(
            commit: try CommitHash(hash(commit)), uncommitted: false, base: nil, file: try RepoPath(file), lines: try lines.map { try LineRange($0, side: .new) }
        )
        return try Note(anchor: anchor, text: text)
    }
    let renewalView = "ios/PetCover/RenewalView.swift"
    return try NoteSet(title: "The app's changes", notes: [
        note("Friendlier renewal reminder", file: renewalView, lines: "20", "The reminder now leads with the good news."),
        note("Friendlier renewal reminder", file: renewalView, lines: "13", "The date now comes from the plan, not the phone's clock."),
        note("Add German translations", file: "android/app/src/main/res/values-de/strings.xml", lines: "5", "*Verlängern* matches the German website."),
        note("Refactor the price calculation", file: "web/src/api.ts", lines: "17-19", "Prices round once, at the end."),
        note("Rename the quote button", file: "ios/PetCover/Localizable.xcstrings", "The old key stays until the next release."),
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

/// Draws the phone screen that mock mode adds as a comment's picture, whatever file is given, into the committed fixtures.
func recordPicture() throws {
    let png = try drawnScreen(header: (0.75, 0.2, 0.35), button: (0.1, 0.35, 0.75))
    let picture: [String: JSONValue] = [
        "version": .number(1), "width": .number(Double(drawnScreenWidth)), "height": .number(Double(drawnScreenHeight)),
        "content": .string(png.base64EncodedString()),
    ]
    let file = webRoot.appendingPathComponent("test/fixtures/picture.json")
    try writeFixture(JSONValue.object(picture), to: file)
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
        try await recordBook()
        try await recordData()
        try await recordOffice()
        try await recordMedia()
        try await recordApp()
        try await recordNextSite()
        try await recordFolder()
        try recordSettings()
        try recordModes()
        try recordPicture()
    }
    try PreviewCopies(folder: PreviewCopies.processFolder).deleteAll()
} catch {
    FileHandle.standardError.write(Data("make-fixtures: \(error)\n".utf8))
    exit(1)
}
