import AppKit
import FilePreviews
import GitCore
import PDFPages
import UniformTypeIdentifiers
import WebKit

/// Answers a worktree page's bridge requests, keeps its preferences, and sends it events.
@MainActor
final class Bridge: NSObject, WKScriptMessageHandlerWithReply {
    /// The page reaches the bridge as `window.webkit.messageHandlers.heres`.
    static let name = "heres"

    /// An event for the page's `window.heres.onEvent`.
    enum Event {
        case refresh, shown, workingTree, focusSearch, toggleDiffLayout, toggleUncommitted, toggleWebsite, fetch, pull, getLatest, navigate, sendSelection
        case previousNote, nextNote, replies, addComment, sendReview, previousComment, nextComment, agentStatus, cleanUp, switchBranch, newBranch, modeChanged
        case keptVersionsChanged, copyMessage, versionNotes, serversChanged
        case preview(PreviewEvent), previewMark(PreviewSide, PreviewMessage)
    }

    private enum Navigation {
        case target(OpenTarget)
        case notes(NoteSet)
    }

    private static let globalPrefsKey = "prefs.global"

    weak var webView: WKWebView?
    weak var preview: SitePreview?
    weak var servers: ServerFinder?
    private let client: GitClient
    private let pdfs: PDFReader
    private let previews: FilePreviewReader
    private let previewCopies: PreviewCopies
    private let selections: SelectionStore
    private let agentStatus: AgentStatusStore
    private let modes: ModeStore
    private let keeper: VersionKeeper
    private let pictureTaker: SitePictureTaker
    private let runs: ServerRuns
    private let claude: ClaudeCommand
    private let defaults: UserDefaults
    private let showWorktree: @MainActor (String, WorktreeOpen?) async -> BridgeReply
    private let readWorktrees: @MainActor () -> Void
    private var pendingNavigation: Navigation?
    private var pendingReplies: [ReviewReplies] = []
    private var fetchOnOpen: Bool
    private var chosenMenuItem: String?
    private var isClosed = false
    private let screenshotsFolder: URL
    private let versionNotesFolder: URL
    private let sitePicturesFolder: URL
    private var screenshots = ScreenshotLedger()
    private var pictureHold = PictureHold()
    private var pictureTake: Task<Result<TakenPicture?, PictureFailure>, Never>?
    private var filesChangedAt: ContinuousClock.Instant?
    private var undoEntry: (id: String, undo: UndoGetBack)?
    private var savedFiles: [String: URL] = [:]
    // each file's Quick Look window, with the number of the press whose versions it shows
    private var quickLooks: [RepoPath: (press: Int, window: QuickLookWindowController)] = [:]
    private var quickLookPresses = 0
    // how often the page's servers were stopped together, which ends a start that still asks
    private var serverStops = 0
    /// The page's count of unsent comments, as its latest `setReview` or `sendReview` gave it.
    private(set) var unsentComments = 0

    /// Builds the bridge of a client's page; `fetchOnOpen` is its one `takeAutoFetch` answer, and the closures switch and re-read the window's worktrees.
    init(
        client: GitClient, selections: SelectionStore, agentStatus: AgentStatusStore, modes: ModeStore, keeper: VersionKeeper,
        pictureTaker: SitePictureTaker, runs: ServerRuns, claude: ClaudeCommand, fetchOnOpen: Bool, defaults: UserDefaults = .standard,
        screenshotsFolder: URL = Screenshots.folder(besides: SelectionSnapshot.fileURL),
        versionNotesFolder: URL = VersionNotes.folder(besides: SelectionSnapshot.fileURL),
        sitePicturesFolder: URL = SitePictures.folder(besides: SelectionSnapshot.fileURL),
        showWorktree: @escaping @MainActor (String, WorktreeOpen?) async -> BridgeReply, readWorktrees: @escaping @MainActor () -> Void
    ) {
        self.screenshotsFolder = screenshotsFolder
        self.versionNotesFolder = versionNotesFolder
        self.sitePicturesFolder = sitePicturesFolder
        self.client = client
        self.pdfs = PDFReader(client: client)
        self.previewCopies = PreviewCopies(folder: PreviewCopies.processFolder)
        self.previews = FilePreviewReader(client: client, copies: previewCopies)
        self.selections = selections
        self.agentStatus = agentStatus
        self.modes = modes
        self.keeper = keeper
        self.pictureTaker = pictureTaker
        self.runs = runs
        self.claude = claude
        self.fetchOnOpen = fetchOnOpen
        self.defaults = defaults
        self.showWorktree = showWorktree
        self.readWorktrees = readWorktrees
    }

    func userContentController(
        _ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
        replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void
    ) {
        let request: BridgeRequest
        do throws(GitError) {
            request = try Self.decode(message.body)
        } catch {
            replyHandler(Self.foundationObject(BridgeReply(error).json), nil)
            return
        }
        Task {
            replyHandler(Self.foundationObject(await reply(to: request).json), nil)
            wakePage()
        }
    }

    // macOS suspends a page that can't be seen, which a call into it keeps from stopping before it handles the reply
    private func wakePage() {
        guard let webView, webView.window?.occlusionState.contains(.visible) != true else { return }
        webView.callAsyncJavaScript("", arguments: [:], in: nil, in: .page, completionHandler: nil)
    }

    /// Tells the page that the worktree's files changed, and notes when, for a picture's take to wait until they are still.
    func filesChanged() {
        filesChangedAt = .now
        send(.workingTree)
    }

