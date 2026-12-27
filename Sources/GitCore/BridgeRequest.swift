import Foundation

/// A request from the web UI: a git request or a user action for the window's repo, or an app request, decoded and validated from its payload.
public enum BridgeRequest: Sendable, Equatable {
    case repoInfo, git(GitRequest), prefs, setPrefs(global: [String: JSONValue]?, window: [String: JSONValue]?, repo: [String: JSONValue]?)
    case copyText(String), takeNavigation, showWorktree(path: String, open: WorktreeOpen?), worktrees(full: Bool), cleanupCandidates
    case combinedDrafts(bases: [CommitHash], tips: [CommitHash])
    case contextMenu(items: [MenuItem], x: Double, y: Double), revealInFinder(path: String)
    case link(commit: CommitHash, base: CommitHash?, file: RepoPath?, lines: LineRange?)
    case setSelection(SelectionReport), sendSelection(SelectionReport), action(RepoAction)
    case setReview(Review?, unsent: Int), sendReview(Review, sent: [Int], unsent: Int), takeReplies, agentStatus, activity, takeAutoFetch
    case claudeCommand, sendToCloud(CloudSession, message: String), openCloudSession(CloudSession)
    case removeWorktree(WorktreeTarget, agentSession: Bool), cleanUp(CleanupRequest)
    case switchBranch(SwitchRequest), createBranch(name: RefName, start: CommitHash), mode, setTool(String, on: Bool)
    case keptVersions, setKeptVersions(on: Bool), versionNotes(VersionNotesRequest)
    case preview(PreviewRequest), previewCommand(PreviewCommand), chooseSiteFolder, previewPinMode(Bool), previewPins(PreviewPinsRequest), servers
    case startServer(entry: Int, command: String, folder: String), stopServer(UUID)
    case sitePictures(CommitHash), takeSitePicture(CommitHash, origin: ServerOrigin, address: String), keepSitePicture(id: String)
    case screenshot(ScreenshotRequest), discardScreenshots([String]), copyScreenshots([String])
    case importPicture(Data), choosePicture, markPicture(path: String, rect: PictureRect)
    case getBack(GetBackRequest, label: String), undoGetBack(id: String), saveCopy(commit: CommitHash, file: RepoPath?, name: String), revealSaved(id: String)
    case pdf(at: CommitHash?, path: RepoPath), pdfPage(at: CommitHash?, path: RepoPath, page: Int, width: Int)
    case filePreview(at: CommitHash?, path: RepoPath), openQuickLook(old: PreviewSource?, new: PreviewSource?)

    /// The largest `setPrefs` params, in bytes once encoded as JSON.
    public static let prefsLimit = 64 << 10
    /// The largest `setSelection` and `sendSelection` params, in bytes once encoded as JSON.
    public static let selectionLimit = 256 << 10
    /// The largest `setReview` and `sendReview` params, in bytes once encoded as JSON.
    public static let reviewLimit = 4 << 20
    /// The most UTF-8 bytes a `sendToCloud` message has: 256 KiB.
    public static let cloudMessageLimit = 256 << 10
    /// The most hashes the `log` request's `heads` takes.
    public static let logHeadsLimit = 1_000
    /// The most items a `contextMenu` request's menu holds, Copy items and separators included.
    public static let menuItemsLimit = 30
    /// The most worktrees a `cleanUp` request removes.
    public static let cleanUpWorktreesLimit = 100
    /// The most branches a `cleanUp` request deletes.
    public static let cleanUpBranchesLimit = 1_000
    /// The most bases a `combinedDrafts` request compares with.
    public static let combinedBasesLimit = 2
    /// The most tips a `combinedDrafts` request checks.
    public static let combinedTipsLimit = 100
    /// The most paths an `entries` request reads.
    public static let entriesPathsLimit = 8
    /// The most folders a `siteFiles` request lists.
    public static let siteFilesFoldersLimit = 4
    /// The most names a `mentions` request searches for.
    public static let mentionsNamesLimit = 100
    /// The most UTF-8 bytes a `mentions` name has.
    public static let mentionNameLimit = 255
    /// The most characters a preview frame's address has.
    public static let previewAddressLimit = 4_096
    /// The site widths a `preview` request takes, in CSS px.
    public static let siteWidths = 200.0...4_000.0
    /// The most paths a `discardScreenshots` request takes.
    public static let discardScreenshotsLimit = 400
    /// The most paths a `copyScreenshots` request takes.
    public static let copyScreenshotsLimit = 200
    /// The most bytes of a file `importPicture` and `choosePicture` read: 20 MiB.
    public static let pictureBytesLimit = 20 << 20
    /// The most pins a `previewPins` request takes: 100 comments and an editor's pending pin.
    public static let previewPinsLimit = 101
    /// The most characters a `getBack` request's label has.
    public static let getBackLabelLimit = 200
    /// The most UTF-8 bytes a `saveCopy` request's file name has.
    public static let saveCopyNameLimit = 255
    /// The most pages the PDF view reads, and a `pdfPage` request's highest page.
    public static let pdfPagesLimit = 500
    /// The widths in pixels a `pdfPage` request takes.
    public static let pdfPageWidths = 100...2_400
    /// The most bytes of a version macOS previews: 100 MiB.
    public static let previewFileLimit = 100 << 20

    /// Decodes a payload's kind and params, as WebKit delivers them; throws `invalidRequest` naming the field at fault.
    public static func decode(kind: String, params: [String: Any]) throws(GitError) -> BridgeRequest {
        guard JSONSerialization.isValidJSONObject(params),
              let data = try? JSONSerialization.data(withJSONObject: params),
              let values = try? JSONDecoder().decode([String: JSONValue].self, from: data)
        else {
            throw .invalidRequest(field: "params", reason: "expected a JSON object")
        }
        return try decode(kind: kind, params: values)
    }