    /// Sends the page an event; the page drops events that arrive before it has loaded.
    func send(_ event: Event) {
        let payload: [String: Any] = switch event {
        case .refresh: ["type": "refresh"]
        case .shown: ["type": "shown"]
        case .workingTree: ["type": "workingTree"]
        case .focusSearch: ["type": "command", "name": "focusSearch"]
        case .toggleDiffLayout: ["type": "command", "name": "toggleDiffLayout"]
        case .toggleUncommitted: ["type": "command", "name": "toggleUncommitted"]
        case .toggleWebsite: ["type": "command", "name": "toggleWebsite"]
        case .fetch: ["type": "command", "name": "fetch"]
        case .pull: ["type": "command", "name": "pull"]
        case .getLatest: ["type": "command", "name": "getLatest"]
        case .navigate: ["type": "navigate"]
        case .sendSelection: ["type": "command", "name": "sendSelection"]
        case .previousNote: ["type": "command", "name": "previousNote"]
        case .nextNote: ["type": "command", "name": "nextNote"]
        case .replies: ["type": "replies"]
        case .addComment: ["type": "command", "name": "addComment"]
        case .sendReview: ["type": "command", "name": "sendReview"]
        case .copyMessage: ["type": "command", "name": "copyMessage"]
        case .previousComment: ["type": "command", "name": "previousComment"]
        case .nextComment: ["type": "command", "name": "nextComment"]
        case .agentStatus: ["type": "agentStatus"]
        case .cleanUp: ["type": "command", "name": "cleanUp"]
        case .switchBranch: ["type": "command", "name": "switchBranch"]
        case .newBranch: ["type": "command", "name": "newBranch"]
        case .modeChanged: ["type": "modeChanged"]
        case .keptVersionsChanged: ["type": "keptVersionsChanged"]
        case .versionNotes: ["type": "versionNotes"]
        case .serversChanged: ["type": "serversChanged"]
        case .preview(let event):
            [
                "type": "preview", "side": event.side.rawValue, "state": event.state.rawValue, "address": event.address ?? NSNull(),
                "title": event.title ?? NSNull(), "message": event.message ?? NSNull(), "file": event.file ?? NSNull(),
                "updatesItself": event.updatesItself,
            ]
        case .previewMark(let side, let message):
            (message.markFields ?? [:]).merging(["type": "previewMark", "side": side.rawValue]) { $1 }
        }
        webView?.callAsyncJavaScript("window.heres?.onEvent(event)", arguments: ["event": payload], in: nil, in: .page, completionHandler: nil)
    }

    /// Keeps a target for the page to take with `takeNavigation`, replacing any it hasn't taken, and tells the page.
    func queueNavigation(_ target: OpenTarget) {
        pendingNavigation = .target(target)
        send(.navigate)
    }

    /// Keeps a note set for the page to take with `takeNavigation`, replacing any target or set it hasn't taken, and tells the page.
    func queueNotes(_ set: NoteSet) {
        pendingNavigation = .notes(set)
        send(.navigate)
    }

    /// Keeps an agent's replies for the page to take with `takeReplies`, after any it hasn't taken, and tells the page.
    func queueReplies(_ replies: ReviewReplies) {
        pendingReplies.append(replies)
        send(.replies)
    }

    /// Stops the servers Heres started in the worktree, those still being asked about or started included.
    func stopServers() {
        serverStops += 1
        let runs = runs, worktree = RepoKey(root: client.repo.root)
        Task { await runs.stopAll(in: worktree) }
    }

    /// Stops storing the page's reports and reviews, deletes its screenshots, ends its picture's take and servers, and drops what it holds, once it has closed.
    func close() {
        isClosed = true
        stopServers()
        Screenshots.delete(screenshots.takeAll())
        undoEntry = nil
        savedFiles = [:]
        // each window takes itself out as it closes
        for (_, window) in quickLooks.values { window.close() }
        pictureTake?.cancel()
        pictureHold.drop()
    }

    private static func decode(_ body: Any) throws(GitError) -> BridgeRequest {
        guard let body = body as? [String: Any], let kind = body["kind"] as? String else {
            throw .invalidRequest(field: "kind", reason: "expected a string")
        }
        guard let params = body["params"] as? [String: Any] else { throw .invalidRequest(field: "params", reason: "expected an object") }
        return try BridgeRequest.decode(kind: kind, params: params)
    }

    private func reply(to request: BridgeRequest) async -> BridgeReply {
        switch request {
        case .repoInfo:
            return .repoInfo(client.repo)
        case .git(let gitRequest):
            return await BridgeReply.run(gitRequest, on: client)
        case .pdf, .pdfPage:
            return await pdfs.reply(to: request)
        case .filePreview:
            return await previews.reply(to: request)
        case .openQuickLook(let old, let new):
            return await openQuickLook(old: old, new: new)
        case .action(let action):
            let perform = { () async -> BridgeReply in
                do throws(GitError) {
                    try await self.client.perform(action)
                    return .success([:])
                } catch {
                    return BridgeReply(error)
                }
            }
            if case .download = action { return await perform() }
            return await duringAction(perform)
        case .prefs:
            var data: [String: JSONValue] = [:]
            for (name, key) in ["global": Self.globalPrefsKey, "window": windowPrefsKey, "repo": Self.repoPrefsKey(client.repo.root)] {
                do {
                    data[name] = .object(try prefs(key))
                } catch {
                    return Self.prefsFailure(key, error)
                }
            }
            return .success(data)
        case .setPrefs(let global, let window, let repo):
            for (changes, key) in [(repo, Self.repoPrefsKey(client.repo.root)), (window, windowPrefsKey), (global, Self.globalPrefsKey)] {
                guard let changes else { continue }
                let reply = merge(changes, into: key)
                guard case .success = reply else { return reply }
            }
            return .success([:])
        case .copyText(let text):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            return .success([:])
        case .showWorktree(let path, let open):
            return await showWorktree(path, open)
        case .worktrees(let full):
            return await BridgeReply.worktrees(full: full, on: client)
        case .cleanupCandidates:
            return await BridgeReply.cleanupCandidates(on: client)
        case .combinedDrafts(let bases, let tips):
            return await BridgeReply.combinedDrafts(bases: bases, tips: tips, on: client)
        case .activity:
            return await BridgeReply.activity(on: client)
        case .contextMenu(let items, let x, let y):
            return .success(["chosen": popUpMenu(items, x: x, y: y).map(JSONValue.string) ?? .null])
        case .revealInFinder(let path):
            return await revealWorktree(path)
        case .link(let commit, let base, let file, let lines):
            do throws(GitError) {
                let folder = URL(fileURLWithPath: client.repo.root, isDirectory: true)
                let target = try OpenTarget(folder: folder, commit: commit, base: base, file: file, lines: lines)
                return .success(["url": .string(target.url.absoluteString)])
            } catch {
                return BridgeReply(error)
            }
        case .takeNavigation:
            defer { pendingNavigation = nil }
            switch pendingNavigation {
            case .target(let target): return .navigation(target)
            case .notes(let set): return .notes(set)
            case nil: return .success([:])
            }
        case .setSelection(let report), .sendSelection(let report):
            // a report the page sent as it closed would bring its entry back
            guard !isClosed else { return .success([:]) }
            let key = RepoKey(root: client.repo.root)
            do {
                if case .sendSelection = request {
                    try selections.send(report, for: key, commonDir: client.repo.commonDir, id: UUID(), at: Date())
                } else {
                    try selections.update(report, for: key, commonDir: client.repo.commonDir)
                }
                return .success([:])
            } catch {
                return .failure(code: "selectionFailed", message: error.localizedDescription)
            }
        case .setReview(let review, let unsent):
            return storeReview(unsent: unsent) { key, commonDir in try selections.updateReview(review, for: key, commonDir: commonDir) }
        case .sendReview(let review, let sent, let unsent):
            return storeReview(unsent: unsent) { key, commonDir in
                try selections.sendReview(review, sent: sent, for: key, commonDir: commonDir, id: UUID(), at: Date())
            }
        case .takeReplies:
            defer { pendingReplies = [] }
            return .replies(pendingReplies)
        case .claudeCommand:
            return .success(["found": .bool(claude.find() != nil)])
        case .sendToCloud(let session, let message):
            guard let code = claude.find() else {
                return .failure(code: "claudeNotFound", message: ClaudeCode.notFoundMessage(candidates: claude.candidates))
            }
            do throws(CloudSendError) {
                try await code.send(message, to: session)
                return .success([:])
            } catch {
                return .failure(code: error.code, message: error.message)
            }
        case .openCloudSession(let session):
            guard NSWorkspace.shared.open(session.url) else {
                return .failure(code: "openFailed", message: "The browser couldn't open \(session.url.absoluteString).")
            }
            return .success([:])
        case .agentStatus:
            return .success(agentStatus.replyData(commonDir: client.repo.commonDir))
        case .takeAutoFetch:
            defer { fetchOnOpen = false }
            return .success(["fetch": .bool(fetchOnOpen)])
        case .removeWorktree(let target, let agentSession):
            return await duringAction { await self.removeWorktree(target, agentSession: agentSession) }
        case .cleanUp(let request):
            return await duringAction {
                for target in request.worktrees { await self.runs.stopAll(in: RepoKey(root: target.path)) }
                let result = await self.client.cleanUp(request)
                if result.worktrees.contains(where: { $0 == nil }) { self.readWorktrees() }
                return .cleanUp(request, result)
            }
        case .switchBranch(let request):
            return await duringAction {
                do throws(GitError) {
                    let result = try await self.client.switchBranch(request) { question in await self.confirm(question, target: request.target) }
                    // the worktree's branch changed
                    if result != nil { self.readWorktrees() }
                    return .switchBranch(result)
                } catch {
                    return BridgeReply(error)
                }
            }
        case .createBranch(let name, let start):
            do throws(GitError) {
                try await client.createBranch(name, at: start)
                return .success([:])
            } catch {
                return BridgeReply(error)
            }
        case .mode:
            return .success(modes.windowReply(forRepository: RepoKey(root: client.repo.commonDir)))
        case .setTool(let tool, let on):
            do throws(GitError) {
                try modes.setTool(tool, on: on, forRepository: RepoKey(root: client.repo.commonDir))
                return .success([:])
            } catch {
                var message = "\(error)"
                if case .failure(_, let text) = BridgeReply(error) { message = text }
                return .failure(code: "modesFailed", message: message)
            }
        case .versionNotes(let request):
            return BridgeReply.versionNotes(request, commonDir: client.repo.commonDir, in: versionNotesFolder)
        case .sitePictures(let hash):
            do throws(GitError) {
                let tree = try await client.tree(of: hash)
                return .sitePictures(try SitePictures.pictures(tree: tree, commonDir: client.repo.commonDir, in: sitePicturesFolder))
            } catch {
                return BridgeReply(error)
            }
        case .takeSitePicture(let version, let origin, let address):
            return await takeSitePicture(address, of: version, from: origin)
        case .keepSitePicture(let id):
            return await keepSitePicture(id)
        case .preview(let request):
            guard let preview else { return Self.windowClosed }
            preview.show(request)
            return .success([:])
        case .previewCommand(let command):
            guard let preview else { return Self.windowClosed }
            preview.perform(command)
            return .success([:])
        case .chooseSiteFolder:
            return await chooseSiteFolder()
        case .servers:
            guard let servers else { return Self.windowClosed }
            return await servers.reply()
        case .startServer(let entry, let command, let folder):
            return await startServer(entry: entry, command: command, folder: folder)
        case .stopServer(let id):
            await runs.stop(id)
            return .success([:])
        case .previewPinMode(let on):
            guard let preview else { return Self.windowClosed }
            preview.setPinMode(on)
            return .success([:])
        case .previewPins(let request):
            guard let preview else { return Self.windowClosed }
            preview.setPins(request)
            return .success([:])
        case .screenshot(let request):
            return await screenshot(request)
        case .discardScreenshots(let paths):
            Screenshots.delete(screenshots.take(paths))
            return .success([:])
        case .copyScreenshots(let paths):
            let existing = screenshots.held(paths).filter { FileManager.default.fileExists(atPath: $0) }
            guard !existing.isEmpty else {
                return .failure(code: "screenshotsGone", message: "The screenshots are gone: Heres deletes them when their review or window closes.")
            }
            Screenshots.copy(existing, to: .general)
            return .success(["count": .number(Double(existing.count))])
        case .importPicture(let data):
            let folder = screenshotsFolder
            return await writePicture { () throws(PictureFailure) in try Pictures.importPicture(data, into: folder) }
        case .choosePicture:
            return await choosePicture()
        case .markPicture(let path, let rect):
            return await markPicture(at: path, rect: rect)
        case .getBack(let request, let label):
            return await duringAction { await self.getBack(request, label: label) }
        case .undoGetBack(let id):
            return await duringAction { await self.undoGetBack(id) }
        case .keptVersions:
            let repository = RepoKey(root: client.repo.commonDir), folder = client.repo.history == "heres"
            return .success([
                "on": .bool(folder || keeper.keeps(repository: repository)), "folder": .bool(folder),
                "failure": keeper.failure(of: repository).map(JSONValue.string) ?? .null,
            ])
        case .setKeptVersions(let on):
            return await setKeptVersions(on)
        case .saveCopy(let commit, let file, let name):
            return await saveCopy(commit, file: file, name: name)
        case .revealSaved(let id):
            guard !isClosed else { return Self.windowClosed }
            guard let url = savedFiles[id] else { return Self.unknownID }
            guard FileManager.default.fileExists(atPath: url.path) else {
                return .failure(code: "revealFailed", message: "The saved file is no longer there.")
            }
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return .success([:])
        }
    }