    /// Decodes a payload's kind and JSON params; throws `invalidRequest` naming the field at fault.
    public static func decode(kind: String, params: [String: JSONValue]) throws(GitError) -> BridgeRequest {
        let params = Params(values: params)
        switch kind {
        case "repoInfo": return .repoInfo
        case "refs": return .git(.refs)
        case "log": return .git(.log(try params.scope("scope")))
        case "commit": return .git(.commit(try params.hash("hash")))
        case "changes": return .git(.changes(try params.hash("hash"), try params.parent("parent")))
        case "fileDiff":
            return .git(.fileDiff(
                commit: try params.hash("hash"), parent: try params.parent("parent"), path: try params.path("path"),
                oldPath: try params.isPresent("oldPath") ? params.path("oldPath") : nil, context: try params.context("full")
            ))
        case "content": return .git(.content(at: try params.isPresent("hash") ? params.hash("hash") : nil, path: try params.path("path")))
        case "pdf":
            try params.rejectingUnknownKeys(["hash", "path"])
            return .pdf(at: try params.isPresent("hash") ? params.hash("hash") : nil, path: try params.path("path"))
        case "pdfPage":
            try params.rejectingUnknownKeys(["hash", "path", "page", "width"])
            let at = try params.isPresent("hash") ? params.hash("hash") : nil, path = try params.path("path"), page = try params.integer("page")
            guard (1...pdfPagesLimit).contains(page) else { throw .invalidRequest(field: "page", reason: "expected a whole number from 1 to 500") }
            let width = try params.integer("width")
            guard pdfPageWidths.contains(width) else { throw .invalidRequest(field: "width", reason: "expected a whole number from 100 to 2,400") }
            return .pdfPage(at: at, path: path, page: page, width: width)
        case "filePreview":
            try params.rejectingUnknownKeys(["hash", "path"])
            return .filePreview(at: try params.isPresent("hash") ? params.hash("hash") : nil, path: try params.path("path"))
        case "openQuickLook":
            try params.rejectingUnknownKeys(["old", "new"])
            let old = try params.previewSource("old"), new = try params.previewSource("new")
            // only the new side can be the working file
            if let old, old.commit == nil { throw .invalidRequest(field: "old.hash", reason: "is missing") }
            if old == nil, new == nil { throw .invalidRequest(field: "new", reason: "is missing, and so is old") }
            return .openQuickLook(old: old, new: new)
        case "entries":
            try params.rejectingUnknownKeys(["hash", "paths"])
            return .git(.entries(at: try params.isPresent("hash") ? params.hash("hash") : nil, paths: try params.paths("paths", limit: entriesPathsLimit)))
        case "siteFiles":
            try params.rejectingUnknownKeys(["hash", "folders"])
            return .git(.siteFiles(at: try params.hash("hash"), folders: try params.paths("folders", limit: siteFilesFoldersLimit)))
        case "mentions":
            try params.rejectingUnknownKeys(["hash", "root", "names"])
            return .git(.mentions(
                at: try params.isPresent("hash") ? params.hash("hash") : nil, root: try params.isPresent("root") ? params.path("root") : nil,
                names: try params.names("names")
            ))
        case "blobs": return .git(.blobs(try params.hashes("ids")))
        case "versions":
            try params.rejectingUnknownKeys([])
            return .git(.versions)
        case "commitReplies":
            try params.rejectingUnknownKeys(["code", "since"])
            let code = try params.reviewCode("code"), since = try params.integer("since")
            guard since >= 0 else { throw .invalidRequest(field: "since", reason: "expected 0 or more") }
            return .git(.commitReplies(code: code, since: since))
        case "aheadBehind": return .git(.aheadBehind(try params.ref("upstream")))
        case "tracks": return .git(.tracks(params.isPresent("branch") ? try params.localBranch("branch") : nil))
        case "uncommitted": return .git(.uncommitted(base: try params.isPresent("base") ? params.hash("base") : nil))
        case "uncommittedDiff":
            return .git(.uncommittedDiff(
                parent: try params.parent("parent"), path: try params.path("path"),
                oldPath: try params.isPresent("oldPath") ? params.path("oldPath") : nil, context: try params.context("full")
            ))
        case "untrackedDiff": return .git(.untrackedDiff(try params.path("path")))
        case "fetch": return .action(.fetch)
        case "pull": return .action(.pull)
        case "download": return .action(.download(try params.hash("hash"), try params.parent("parent")))
        case "prefs": return .prefs
        case "setPrefs":
            guard let encoded = try? JSONEncoder().encode(params.values), encoded.count <= prefsLimit else {
                throw .invalidRequest(field: "params", reason: "is over 64 KB once encoded")
            }
            return .setPrefs(global: try params.optionalObject("global"), window: try params.optionalObject("window"), repo: try params.optionalObject("repo"))
        case "copyText": return .copyText(try params.string("text"))
        case "takeNavigation": return .takeNavigation
        case "showWorktree":
            let path = try params.folder("path")
            guard params.isPresent("open") else { return .showWorktree(path: path, open: nil) }
            guard let open = WorktreeOpen(rawValue: try params.string("open")) else {
                throw .invalidRequest(field: "open", reason: "expected work or uncommitted")
            }
            return .showWorktree(path: path, open: open)
        case "worktrees": return .worktrees(full: try params.bool("full"))
        case "cleanupCandidates":
            try params.rejectingUnknownKeys([])
            return .cleanupCandidates
        case "combinedDrafts":
            try params.rejectingUnknownKeys(["bases", "tips"])
            return .combinedDrafts(
                bases: try params.fullLengthHashes("bases", limit: combinedBasesLimit), tips: try params.fullLengthHashes("tips", limit: combinedTipsLimit)
            )
        case "contextMenu": return .contextMenu(items: try params.menuItems("items"), x: try params.coordinate("x"), y: try params.coordinate("y"))
        case "revealInFinder": return .revealInFinder(path: try params.folder("path"))
        case "link": return try link(params)
        case "setSelection", "sendSelection":
            guard let encoded = try? JSONEncoder().encode(params.values), encoded.count <= selectionLimit else {
                throw .invalidRequest(field: "params", reason: "is over 256 KB once encoded")
            }
            let report = try SelectionReport(params: params.values)
            return kind == "setSelection" ? .setSelection(report) : .sendSelection(report)
        case "setReview", "sendReview":
            guard let encoded = try? JSONEncoder().encode(params.values), encoded.count <= reviewLimit else {
                throw .invalidRequest(field: "params", reason: "is over 4 MiB once encoded")
            }
            let review = try pageReview(params)
            let drafts = try params.integer("drafts")
            guard drafts >= 0 else { throw .invalidRequest(field: "drafts", reason: "expected 0 or more") }
            guard kind == "sendReview" else { return .setReview(review, unsent: drafts) }
            guard let review else { throw .invalidRequest(field: "review", reason: "is missing") }
            let sent = try params.commentNumbers("sent")
            try Review.checkSent(sent, count: review.comments.count, field: "sent")
            return .sendReview(review, sent: sent, unsent: drafts)
        case "claudeCommand":
            try params.rejectingUnknownKeys([])
            return .claudeCommand
        case "sendToCloud":
            try params.rejectingUnknownKeys(["session", "message"])
            let session = try params.cloudSession("session"), message = try params.string("message")
            if message.allSatisfy(\.isWhitespace) { throw .invalidRequest(field: "message", reason: "is blank") }
            if message.utf8.count > cloudMessageLimit { throw .invalidRequest(field: "message", reason: "is over 256 KB") }
            return .sendToCloud(session, message: message)
        case "openCloudSession":
            try params.rejectingUnknownKeys(["session"])
            return .openCloudSession(try params.cloudSession("session"))
        case "takeReplies": return .takeReplies
        case "agentStatus": return .agentStatus
        case "activity":
            try params.rejectingUnknownKeys([])
            return .activity
        case "takeAutoFetch":
            try params.rejectingUnknownKeys([])
            return .takeAutoFetch
        case "removeWorktree":
            try params.rejectingUnknownKeys(["path", "head", "agentSession"])
            return .removeWorktree(try params.worktreeTarget(), agentSession: try params.bool("agentSession"))
        case "cleanUp": return .cleanUp(try cleanUp(params))
        case "switchBranch": return .switchBranch(try switchRequest(params))
        case "createBranch":
            try params.rejectingUnknownKeys(["name", "start"])
            return .createBranch(name: try params.newBranch("name"), start: try params.fullLengthHash("start"))
        case "mode":
            try params.rejectingUnknownKeys([])
            return .mode
        case "setTool":
            try params.rejectingUnknownKeys(["tool", "on"])
            let tool = try params.string("tool")
            guard ToolCatalog.isSwitch(tool) else { throw .invalidRequest(field: "tool", reason: "expected a switch's id") }
            return .setTool(tool, on: try params.bool("on"))
        case "keptVersions":
            try params.rejectingUnknownKeys([])
            return .keptVersions
        case "setKeptVersions":
            try params.rejectingUnknownKeys(["on"])
            return .setKeptVersions(on: try params.bool("on"))
        case "versionNoteMarks":
            try params.rejectingUnknownKeys([])
            return .versionNotes(.marks)
        case "versionNotes":
            try params.rejectingUnknownKeys(["commit"])
            return .versionNotes(.sets(try params.fullLengthHash("commit")))
        case "versionNoteImage": return .versionNotes(try versionNoteImage(params))
        case "preview": return .preview(try preview(params))
        case "previewCommand":
            try params.rejectingUnknownKeys(["command"])
            guard let command = PreviewCommand(rawValue: try params.string("command")) else {
                throw .invalidRequest(field: "command", reason: "expected back, forward or reload")
            }
            return .previewCommand(command)
        case "chooseSiteFolder":
            try params.rejectingUnknownKeys([])
            return .chooseSiteFolder
        case "servers":
            try params.rejectingUnknownKeys([])
            return .servers
        case "startServer": return try startServer(params)
        case "stopServer":
            try params.rejectingUnknownKeys(["id"])
            guard let id = UUID(uuidString: try params.string("id")) else { throw .invalidRequest(field: "id", reason: "expected a UUID") }
            return .stopServer(id)
        case "sitePictures":
            try params.rejectingUnknownKeys(["hash"])
            return .sitePictures(try params.hash("hash"))
        case "takeSitePicture":
            try params.rejectingUnknownKeys(["hash", "origin", "address"])
            return .takeSitePicture(try params.fullLengthHash("hash"), origin: try params.origin("origin"), address: try params.address("address"))
        case "keepSitePicture":
            try params.rejectingUnknownKeys(["id"])
            return .keepSitePicture(id: try params.string("id"))
        case "previewPinMode":
            try params.rejectingUnknownKeys(["on"])
            return .previewPinMode(try params.bool("on"))
        case "previewPins": return .previewPins(try previewPins(params))
        case "screenshot":
            try params.rejectingUnknownKeys(["view", "rect"])
            guard let view = ScreenshotView(rawValue: try params.string("view")) else {
                throw .invalidRequest(field: "view", reason: "expected page, before or after")
            }
            let rect = try params.object("rect")
            try rect.rejectingUnknownKeys(["x", "y", "width", "height"])
            return .screenshot(ScreenshotRequest(
                view: view, x: try rect.finite("x"), y: try rect.finite("y"), width: try rect.length("width"), height: try rect.length("height")
            ))
        case "discardScreenshots":
            try params.rejectingUnknownKeys(["paths"])
            return .discardScreenshots(try params.strings("paths", limit: discardScreenshotsLimit, of: "paths").map(\.value))
        case "copyScreenshots":
            try params.rejectingUnknownKeys(["paths"])
            var paths: [String] = []
            for (field, path) in try params.strings("paths", limit: copyScreenshotsLimit, of: "paths") {
                guard path.hasPrefix("/") else { throw .invalidRequest(field: field, reason: "expected an absolute path") }
                guard path.hasSuffix(".png") else { throw .invalidRequest(field: field, reason: "expected a path ending in .png") }
                if path.count > ReviewComment.maxScreenshotPath {
                    throw .invalidRequest(field: field, reason: "is longer than \(ReviewComment.maxScreenshotPath) characters")
                }
                paths.append(path)
            }
            return .copyScreenshots(paths)
        case "importPicture":
            try params.rejectingUnknownKeys(["content"])
            return .importPicture(try pictureContent(params))
        case "choosePicture":
            try params.rejectingUnknownKeys([])
            return .choosePicture
        case "markPicture":
            let picture = try ReviewComment.picture(params)
            guard let rect = picture.rect else { throw .invalidRequest(field: "rect", reason: "is missing") }
            return .markPicture(path: picture.path, rect: rect)
        case "getBack":
            try params.rejectingUnknownKeys(["head", "source", "file", "label", "agentSession"])
            let label = try params.string("label")
            guard (1...getBackLabelLimit).contains(label.count) else { throw .invalidRequest(field: "label", reason: "expected 1 to 200 characters") }
            let scope: GetBackScope = params.isPresent("file") ? .file(try params.path("file")) : .all
            let request = GetBackRequest(
                head: params.isPresent("head") ? try params.shownHead("head") : nil, source: try params.fullLengthHash("source"), scope: scope,
                agentSession: try params.bool("agentSession")
            )
            return .getBack(request, label: label)
        case "undoGetBack":
            try params.rejectingUnknownKeys(["undo"])
            return .undoGetBack(id: try params.string("undo"))
        case "saveCopy":
            try params.rejectingUnknownKeys(["commit", "file", "name"])
            return .saveCopy(
                commit: try params.fullLengthHash("commit"), file: params.isPresent("file") ? try params.path("file") : nil, name: try params.fileName("name")
            )
        case "revealSaved":
            try params.rejectingUnknownKeys(["saved"])
            return .revealSaved(id: try params.string("saved"))
        default: throw .invalidRequest(field: "kind", reason: "unknown kind \"\(kind)\"")
        }
    }