    /// Turns keeping versions of the page's repository on or off after asking in a sheet; replies with the state, or `cancelled`.
    func setKeptVersions(_ on: Bool) async -> BridgeReply {
        let repository = RepoKey(root: client.repo.commonDir)
        guard client.repo.history == "git" else {
            return .failure(code: "keptVersionsFailed", message: "Heres keeps versions of this folder for as long as it keeps the folder's history.")
        }
        guard on != keeper.keeps(repository: repository) else { return .success(["on": .bool(on)]) }
        guard !isClosed, let window = webView?.window else { return Self.windowClosed }
        let tools = repositoryTools, folder = URL(fileURLWithPath: client.repo.commonDir).deletingLastPathComponent().lastPathComponent
        let text: (message: String, detail: String, button: String)
        if on {
            text = AppWords.keepVersionsQuestion(folder: folder, tools)
        } else {
            do throws(GitError) {
                text = AppWords.stopVersionsQuestion(folder: folder, count: try await client.versionCount(), tools)
            } catch {
                return BridgeReply(error)
            }
        }
        let alert = NSAlert()
        alert.messageText = text.message
        alert.informativeText = text.detail
        alert.addButton(withTitle: text.button).hasDestructiveAction = !on
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        guard await alert.beginSheetModal(for: window) == .alertFirstButtonReturn else { return .success(["cancelled": .bool(true)]) }
        do throws(GitError) {
            try await keeper.setKeeps(on, client: client)
        } catch {
            return BridgeReply(error)
        }
        return .success(["on": .bool(keeper.keeps(repository: repository))])
    }

    // the keeper records nothing in the page's worktree while the action runs
    private func duringAction(_ action: () async -> BridgeReply) async -> BridgeReply {
        let worktree = client.repo.root
        keeper.actionStarted(worktree: worktree)
        defer { keeper.actionEnded(worktree: worktree) }
        return await action()
    }

    // copies both versions, then shows them in the file's window, in place of an earlier press's; a side that can't be copied opens none
    private func openQuickLook(old: PreviewSource?, new: PreviewSource?) async -> BridgeReply {
        guard !isClosed else { return Self.windowClosed }
        guard let path = (new ?? old)?.path else { return BridgeReply(.invalidRequest(field: "new", reason: "is missing, and so is old")) }
        quickLookPresses += 1
        let press = quickLookPresses
        var panes: [QuickLookPane] = []
        for (source, label) in [(old, new == nil ? "Removed" : "Before"), (new, old == nil ? "Added" : "After")] {
            guard let source else { continue }
            do throws(QuickLookFailure) {
                panes.append(try await quickLookPane(source, label: label))
            } catch {
                deleteCopies(panes.map(\.copy))
                return error.reply
            }
        }
        guard !isClosed else {
            deleteCopies(panes.map(\.copy))
            return Self.windowClosed
        }
        if let shown = quickLooks[path] {
            // a later press's versions stay
            guard shown.press < press else {
                deleteCopies(panes.map(\.copy))
                return .success([:])
            }
            deleteCopies(shown.window.replace(panes))
            quickLooks[path] = (press, shown.window)
            shown.window.showWindow(nil)
            return .success([:])
        }
        let window = QuickLookWindowController(name: Self.fileName(path), panes: panes) { [weak self] copies in
            self?.quickLooks[path] = nil
            self?.deleteCopies(copies)
        }
        quickLooks[path] = (press, window)
        window.showWindow(nil)
        return .success([:])
    }