    private static func startServer(_ params: Params) throws(GitError) -> BridgeRequest {
        try params.rejectingUnknownKeys(["entry", "command", "folder"])
        let entry = try params.integer("entry"), command = try params.string("command")
        guard entry >= 0 else { throw .invalidRequest(field: "entry", reason: "expected a whole number from 0") }
        guard (1...LaunchCommand.textLimit).contains(command.count) else {
            throw .invalidRequest(field: "command", reason: "expected 1 to 1,000 characters")
        }
        let folder = try params.string("folder").isEmpty ? "" : params.path("folder").value
        return .startServer(entry: entry, command: command, folder: folder)
    }

    private static func pictureContent(_ params: Params) throws(GitError) -> Data {
        let field = "content", text = try params.string(field), tooLarge = GitError.invalidRequest(field: field, reason: "is larger than 20 MB")
        // base64 writes 4 characters for every 3 bytes, the last ones padded
        guard text.utf8.count <= (pictureBytesLimit + 2) / 3 * 4 else { throw tooLarge }
        guard let content = Data(base64Encoded: text) else { throw .invalidRequest(field: field, reason: "expected standard base64") }
        if content.isEmpty { throw .invalidRequest(field: field, reason: "is empty") }
        guard content.count <= pictureBytesLimit else { throw tooLarge }
        return content
    }

    private static func versionNoteImage(_ params: Params) throws(GitError) -> VersionNotesRequest {
        try params.rejectingUnknownKeys(["commit", "set", "name"])
        let commit = try params.fullLengthHash("commit"), raw = try params.string("set")
        guard let set = UUID(uuidString: raw), set.uuidString == raw else {
            throw .invalidRequest(field: "set", reason: "expected a UUID in upper case")
        }
        let name = try params.string("name"), prefix = raw + "-"
        let index = name.hasPrefix(prefix) ? name.dropFirst(prefix.count).split(separator: ".", omittingEmptySubsequences: false) : []
        guard index.count == 2, ["png", "jpg"].contains(index[1]), let number = Int(index[0]), String(number) == index[0],
              (1...NoteSet.maxNotes).contains(number)
        else {
            throw .invalidRequest(field: "name", reason: "expected <set>-<n>.png or <set>-<n>.jpg, with n from 1 to \(NoteSet.maxNotes)")
        }
        return .image(commit: commit, set: set, name: name)
    }

    private static func preview(_ params: Params) throws(GitError) -> PreviewRequest {
        try params.rejectingUnknownKeys(["frames", "siteWidth", "pick"])
        let items = try params.objects("frames", keys: ["side", "url", "x", "y", "width", "height", "visible"])
        guard items.count <= 2 else { throw .invalidRequest(field: "frames", reason: "has more than 2 frames") }
        var frames: [PreviewFrame] = []
        for item in items {
            guard let side = PreviewSide(rawValue: try item.string("side")) else {
                throw .invalidRequest(field: item.field("side"), reason: "expected before or after")
            }
            if frames.contains(where: { $0.side == side }) { throw .invalidRequest(field: item.field("side"), reason: "is used by another frame") }
            let (site, address) = try item.siteURL("url")
            frames.append(PreviewFrame(
                side: side, site: site, address: address, x: try item.coordinate("x"), y: try item.coordinate("y"),
                width: try item.length("width"), height: try item.length("height"), visible: try item.bool("visible")
            ))
        }
        guard params.isPresent("siteWidth") else { throw .invalidRequest(field: "siteWidth", reason: "is missing") }
        guard case .number(let siteWidth) = params.values["siteWidth"], siteWidths.contains(siteWidth) else {
            throw .invalidRequest(field: "siteWidth", reason: "expected a number from 200 to 4,000")
        }
        let pick = params.isPresent("pick") ? try params.integer("pick") : 0
        guard pick >= 0 else { throw .invalidRequest(field: "pick", reason: "expected a whole number from 0") }
        return PreviewRequest(frames: frames, siteWidth: siteWidth, pick: pick)
    }

    private static func previewPins(_ params: Params) throws(GitError) -> PreviewPinsRequest {
        try params.rejectingUnknownKeys(["side", "pins", "reveal"])
        guard let side = PreviewSide(rawValue: try params.string("side")) else { throw .invalidRequest(field: "side", reason: "expected before or after") }
        let items = try params.objects("pins", keys: ["key", "number", "quote", "element", "current"])
        guard items.count <= previewPinsLimit else { throw .invalidRequest(field: "pins", reason: "has more than \(previewPinsLimit) pins") }
        var pins: [PreviewPin] = []
        for item in items {
            let quote = item.isPresent("quote") ? try item.string("quote") : nil
            if let quote { try item.prefixingFields { () throws(GitError) in try ReviewComment.check(quote, field: "quote", limit: ReviewComment.maxQuote) } }
            let element = try item.optionalObject("element").map { (object) throws(GitError) in
                let element = Params(values: object, prefix: item.field("element."))
                try element.rejectingUnknownKeys(["path", "html"])
                let path = try element.string("path"), html = try element.string("html")
                return try element.prefixingFields { () throws(GitError) in try ReviewElement(path: path, html: html) }
            }
            pins.append(PreviewPin(
                key: item.isPresent("key") ? try item.counting("key") : nil, number: item.isPresent("number") ? try item.counting("number") : nil,
                quote: quote, element: element, current: try item.bool("current")
            ))
        }
        return PreviewPinsRequest(side: side, pins: pins, reveal: params.isPresent("reveal") ? try params.counting("reveal") : nil)
    }