    // copies a version for a Quick Look window, keeping no copy when it fails
    private func quickLookPane(_ source: PreviewSource, label: String) async throws(QuickLookFailure) -> QuickLookPane {
        // macOS goes by the extension, so the copy keeps the file's own name
        let name = Self.fileName(source.path), copy: URL
        do {
            copy = try previewCopies.make(name: name)
        } catch {
            throw .unavailable("Could not make a folder for a copy of “\(name)”: \(error.localizedDescription)")
        }
        let failure: QuickLookFailure
        do throws(GitError) {
            switch try await client.copyFile(at: source.commit, path: source.path, limit: BridgeRequest.previewFileLimit, to: copy) {
            case .copied(let size): return QuickLookPane(label: label, copy: copy, size: size)
            case .absent: failure = .unavailable("“\(name)” isn't there any more.")
            case .tooLarge: failure = .unavailable("“\(name)” is over 100 MiB, too large for Quick Look.")
            case .notRegular: failure = .unavailable("“\(name)” isn't a regular file.")
            }
        } catch {
            failure = QuickLookFailure(reply: BridgeReply(error))
        }
        previewCopies.delete(copy)
        throw failure
    }

    private struct QuickLookFailure: Error {
        let reply: BridgeReply

        static func unavailable(_ message: String) -> QuickLookFailure {
            QuickLookFailure(reply: .failure(code: "previewUnavailable", message: message))
        }
    }

    private func deleteCopies(_ copies: [URL]) {
        for copy in copies { previewCopies.delete(copy) }
    }

    private static func fileName(_ path: RepoPath) -> String {
        path.value.split(separator: "/").last.map(String.init) ?? path.value
    }

    private static let windowClosed = BridgeReply.failure(code: "windowClosed", message: "The window was closed.")
    private static let unknownID = BridgeReply.failure(code: "unknownId", message: "This is no longer available.")

    // a successful Get back replaces the window's Undo entry; one finishing after the window closed keeps none
    private func getBack(_ request: GetBackRequest, label: String) async -> BridgeReply {
        guard !isClosed else { return Self.windowClosed }
        let result: GetBackResult?
        do throws(GitError) {
            result = try await client.getBack(request, keeping: versionKeeping) { question in await self.askGetBack(question, label: label) }
        } catch {
            return BridgeReply(error)
        }
        guard !isClosed else { return Self.windowClosed }
        guard let result else { return .getBack(nil) }
        guard let undo = result.undo else { return .getBack((stash: result.stashName, undo: nil), before: result.before) }
        let id = UUID().uuidString
        undoEntry = (id, undo)
        return .getBack((stash: result.stashName, undo: id), before: result.before)
    }

    // Get back keeps the files as versions in a folder's history, and in a repository without commits that keeps versions
    private var versionKeeping: VersionKeeping? {
        guard client.repo.history == "heres" || keeper.keeps(repository: RepoKey(root: client.repo.commonDir)) else { return nil }
        return VersionKeeping(temporaryFolder: FileManager.default.temporaryDirectory) { Date() }
    }

    // the entry is taken while Undo runs, so a second request can't run it too, and put back when Undo fails, since nothing changed
    private func undoGetBack(_ id: String) async -> BridgeReply {
        guard !isClosed else { return Self.windowClosed }
        guard let entry = undoEntry, entry.id == id else { return Self.unknownID }
        undoEntry = nil
        do throws(GitError) {
            return .undoGetBack(try await client.undoGetBack(entry.undo, keeping: versionKeeping))
        } catch {
            if !isClosed, undoEntry == nil { undoEntry = entry }
            return BridgeReply(error)
        }
    }

    // asks Get back's question in a sheet on the window; no window answers no
    private func askGetBack(_ question: GetBackQuestion, label: String) async -> Bool {
        guard let window = webView?.window else { return false }
        let tools = repositoryTools, text = AppWords.getBackQuestion(question, label: label, folder: client.repo.name, tools)
        let alert = NSAlert()
        alert.messageText = text.message
        alert.informativeText = text.detail
        alert.addButton(withTitle: AppWords.text(.getBackButton, tools))
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }

    // asks where to save in a sheet, then writes the version as a zip or the file there; the panel asks before replacing
    private func saveCopy(_ commit: CommitHash, file: RepoPath?, name: String) async -> BridgeReply {
        guard !isClosed, let window = webView?.window else { return Self.windowClosed }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        let fileExtension = (name as NSString).pathExtension
        if !fileExtension.isEmpty, let type = UTType(filenameExtension: fileExtension) { panel.allowedContentTypes = [type] }
        guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return .saveCopy(nil) }
        do throws(GitError) {
            if let file {
                try await client.saveFile(commit, path: file, to: url)
            } else {
                try await client.saveArchive(commit, prefix: GitClient.archivePrefix(fileName: url.lastPathComponent), to: url)
            }
        } catch {
            return BridgeReply(error)
        }
        guard !isClosed else { return Self.windowClosed }
        let id = UUID().uuidString
        savedFiles[id] = url
        return .saveCopy((id: id, name: url.lastPathComponent))
    }

    // crops the view around the target and writes the PNG; a page that closed meanwhile gets none
    private func screenshot(_ request: ScreenshotRequest) async -> BridgeReply {
        guard !isClosed, let page = webView else { return Self.windowClosed }
        let target: WKWebView
        switch request.view {
        case .page: target = page
        case .before, .after:
            let side: PreviewSide = request.view == .before ? .before : .after
            guard let shown = preview?.shownWebView(side) else { return Self.screenshotFailed("The \(side.rawValue) side isn't shown.") }
            target = shown
        }
        let rectangle = CGRect(x: request.x, y: request.y, width: request.width, height: request.height)
        guard let crop = ScreenshotCrop.rectangle(target: rectangle, visible: Screenshots.visibleArea(of: target)) else {
            return Self.screenshotFailed("What you marked is outside the visible area.")
        }
        let url: URL
        do throws(ScreenshotFailure) {
            let image = try await Screenshots.snapshot(of: target, crop: crop)
            url = try Screenshots.write(image, pixelSize: ScreenshotCrop.pixelSize(of: crop.size), in: screenshotsFolder)
        } catch {
            return Self.screenshotFailed(error.message)
        }
        guard !isClosed else {
            Screenshots.delete([url.path])
            return Self.windowClosed
        }
        screenshots.record(url.path)
        return .success(["path": .string(url.path)])
    }

    // takes a page once the worktree's files are still, holding the picture in place of the last one; only the worktree the window shows is taken
    private func takeSitePicture(_ address: String, of version: CommitHash, from origin: ServerOrigin) async -> BridgeReply {
        guard !isClosed, let webView else { return Self.windowClosed }
        guard !webView.isHiddenOrHasHiddenAncestor else {
            return .failure(code: "worktreeHidden", message: "Heres takes pictures only of the worktree the window shows.")
        }
        pictureTake?.cancel()
        pictureHold.drop()
        let take = Task { () -> Result<TakenPicture?, PictureFailure> in
            await filesStill()
            do throws(PictureFailure) {
                return .success(try await pictureTaker.take(address, from: origin))
            } catch {
                return .failure(error)
            }
        }
        pictureTake = take
        let result = await take.value
        guard !isClosed else { return Self.windowClosed }
        switch result {
        case .success(let picture?):
            let id = pictureHold.hold(PictureHold.Held(version: version, takenAt: Date(), picture: picture))
            return .success(["id": .string(id), "address": .string(picture.address)])
        case .success(nil):
            return .success(["id": .null, "address": .string(address)])
        case .failure(let failure):
            return .failure(code: failure.code, message: failure.message)
        }
    }

    // a cancelled wait ends at once
    private func filesStill() async {
        let start = ContinuousClock.now
        while !Task.isCancelled, let wait = StillFiles.wait(at: .now, since: start, lastChange: filesChangedAt) { try? await Task.sleep(for: wait) }
    }

    private func keepSitePicture(_ id: String) async -> BridgeReply {
        guard let held = pictureHold.take(id) else {
            return .failure(code: PictureFailure.notHeld.code, message: PictureFailure.notHeld.message)
        }
        do throws(GitError) {
            try await Self.keep(held, tree: try await client.tree(of: held.version), commonDir: client.repo.commonDir, in: sitePicturesFolder)
            return .success([:])
        } catch {
            return BridgeReply(error)
        }
    }

    @concurrent private static func keep(_ held: PictureHold.Held, tree: CommitHash, commonDir: String, in folder: URL) async throws(GitError) {
        let picture = SitePicture(version: held.version, address: held.picture.address, takenAt: held.takenAt, cut: held.picture.cut)
        try SitePictures.keep(picture, images: held.picture.images, tree: tree, commonDir: commonDir, in: folder)
    }

    private static func screenshotFailed(_ message: String) -> BridgeReply {
        .failure(code: "screenshotFailed", message: message)
    }

    // asks for an image file in a sheet; replies as importPicture, or `cancelled`
    private func choosePicture() async -> BridgeReply {
        guard !isClosed, let window = webView?.window else { return Self.windowClosed }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]
        panel.message = "Choose a picture to add to your comment."
        panel.prompt = "Add"
        guard await panel.beginSheetModal(for: window) == .OK, let chosen = panel.url else { return .success(["cancelled": .bool(true)]) }
        let file = chosen.resolvingSymlinksInPath(), folder = screenshotsFolder
        return await writePicture { () throws(PictureFailure) in try Pictures.importPicture(at: file, into: folder) }
    }

    private func writePicture(_ write: @Sendable () throws(PictureFailure) -> WrittenPicture) async -> BridgeReply {
        do throws(PictureFailure) {
            let picture = try await Self.offMainActor(write)
            guard keepPicture(picture.url) else { return Self.windowClosed }
            return .success([
                "path": .string(picture.url.path), "width": .number(Double(picture.width)), "height": .number(Double(picture.height)),
                "content": .string(picture.png.base64EncodedString()),
            ])
        } catch {
            return .failure(code: error.code, message: error.message)
        }
    }

    // outlines only a picture this window wrote
    private func markPicture(at path: String, rect: PictureRect) async -> BridgeReply {
        guard !isClosed else { return Self.windowClosed }
        let folder = screenshotsFolder
        do throws(PictureFailure) {
            guard !screenshots.held([path]).isEmpty else { throw .gone }
            let url = try await Self.offMainActor { () throws(PictureFailure) in
                try Pictures.markPicture(at: URL(fileURLWithPath: path, isDirectory: false), rect: rect, into: folder)
            }
            guard keepPicture(url) else { return Self.windowClosed }
            return .success(["path": .string(url.path)])
        } catch {
            return .failure(code: error.code, message: error.message)
        }
    }

    // records a written picture in the ledger; false when the window closed meanwhile, which deletes the file
    private func keepPicture(_ url: URL) -> Bool {
        guard !isClosed else {
            Screenshots.delete([url.path])
            return false
        }
        screenshots.record(url.path)
        return true
    }

    @concurrent private static func offMainActor<T: Sendable>(_ work: @Sendable () throws(PictureFailure) -> T) async throws(PictureFailure) -> T {
        try work()
    }

    // asks for a folder in a sheet, starting at the worktree's top level; replies with its path relative to the top level, or null when cancelled
    private func chooseSiteFolder() async -> BridgeReply {
        guard let window = webView?.window else { return Self.windowClosed }
        let top = URL(fileURLWithPath: client.repo.root, isDirectory: true)
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = top
        panel.message = "Choose the folder that holds the site's index.html."
        panel.prompt = "Choose"
        guard await panel.beginSheetModal(for: window) == .OK, let folder = panel.url else { return .success(["path": .null]) }
        do throws(GitError) {
            let path = try SiteFolder.relative(folder.resolvingSymlinksInPath().path, in: top.resolvingSymlinksInPath().path, named: client.repo.root)
            return .success(["path": .string(path)])
        } catch {
            return BridgeReply(error)
        }
    }

    // starts the entry the page showed, after asking in a sheet unless its command was approved; `started` is false when cancelled
    private func startServer(entry: Int, command shown: String, folder: String) async -> BridgeReply {
        let stops = serverStops, named = await Self.launchServers(client)
        guard let server = named.first(where: { $0.entry == entry }), let command = server.command, command.text == shown, command.folder == folder else {
            return .failure(
                code: "launchChanged", message: ".claude/launch.json changed since Heres showed this command. Check it and start again."
            )
        }
        guard !isClosed, let window = webView?.window else { return Self.windowClosed }
        let approvals = ServerApprovals(defaults: defaults, commonDir: client.repo.commonDir)
        if !approvals.contains(command) {
            let text = AppWords.startServerQuestion(name: server.name, command: command, worktree: client.repo.name, repositoryTools)
            let alert = NSAlert()
            alert.messageText = text.message
            alert.informativeText = text.detail
            alert.addButton(withTitle: text.button)
            alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
            guard await alert.beginSheetModal(for: window) == .alertFirstButtonReturn else { return .success(["started": .bool(false)]) }
            approvals.add(command)
        }
        guard !isClosed else { return Self.windowClosed }
        guard serverStops == stops else { return .success(["started": .bool(false)]) }
        do throws(ServerRunError) {
            _ = try await runs.start(server, in: RepoKey(root: client.repo.root))
            return .success(["started": .bool(true)])
        } catch {
            return .failure(code: error.code, message: error.message)
        }
    }

    @concurrent private static func launchServers(_ client: GitClient) async -> [LaunchServer] {
        client.launchServers().servers
    }

    private var repositoryTools: ResolvedTools {
        modes.tools(forRepository: RepoKey(root: client.repo.commonDir))
    }

    // asks a switch's question in a sheet on the window; no window answers no
    private func confirm(_ question: SwitchQuestion, target: SwitchTarget) async -> Bool {
        guard let window = webView?.window else { return false }
        let alert = NSAlert(), name = target.shortName, tools = repositoryTools
        switch question {
        case .agentSession:
            alert.messageText = "A Claude Code session is working in “\(client.repo.name)”."
            alert.informativeText = "Switching to \(name) changes the files it's working on."
            alert.addButton(withTitle: "Switch")
        case .leaveCommits(let count):
            alert.messageText = AppWords.text(count == 1 ? .leaveCommit : .leaveCommits, tools, ["count": "\(count)"])
            alert.informativeText = AppWords.text(count == 1 ? .leaveCommitDetail : .leaveCommitsDetail, tools)
            alert.addButton(withTitle: "Switch").hasDestructiveAction = true
        case .bringChanges(let gitMessage):
            alert.messageText = "Switching to \(name) would overwrite your changes."
            alert.informativeText = AppWords.text(.bringChangesDetail, tools, ["message": gitMessage, "name": name])
            alert.addButton(withTitle: "Bring Changes")
        }
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }

    private func removeWorktree(_ target: WorktreeTarget, agentSession: Bool) async -> BridgeReply {
        guard let window = webView?.window else { return .failure(code: "windowClosed", message: "The window was closed.") }
        let alert = NSAlert(), tools = repositoryTools
        alert.messageText = AppWords.text(.removeWorktree, tools, ["name": URL(fileURLWithPath: target.path).lastPathComponent])
        let folder = (target.path as NSString).abbreviatingWithTildeInPath
        alert.informativeText = (FileManager.default.fileExists(atPath: target.path)
            ? AppWords.text(.removeWorktreeDetail, tools, ["folder": folder])
            : "Its folder is already gone. Heres removes its record.") + (agentSession ? " A Claude Code session is open in it." : "")
        alert.addButton(withTitle: "Remove").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        guard await alert.beginSheetModal(for: window) == .alertFirstButtonReturn else { return .success(["removed": .bool(false)]) }
        await runs.stopAll(in: RepoKey(root: target.path))
        do throws(GitError) {
            try await client.removeWorktree(target)
            readWorktrees()
            return .success(["removed": .bool(true)])
        } catch {
            return BridgeReply(error)
        }
    }

    // x and y are CSS pixels from the viewport's top left; popUp returns once the menu closes, after the chosen item's action
    private func popUpMenu(_ items: [MenuItem], x: Double, y: Double) -> String? {
        guard let webView else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        for item in items {
            switch item {
            case .separator:
                menu.addItem(.separator())
            case .copy:
                // the web view copies what ⌘C copies; the page isn't told
                let menuItem = NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "")
                menuItem.target = webView
                Self.setKeyEquivalent(of: #selector(NSText.copy(_:)), on: menuItem)
                menu.addItem(menuItem)
            case .item(let id, let title, let enabled, let shortcut):
                let menuItem = NSMenuItem(title: title, action: #selector(chooseMenuItem(_:)), keyEquivalent: "")
                menuItem.target = self
                menuItem.representedObject = id
                menuItem.isEnabled = enabled
                if let shortcut { Self.setKeyEquivalent(of: shortcut.action, on: menuItem) }
                menu.addItem(menuItem)
            }
        }
        let zoom = webView.pageZoom
        let point = NSPoint(x: x * zoom, y: webView.isFlipped ? y * zoom : webView.bounds.height - y * zoom)
        chosenMenuItem = nil
        menu.popUp(positioning: nil, at: point, in: webView)
        return chosenMenuItem
    }

    @objc private func chooseMenuItem(_ sender: NSMenuItem) {
        chosenMenuItem = sender.representedObject as? String
    }

    // shows the shortcut of the main menu's item for the same command; the item stays without one when the main menu has none
    private static func setKeyEquivalent(of action: Selector, on item: NSMenuItem) {
        guard let (key, modifiers) = MainMenu.keyEquivalent(of: action) else { return }
        item.keyEquivalent = key
        item.keyEquivalentModifierMask = modifiers
    }

    private func revealWorktree(_ path: String) async -> BridgeReply {
        let worktree = RepoKey(root: path)
        do throws(GitError) {
            guard let listed = try await client.worktrees().first(where: { !$0.isBare && !$0.isPrunable && RepoKey(root: $0.root) == worktree }) else {
                return BridgeReply(GitError.invalidRequest(field: "path", reason: "isn't a worktree of this repository"))
            }
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: listed.root, isDirectory: true)])
            return .success([:])
        } catch {
            return BridgeReply(error)
        }
    }

    private func storeReview(unsent: Int, _ store: (RepoKey, String) throws -> Void) -> BridgeReply {
        // a review the page sent as it closed would bring its entry back
        guard !isClosed else { return .success([:]) }
        unsentComments = unsent
        do {
            try store(RepoKey(root: client.repo.root), client.repo.commonDir)
            return .success([:])
        } catch {
            let message = if let error = error as? GitError, case .failure(_, let text) = BridgeReply(error) { text } else { error.localizedDescription }
            return .failure(code: "reviewFailed", message: message)
        }
    }

    private func prefs(_ key: String) throws -> [String: JSONValue] {
        guard let stored = defaults.object(forKey: key) else { return [:] }
        guard let data = stored as? Data else { throw CocoaError(.coderReadCorrupt) }
        return try JSONDecoder().decode([String: JSONValue].self, from: data)
    }

    // top-level keys replace the stored ones; others are kept
    private func merge(_ changes: [String: JSONValue], into key: String) -> BridgeReply {
        do {
            defaults.set(try JSONEncoder().encode(try prefs(key).merging(changes) { $1 }), forKey: key)
            return .success([:])
        } catch {
            return Self.prefsFailure(key, error)
        }
    }

    private static func repoPrefsKey(_ root: String) -> String {
        "prefs.repo.\(root)"
    }

    private var windowPrefsKey: String {
        "prefs.window.\(RepoKey(root: client.repo.commonDir).path)"
    }

    private static func prefsFailure(_ key: String, _ error: any Error) -> BridgeReply {
        .failure(code: "prefsFailed", message: "The preferences under \(key) couldn't be read or saved: \(error.localizedDescription)")
    }

    /// The value as the Foundation object a script message reply carries.
    static func foundationObject(_ value: JSONValue) -> Any {
        switch value {
        case .null: NSNull()
        case .bool(let bool): bool
        case .number(let number): number
        case .string(let string): string
        case .array(let array): array.map(foundationObject)
        case .object(let object): object.mapValues(foundationObject)
        }
    }
}

/// The server commands the user approved in a repository, with their folders; the last 50 are kept.
struct ServerApprovals {
    private static let limit = 50

    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults, commonDir: String) {
        self.defaults = defaults
        key = "approvedServers.\(RepoKey(root: commonDir).path)"
    }

    private var approved: [String] {
        defaults.stringArray(forKey: key) ?? []
    }

    func contains(_ command: LaunchCommand) -> Bool {
        approved.contains(Self.entry(command))
    }

    func add(_ command: LaunchCommand) {
        let entry = Self.entry(command)
        defaults.set(Array((approved.filter { $0 != entry } + [entry]).suffix(Self.limit)), forKey: key)
    }

    private static func entry(_ command: LaunchCommand) -> String {
        "\(command.folder)\n\(command.text)"
    }
}

private extension MenuShortcut {
    var action: Selector {
        switch self {
        case .sendSelection: #selector(RepoWindowController.sendSelection(_:))
        case .addComment: #selector(RepoWindowController.addComment(_:))
        case .sendReview: #selector(RepoWindowController.sendReview(_:))
        }
    }
}