    private static func switchRequest(_ params: Params) throws(GitError) -> SwitchRequest {
        try params.rejectingUnknownKeys(["head", "target", "pull", "agentSession"])
        let shown = try params.shownHead("head")
        let target = try params.object("target"), switchTarget: SwitchTarget
        if target.isPresent("branch") {
            try target.rejectingUnknownKeys(["branch", "tip"])
            switchTarget = .branch(try target.localBranch("branch"), tip: try target.fullLengthHash("tip"))
        } else if target.isPresent("remote") {
            try target.rejectingUnknownKeys(["remote", "tip"])
            let remote = try target.ref("remote")
            guard remote.value.hasPrefix("refs/remotes/") else {
                throw .invalidRequest(field: target.field("remote"), reason: "expected a remote branch under refs/remotes/")
            }
            switchTarget = .remote(remote, tip: try target.fullLengthHash("tip"))
        } else if target.isPresent("create") {
            try target.rejectingUnknownKeys(["create", "start"])
            switchTarget = .create(try target.newBranch("create"), start: try target.fullLengthHash("start"))
        } else {
            throw .invalidRequest(field: params.field("target"), reason: "expected a branch, remote or create target")
        }
        let pull = try params.bool("pull")
        switch switchTarget {
        case .branch: break
        case .remote, .create: if pull { throw .invalidRequest(field: params.field("pull"), reason: "applies only to a local branch target") }
        }
        return SwitchRequest(head: shown, target: switchTarget, pull: pull, agentSession: try params.bool("agentSession"))
    }

    private static func link(_ params: Params) throws(GitError) -> BridgeRequest {
        try params.rejectingUnknownKeys(["commit", "base", "file", "lines"])
        let commit = try params.fullLengthHash("commit"), base = try params.fullHash("base")
        let file = params.isPresent("file") ? try params.path("file") : nil
        let lines = try params.optionalObject("lines").map { (object) throws(GitError) in
            try params.lineRange(Params(values: object, prefix: params.field("lines.")))
        }
        try OpenTarget.validatePlace(commit: commit, uncommitted: false, base: base, file: file, lines: lines)
        return .link(commit: commit, base: base, file: file, lines: lines)
    }

    private static func cleanUp(_ params: Params) throws(GitError) -> CleanupRequest {
        try params.rejectingUnknownKeys(["worktrees", "branches"])
        let worktreeItems = try params.objects("worktrees", keys: ["path", "head"])
        guard worktreeItems.count <= cleanUpWorktreesLimit else { throw .invalidRequest(field: "worktrees", reason: "has more than 100 worktrees") }
        let branchItems = try params.objects("branches", keys: ["name", "tip"])
        guard branchItems.count <= cleanUpBranchesLimit else { throw .invalidRequest(field: "branches", reason: "has more than 1,000 branches") }
        guard !worktreeItems.isEmpty || !branchItems.isEmpty else {
            throw .invalidRequest(field: "params", reason: "expected a worktree or a branch to clean up")
        }
        var worktrees: [WorktreeTarget] = [], paths: Set<String> = []
        for item in worktreeItems {
            let target = try item.worktreeTarget()
            guard paths.insert(target.path).inserted else { throw .invalidRequest(field: item.field("path"), reason: "is used by another worktree") }
            worktrees.append(target)
        }
        var branches: [BranchTarget] = [], names: Set<RefName> = []
        for item in branchItems {
            let name = try item.ref("name"), tip = try item.fullLengthHash("tip")
            let target = try item.prefixingFields { () throws(GitError) in try BranchTarget(name: name, tip: tip) }
            guard names.insert(name).inserted else { throw .invalidRequest(field: item.field("name"), reason: "is used by another branch") }
            branches.append(target)
        }
        return CleanupRequest(worktrees: worktrees, branches: branches)
    }

    private static func pageReview(_ params: Params) throws(GitError) -> Review? {
        guard let object = try params.optionalObject("review") else { return nil }
        let review = Params(values: object, prefix: params.field("review."))
        if review.isPresent("sent") { throw .invalidRequest(field: review.field("sent"), reason: "is set by Heres") }
        return try Review(coded: review)
    }
}

/// What a version notes request asks for, for the window's repository.
public enum VersionNotesRequest: Sendable, Equatable {
    case marks, sets(CommitHash), image(commit: CommitHash, set: UUID, name: String)
}

/// What `showWorktree` opens in the worktree it shows: its work since the base, as a range from the merge base, or its uncommitted changes.
public enum WorktreeOpen: String, Sendable {
    case work, uncommitted
}

/// A side of the website preview.
public enum PreviewSide: String, Sendable, CaseIterable {
    case before, after
}

/// A version of a file to preview: at a commit, or in the working tree when `commit` is nil.
public struct PreviewSource: Sendable, Equatable {
    public let commit: CommitHash?, path: RepoPath

    public init(commit: CommitHash?, path: RepoPath) {
        self.commit = commit
        self.path = path
    }
}

/// The web view a screenshot is taken of: the window's page or a preview side.
public enum ScreenshotView: String, Sendable {
    case page, before, after
}

/// A screenshot to take: the view and the target's rectangle in its viewport, in CSS px.
public struct ScreenshotRequest: Sendable, Equatable {
    public let view: ScreenshotView
    public let x: Double, y: Double, width: Double, height: Double

    public init(view: ScreenshotView, x: Double, y: Double, width: Double, height: Double) {
        self.view = view
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// A comment's pin for a preview side: its key, nil for an editor's pending pin; its number, nil for a draft; what finds it; and whether it's current.
public struct PreviewPin: Sendable, Equatable {
    public let key: Int?
    public let number: Int?
    public let quote: String?
    public let element: ReviewElement?
    public let current: Bool

    public init(key: Int?, number: Int?, quote: String?, element: ReviewElement?, current: Bool) {
        self.key = key
        self.number = number
        self.quote = quote
        self.element = element
        self.current = current
    }
}

/// The pins a preview side draws, and the key of a pin it scrolls into view.
public struct PreviewPinsRequest: Sendable, Equatable {
    public let side: PreviewSide
    public let pins: [PreviewPin]
    public let reveal: Int?

    public init(side: PreviewSide, pins: [PreviewPin], reveal: Int?) {
        self.side = side
        self.pins = pins
        self.reveal = reveal
    }
}

/// A command for both sides of the website preview.
public enum PreviewCommand: String, Sendable {
    case back, forward, reload
}

/// What a preview side shows: a version's files, a server running on this Mac, or a version's pictures.
public enum PreviewSite: Sendable, Hashable {
    case files(SiteLocation), server(ServerOrigin), pictures(CommitHash)

    /// The scheme of pictures' URLs, whose host is their version's full hash.
    public static let pictureScheme = "heres-picture"

    /// The pictures a host names; throws `invalidRequest` naming `url` for anything but a full commit hash.
    public init(pictureHost host: String) throws(GitError) {
        guard [40, 64].contains(host.utf8.count), let hash = try? CommitHash(host) else { throw OpenTarget.fullHash("url") }
        self = .pictures(hash)
    }

    /// The start of its pages' URLs, before their address.
    public var origin: String {
        switch self {
        case .files(let location): SiteLocation.scheme + "://" + location.host
        case .server(let origin): origin.description
        case .pictures(let version): Self.pictureScheme + "://" + version.value
        }
    }
}

/// A side to show: its site and address, its rectangle in CSS px of the page's viewport, and whether it shows.
public struct PreviewFrame: Sendable, Equatable {
    public let side: PreviewSide
    public let site: PreviewSite
    /// The URL's path, query and fragment, as encoded in the URL.
    public let address: String
    public let x: Double, y: Double, width: Double, height: Double
    public let visible: Bool

    public init(side: PreviewSide, site: PreviewSite, address: String, x: Double, y: Double, width: Double, height: Double, visible: Bool) {
        self.side = side
        self.site = site
        self.address = address
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.visible = visible
    }

    public var url: URL {
        URL(string: site.origin + address)!
    }
}

/// The website preview's sides to show, at most one per side, and the width in CSS px their pages are laid out at.
public struct PreviewRequest: Sendable, Equatable {
    public let frames: [PreviewFrame]
    public let siteWidth: Double
    /// How many addresses the page has picked; a new count loads a frame's URL even when it's the one its side was last asked for.
    public let pick: Int

    public init(frames: [PreviewFrame], siteWidth: Double, pick: Int = 0) {
        self.frames = frames
        self.siteWidth = siteWidth
        self.pick = pick
    }
}

/// A main-menu command whose shortcut a context menu item shows.
public enum MenuShortcut: String, Sendable {
    case sendSelection, addComment, sendReview
}

/// An item of a `contextMenu` request's menu: an action the page knows by its id, the standard Copy item, or a separator.
public enum MenuItem: Sendable, Equatable {
    case item(id: String, title: String, enabled: Bool, shortcut: MenuShortcut? = nil)
    case copy
    case separator

    private static let itemKeys: Set = ["id", "title", "enabled", "shortcut"]

    init(coded params: Params) throws(GitError) {
        if params.isPresent("copy") {
            try params.rejectingUnknownKeys(["copy"])
            guard try params.bool("copy") else { throw .invalidRequest(field: params.field("copy"), reason: "expected true") }
            self = .copy
            return
        }
        if params.isPresent("separator") {
            try params.rejectingUnknownKeys(["separator"])
            guard try params.bool("separator") else { throw .invalidRequest(field: params.field("separator"), reason: "expected true") }
            self = .separator
            return
        }
        try params.rejectingUnknownKeys(Self.itemKeys)
        let id = try params.string("id"), title = try params.string("title")
        guard (1...100).contains(id.count) else { throw .invalidRequest(field: params.field("id"), reason: "expected 1 to 100 characters") }
        guard (1...200).contains(title.count) else { throw .invalidRequest(field: params.field("title"), reason: "expected 1 to 200 characters") }
        var shortcut: MenuShortcut?
        if params.isPresent("shortcut") {
            guard let value = MenuShortcut(rawValue: try params.string("shortcut")) else {
                throw .invalidRequest(field: params.field("shortcut"), reason: "expected sendSelection, addComment or sendReview")
            }
            shortcut = value
        }
        self = .item(id: id, title: title, enabled: params.isPresent("enabled") ? try params.bool("enabled") : true, shortcut: shortcut)
    }
}

/// A request's params, read with errors naming the field at fault: the param's name after `prefix`.
struct Params {
    let values: [String: JSONValue]
    var prefix = ""

    // a null value counts as absent, so the page may pass null for an optional param
    func isPresent(_ name: String) -> Bool {
        values[name].map { $0 != .null } ?? false
    }

    func field(_ name: String) -> String {
        prefix + name
    }

    func string(_ name: String) throws(GitError) -> String {
        guard isPresent(name) else { throw .invalidRequest(field: field(name), reason: "is missing") }
        guard case .string(let string) = values[name] else { throw .invalidRequest(field: field(name), reason: "expected a string") }
        return string
    }

    func hash(_ name: String) throws(GitError) -> CommitHash {
        let raw = try string(name)
        return try Self.naming(field(name)) { () throws(GitError) in try CommitHash(raw) }
    }

    func reviewCode(_ name: String) throws(GitError) -> ReviewCode {
        let raw = try string(name)
        return try Self.naming(field(name)) { () throws(GitError) in try ReviewCode(raw) }
    }

    func cloudSession(_ name: String) throws(GitError) -> CloudSession {
        let raw = try string(name)
        return try Self.naming(field(name)) { () throws(GitError) in try CloudSession(raw) }
    }

    func folder(_ name: String) throws(GitError) -> String {
        let path = try string(name)
        if path.contains("\u{0}") { throw .invalidRequest(field: field(name), reason: "contains NUL") }
        guard path.hasPrefix("/") else { throw .invalidRequest(field: field(name), reason: "expected an absolute folder path") }
        return path
    }

    func fullLengthHash(_ name: String) throws(GitError) -> CommitHash {
        let hash = try hash(name)
        guard [40, 64].contains(hash.value.utf8.count) else { throw OpenTarget.fullHash(field(name)) }
        return hash
    }

    /// A worktree's `path` and its `head`, a full hash or null for an unborn HEAD.
    func worktreeTarget() throws(GitError) -> WorktreeTarget {
        WorktreeTarget(path: try folder("path"), head: isPresent("head") ? try fullLengthHash("head") : nil)
    }

    func parent(_ name: String) throws(GitError) -> Parent {
        try string(name) == "empty" ? .emptyTree : .commit(hash(name))
    }

    /// A diff's context from a boolean asking for the whole file; absent means hunks.
    func context(_ name: String) throws(GitError) -> DiffContext {
        guard isPresent(name) else { return .hunks }
        return try bool(name) ? .wholeFile : .hunks
    }

    func scope(_ name: String) throws(GitError) -> LogScope {
        let raw = try string(name)
        switch raw {
        case "all":
            let heads = isPresent("heads") ? try hashes("heads") : []
            guard heads.count <= BridgeRequest.logHeadsLimit else { throw .invalidRequest(field: field("heads"), reason: "has more than 1,000 hashes") }
            return .all(heads: heads)
        case "head": return .head
        case "range": return .range(base: try hash("base"), head: isPresent("head") ? try hash("head") : nil)
        default: return .ref(try Self.naming(field(name)) { () throws(GitError) in try RefName(raw) })
        }
    }

    func ref(_ name: String) throws(GitError) -> RefName {
        let raw = try string(name)
        return try Self.naming(field(name)) { () throws(GitError) in try RefName(raw) }
    }

    func localBranch(_ name: String) throws(GitError) -> RefName {
        let branch = try ref(name)
        guard branch.value.hasPrefix("refs/heads/") else { throw .invalidRequest(field: field(name), reason: "expected a local branch under refs/heads/") }
        return branch
    }

    /// The HEAD a page showed: an object with a full-length `commit` and, unless detached, a local `branch`.
    func shownHead(_ name: String) throws(GitError) -> ShownHead {
        let head = try object(name)
        try head.rejectingUnknownKeys(["branch", "commit"])
        return ShownHead(branch: head.isPresent("branch") ? try head.localBranch("branch") : nil, commit: try head.fullLengthHash("commit"))
    }

    /// One file name: not empty, `.` or `..`, without `/` or NUL, and at most 255 bytes in UTF-8.
    func fileName(_ name: String) throws(GitError) -> String {
        let value = try string(name)
        if value.isEmpty { throw .invalidRequest(field: field(name), reason: "is empty") }
        if value.utf8.count > BridgeRequest.saveCopyNameLimit { throw .invalidRequest(field: field(name), reason: "is longer than 255 bytes") }
        if value.unicodeScalars.contains("\u{0}") { throw .invalidRequest(field: field(name), reason: "contains NUL") }
        if value.unicodeScalars.contains("/") { throw .invalidRequest(field: field(name), reason: "contains \"/\"") }
        if value == "." || value == ".." { throw .invalidRequest(field: field(name), reason: "expected a file name") }
        return value
    }

    /// A new branch's short name, read as `refs/heads/<name>`.
    func newBranch(_ name: String) throws(GitError) -> RefName {
        let raw = try string(name)
        if raw.isEmpty { throw .invalidRequest(field: field(name), reason: "is empty") }
        if raw.hasPrefix("-") { throw .invalidRequest(field: field(name), reason: "starts with \"-\"") }
        if raw == "HEAD" { throw .invalidRequest(field: field(name), reason: "can't be HEAD") }
        return try Self.naming(field(name)) { () throws(GitError) in try RefName("refs/heads/" + raw) }
    }

    /// A required object, read with its name in its fields.
    func object(_ name: String) throws(GitError) -> Params {
        guard let object = try optionalObject(name) else { throw .invalidRequest(field: field(name), reason: "is missing") }
        return Params(values: object, prefix: field(name + "."))
    }

    func path(_ name: String) throws(GitError) -> RepoPath {
        let raw = try string(name)
        return try Self.naming(field(name)) { () throws(GitError) in try RepoPath(raw) }
    }

    func previewSource(_ name: String) throws(GitError) -> PreviewSource? {
        guard isPresent(name) else { return nil }
        let source = try object(name)
        try source.rejectingUnknownKeys(["hash", "path"])
        return PreviewSource(commit: try source.isPresent("hash") ? source.hash("hash") : nil, path: try source.path("path"))
    }

    func hashes(_ name: String) throws(GitError) -> [CommitHash] {
        guard isPresent(name) else { throw .invalidRequest(field: field(name), reason: "is missing") }
        guard case .array(let items) = values[name] else { throw .invalidRequest(field: field(name), reason: "expected an array of hashes") }
        var hashes: [CommitHash] = []
        for item in items {
            guard case .string(let raw) = item else { throw .invalidRequest(field: field(name), reason: "expected an array of hashes") }
            hashes.append(try Self.naming(field(name)) { () throws(GitError) in try CommitHash(raw) })
        }
        return hashes
    }

    /// 1 to `limit` different full hashes, a bad or repeated one named by its index.
    func fullLengthHashes(_ name: String, limit: Int) throws(GitError) -> [CommitHash] {
        var hashes: [CommitHash] = []
        for (field, raw) in try strings(name, limit: limit, of: "hashes") {
            let hash = try Self.naming(field) { () throws(GitError) in try CommitHash(raw) }
            guard [40, 64].contains(hash.value.utf8.count) else { throw OpenTarget.fullHash(field) }
            if hashes.contains(hash) { throw .invalidRequest(field: field, reason: "repeats another hash") }
            hashes.append(hash)
        }
        return hashes
    }

    /// 1 to `limit` repository paths, a bad one named by its index.
    func paths(_ name: String, limit: Int) throws(GitError) -> [RepoPath] {
        var paths: [RepoPath] = []
        for (field, raw) in try strings(name, limit: limit, of: "repository paths") {
            paths.append(try Self.naming(field) { () throws(GitError) in try RepoPath(raw) })
        }
        return paths
    }

    /// 1 to 100 file names to search for, a bad one named by its index.
    func names(_ name: String) throws(GitError) -> [String] {
        try strings(name, limit: BridgeRequest.mentionsNamesLimit, of: "names").map { (field, value) throws(GitError) in
            if value.isEmpty { throw .invalidRequest(field: field, reason: "is empty") }
            if value.utf8.count > BridgeRequest.mentionNameLimit { throw .invalidRequest(field: field, reason: "is longer than 255 bytes") }
            if value.unicodeScalars.contains("\u{0}") { throw .invalidRequest(field: field, reason: "contains NUL") }
            if value.unicodeScalars.contains("\n") { throw .invalidRequest(field: field, reason: "contains a newline") }
            if value.unicodeScalars.contains("/") { throw .invalidRequest(field: field, reason: "contains \"/\"") }
            return value
        }
    }

    /// An array of 1 to `limit` strings, each with its indexed field.
    func strings(_ name: String, limit: Int, of noun: String) throws(GitError) -> [(field: String, value: String)] {
        guard isPresent(name) else { throw .invalidRequest(field: field(name), reason: "is missing") }
        guard case .array(let values) = values[name] else { throw .invalidRequest(field: field(name), reason: "expected an array of \(noun)") }
        guard (1...limit).contains(values.count) else { throw .invalidRequest(field: field(name), reason: "expected 1 to \(limit) \(noun)") }
        var items: [(field: String, value: String)] = []
        for (index, value) in values.enumerated() {
            let itemField = field("\(name)[\(index)]")
            guard case .string(let string) = value else { throw .invalidRequest(field: itemField, reason: "expected a string") }
            items.append((itemField, string))
        }
        return items
    }

    func menuItems(_ name: String) throws(GitError) -> [MenuItem] {
        guard isPresent(name) else { throw .invalidRequest(field: field(name), reason: "is missing") }
        guard case .array(let values) = values[name] else { throw .invalidRequest(field: field(name), reason: "expected an array of menu items") }
        guard (1...BridgeRequest.menuItemsLimit).contains(values.count) else { throw .invalidRequest(field: field(name), reason: "expected 1 to 30 items") }
        var items: [MenuItem] = [], ids: Set<String> = []
        for (index, value) in values.enumerated() {
            let itemField = field("\(name)[\(index)]")
            guard case .object(let object) = value else { throw .invalidRequest(field: itemField, reason: "expected an object") }
            let item = try MenuItem(coded: Params(values: object, prefix: itemField + "."))
            if case .item(let id, _, _, _) = item, !ids.insert(id).inserted {
                throw .invalidRequest(field: itemField + ".id", reason: "is used by another item")
            }
            items.append(item)
        }
        return items
    }

    /// An array of objects with only the given keys, each read with its index in its fields.
    func objects(_ name: String, keys: Set<String>) throws(GitError) -> [Params] {
        guard isPresent(name) else { throw .invalidRequest(field: field(name), reason: "is missing") }
        guard case .array(let values) = values[name] else { throw .invalidRequest(field: field(name), reason: "expected an array of objects") }
        var items: [Params] = []
        for (index, value) in values.enumerated() {
            let itemField = field("\(name)[\(index)]")
            guard case .object(let object) = value else { throw .invalidRequest(field: itemField, reason: "expected an object") }
            let item = Params(values: object, prefix: itemField + ".")
            try item.rejectingUnknownKeys(keys)
            items.append(item)
        }
        return items
    }

    func coordinate(_ name: String) throws(GitError) -> Double {
        guard isPresent(name) else { throw .invalidRequest(field: field(name), reason: "is missing") }
        guard case .number(let number) = values[name], number.isFinite, number >= 0 else {
            throw .invalidRequest(field: field(name), reason: "expected a number of 0 or more")
        }
        return number
    }

    func finite(_ name: String) throws(GitError) -> Double {
        guard isPresent(name) else { throw .invalidRequest(field: field(name), reason: "is missing") }
        guard case .number(let number) = values[name], number.isFinite else { throw .invalidRequest(field: field(name), reason: "expected a finite number") }
        return number
    }

    /// A finite number above 0.
    func length(_ name: String) throws(GitError) -> Double {
        guard isPresent(name) else { throw .invalidRequest(field: field(name), reason: "is missing") }
        guard case .number(let number) = values[name], number.isFinite, number > 0 else {
            throw .invalidRequest(field: field(name), reason: "expected a number above 0")
        }
        return number
    }

    /// A preview site's URL as the site and the address, which starts with `/` and has at most 4,096 characters.
    func siteURL(_ name: String) throws(GitError) -> (PreviewSite, String) {
        let raw = try string(name)
        guard let separator = raw.range(of: "://"), URL(string: raw) != nil else {
            let reason = "expected a \(SiteLocation.scheme)://, \(PreviewSite.pictureScheme)://, http:// or https:// URL"
            throw .invalidRequest(field: field(name), reason: reason)
        }
        let host = raw[separator.upperBound...].prefix { !"/?#".contains($0) }, address = String(raw[host.endIndex...])
        let site = try prefixingFields { () throws(GitError) -> PreviewSite in
            switch raw[..<separator.lowerBound] {
            case SiteLocation.scheme: .files(try SiteLocation(host: String(host)))
            case PreviewSite.pictureScheme: try PreviewSite(pictureHost: String(host))
            default: .server(try ServerOrigin(String(raw[..<host.endIndex])))
            }
        }
        try checkAddress(address, name)
        return (site, address)
    }

    func origin(_ name: String) throws(GitError) -> ServerOrigin {
        let raw = try string(name)
        return try Self.naming(field(name)) { () throws(GitError) in try ServerOrigin(raw) }
    }

    /// A page's address on its site: a path from `/`, with its query and fragment.
    func address(_ name: String) throws(GitError) -> String {
        let address = try string(name)
        try checkAddress(address, name)
        return address
    }

    private func checkAddress(_ address: String, _ name: String) throws(GitError) {
        guard address.hasPrefix("/") else { throw .invalidRequest(field: field(name), reason: "expected an address starting with /") }
        guard address.count <= BridgeRequest.previewAddressLimit else {
            throw .invalidRequest(field: field(name), reason: "has an address over 4,096 characters")
        }
    }

    func optionalObject(_ name: String) throws(GitError) -> [String: JSONValue]? {
        guard isPresent(name) else { return nil }
        guard case .object(let object) = values[name] else { throw .invalidRequest(field: field(name), reason: "expected an object") }
        return object
    }

    func bool(_ name: String) throws(GitError) -> Bool {
        guard isPresent(name) else { throw .invalidRequest(field: field(name), reason: "is missing") }
        guard case .bool(let bool) = values[name] else { throw .invalidRequest(field: field(name), reason: "expected a boolean") }
        return bool
    }

    func integer(_ name: String) throws(GitError) -> Int {
        guard isPresent(name) else { throw .invalidRequest(field: field(name), reason: "is missing") }
        guard case .number(let number) = values[name], let value = Int(exactly: number) else {
            throw .invalidRequest(field: field(name), reason: "expected a whole number")
        }
        return value
    }

    /// A whole number from 1.
    func counting(_ name: String) throws(GitError) -> Int {
        let value = try integer(name)
        guard value >= 1 else { throw .invalidRequest(field: field(name), reason: "expected a whole number from 1") }
        return value
    }

    func rejectingUnknownKeys(_ known: Set<String>) throws(GitError) {
        if let key = values.keys.filter({ !known.contains($0) }).min() { throw .invalidRequest(field: field(key), reason: "isn't a field Heres knows") }
    }

    /// Runs a validation whose errors name bare fields, naming them after `prefix`.
    func prefixingFields<T>(_ validate: () throws(GitError) -> T) throws(GitError) -> T {
        do {
            return try validate()
        } catch .invalidRequest(let name, let reason) {
            throw .invalidRequest(field: field(name), reason: reason)
        }
    }

    private static func naming<T>(_ field: String, _ validate: () throws(GitError) -> T) throws(GitError) -> T {
        do {
            return try validate()
        } catch .invalidRequest(field: _, let reason) {
            throw .invalidRequest(field: field, reason: reason)
        }
    }
}
