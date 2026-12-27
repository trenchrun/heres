import AppKit
import GitCore

/// Owns one repository's window: a page per worktree it has shown, one shown at a time.
@MainActor
final class RepoWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    /// The repository: its common dir as a key.
    let key: RepoKey
    /// Whether the window shows a folder's history rather than a repository.
    let isHistory: Bool
    private let selections: SelectionStore
    private let agentStatus: AgentStatusStore
    private let modes: ModeStore
    private let keeper: VersionKeeper
    private let pictureTaker: SitePictureTaker
    private let runs: ServerRuns
    private let claude: ClaudeCommand
    private let onClose: @MainActor (RepoKey) -> Void
    private let showRepository: @MainActor (GitClient) -> Void
    private let fallbackName: String
    private let content: NSView
    private var pages: [RepoKey: WorktreePage] = [:]
    private var shownKey: RepoKey
    private var worktrees: [Worktree] = []

    /// Builds the window showing the client's worktree; `onClose` runs once it closes, and `showRepository` opens a folder's new repository.
    init(
        client: GitClient, selections: SelectionStore, agentStatus: AgentStatusStore, modes: ModeStore, keeper: VersionKeeper,
        pictureTaker: SitePictureTaker, runs: ServerRuns, claude: ClaudeCommand, showRepository: @escaping @MainActor (GitClient) -> Void,
        onClose: @escaping @MainActor (RepoKey) -> Void
    ) {
        key = RepoKey(root: client.repo.commonDir)
        isHistory = client.repo.history == "heres"
        fallbackName = client.repo.name
        shownKey = RepoKey(root: client.repo.root)
        self.selections = selections
        self.agentStatus = agentStatus
        self.modes = modes
        self.keeper = keeper
        self.pictureTaker = pictureTaker
        self.runs = runs
        self.claude = claude
        self.onClose = onClose
        self.showRepository = showRepository

        let frame = NSRect(x: 0, y: 0, width: 1200, height: 800)
        content = NSView(frame: frame)
        let window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = fallbackName
        window.isReleasedWhenClosed = false
        window.contentView = content
        super.init(window: window)
        shouldCascadeWindows = false
        window.delegate = self
        // set on the controller: init(window:) clears an autosave name set on the window
        let autosaveName = "repo \(key.path)"
        if !window.setFrameUsingName(autosaveName) { window.center() }
        windowFrameAutosaveName = autosaveName
        addPage(client, fetchOnOpen: true)
        setSubtitle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("RepoWindowController is created in code")
    }

    private var shown: WorktreePage {
        // the shown page is never closed before the window
        pages[shownKey]!
    }

    /// "1 unsent comment" or "<count> unsent comments".
    static func unsentPhrase(_ count: Int) -> String {
        count == 1 ? "1 unsent comment" : "\(count) unsent comments"
    }

    /// The pages with unsent comments, by name, for the quit alert.
    var unsentPages: [(name: String, count: Int)] {
        pages.values.filter { $0.unsentComments > 0 }.map { (name(of: $0), $0.unsentComments) }.sorted { $0.name < $1.name }
    }

    /// The tools of the repository's mode.
    var tools: ResolvedTools {
        modes.tools(forRepository: key)
    }

    /// The page of a worktree the window holds, shown or hidden.
    func page(for worktree: RepoKey) -> WorktreePage? {
        pages[worktree]
    }

    /// Makes the client's worktree the shown one, reusing its page or adding one, and returns the page; doesn't order the window.
    func show(_ client: GitClient) -> WorktreePage {
        let worktree = RepoKey(root: client.repo.root)
        guard worktree != shownKey else { return shown }
        shown.stopWatching()
        shown.view.isHidden = true
        let existing = pages[worktree]
        let page = existing ?? addPage(client, fetchOnOpen: false)
        shownKey = worktree
        page.view.isHidden = false
        window?.makeFirstResponder(page.webView)
        startWatching(page, title: .refreshOffWorktree)
        setSubtitle()
        if window?.isKeyWindow == true { selections.focus(worktree) }
        if existing != nil { page.send(.shown) }
        readWorktrees()
        return page
    }

    /// Shows the window and starts watching the shown worktree, saying so on the window when that fails; in the background, without making it key.
    func open(background: Bool) {
        if !background {
            showWindow(nil)
        } else if NSApp.isActive, let front = NSApp.mainWindow ?? NSApp.keyWindow {
            // behind the window the user is in: the main window, as the key one may be its sheet or a panel
            window?.order(.below, relativeTo: front.windowNumber)
        } else {
            // an inactive app's window goes in front of its other windows but stays behind the active app's
            window?.orderFront(nil)
        }
        readWorktrees()
        startWatching(shown, title: .refreshOffRepository)
    }

    /// Tells every page, shown or hidden, that the repository's agent statuses changed.
    func agentStatusChanged() {
        for page in pages.values { page.send(.agentStatus) }
    }

    /// Tells every page, shown or hidden, that the modes changed, and stops the servers Heres started for them unless the tools that show them are on.
    func modeChanged() {
        let startsServers = ["startPreview", "sitePreview"].allSatisfy(tools.isActive)
        for page in pages.values {
            if !startsServers { page.stopServers() }
            page.send(.modeChanged)
        }
    }

    /// Tells every page, shown or hidden, that keeping versions was turned on or off, or that its versions or failure changed.
    func keptVersionsChanged() {
        for page in pages.values { page.send(.keptVersionsChanged) }
    }

    /// Tells every page, shown or hidden, that the notes agents kept with the repository's commits changed.
    func versionNotesChanged() {
        for page in pages.values { page.send(.versionNotes) }
    }

    /// Turns keeping versions of the repository on or off through the shown page, showing a failure in a sheet.
    @objc func toggleKeptVersions(_ sender: Any?) {
        let page = shown, on = !keeper.keeps(repository: key)
        Task {
            let reply = await page.setKeptVersions(on)
            guard case .failure(_, let message) = reply, let window else { return }
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = on ? "Heres couldn't keep versions of this folder." : "Heres couldn't stop keeping versions of this folder."
            alert.informativeText = message
            _ = await alert.beginSheetModal(for: window)
        }
    }

    /// Asks in a sheet, then turns the folder's history into a Git repository, closing this window and opening the repository's.
    @objc func startTrackingFolder(_ sender: Any?) {
        guard isHistory, let window, window.attachedSheet == nil else { return }
        let client = shown.client, tools = tools
        Task {
            let question: (message: String, detail: String, button: String)
            do throws(GitError) {
                question = AppWords.startTrackingQuestion(folder: client.repo.name, versions: try await client.versionCount(), tools)
            } catch {
                await showFailure("Heres couldn't start tracking this folder.", error, in: window)
                return
            }
            guard await ask(question, destructive: false, in: window) else { return }
            do throws(GitError) {
                let repository = try await keeper.startTracking(client)
                window.close()
                showRepository(repository)
            } catch {
                await showFailure("Heres couldn't start tracking this folder.", error, in: window)
            }
        }
    }

    /// Asks in a sheet, then deletes the folder's history and closes the window.
    @objc func stopKeepingFolder(_ sender: Any?) {
        guard isHistory, let window, window.attachedSheet == nil else { return }
        let client = shown.client, tools = tools
        Task {
            let question: (message: String, detail: String, button: String)
            do throws(GitError) {
                question = AppWords.stopHistoryQuestion(folder: client.repo.name, count: try await client.versionCount(), tools)
            } catch {
                await showFailure("Heres couldn't stop keeping versions of this folder.", error, in: window)
                return
            }
            guard await ask(question, destructive: true, in: window) else { return }
            do throws(GitError) {
                try await keeper.deleteHistory(client)
                window.close()
            } catch {
                await showFailure("Heres couldn't stop keeping versions of this folder.", error, in: window)
            }
        }
    }

    /// Gives the repository the mode a View ▸ Mode item stands for.
    @objc func chooseMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = Mode(rawValue: raw) else { return }
        do throws(GitError) {
            try modes.setRepositoryMode(mode, forRepository: key)
        } catch {
            guard let window, case .failure(_, let message) = BridgeReply(error) else { return }
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = AppWords.text(.modeFailed, tools)
            alert.informativeText = message
            alert.beginSheetModal(for: window)
        }
    }

    /// Checks the repository's mode in View ▸ Mode and Keep Versions of This Folder while it keeps them, and disables the items of tools that aren't active.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(chooseMode(_:)) {
            menuItem.state = menuItem.representedObject as? String == modes.mode(ofRepository: key).mode.rawValue ? .on : .off
            return true
        }
        if menuItem.action == #selector(toggleKeptVersions(_:)) { menuItem.state = keeper.keeps(repository: key) ? .on : .off }
        if menuItem.action == #selector(startTrackingFolder(_:)) || menuItem.action == #selector(stopKeepingFolder(_:)) { return isHistory }
        guard let action = menuItem.action, let owners = MainMenu.tools(for: action) else { return true }
        return owners.contains(where: tools.isActive)
    }

    @objc func refreshRepo(_ sender: Any?) {
        shown.send(.refresh)
    }

    @objc func focusSearch(_ sender: Any?) {
        shown.send(.focusSearch)
    }

    @objc func toggleDiffLayout(_ sender: Any?) {
        shown.send(.toggleDiffLayout)
    }

    @objc func toggleUncommitted(_ sender: Any?) {
        shown.send(.toggleUncommitted)
    }

    @objc func toggleWebsite(_ sender: Any?) {
        shown.send(.toggleWebsite)
    }

    @objc func previousNote(_ sender: Any?) {
        shown.send(.previousNote)
    }

    @objc func nextNote(_ sender: Any?) {
        shown.send(.nextNote)
    }

    @objc func fetchRemotes(_ sender: Any?) {
        shown.send(.fetch)
    }

    @objc func pullBranch(_ sender: Any?) {
        shown.send(.pull)
    }

    @objc func getLatest(_ sender: Any?) {
        shown.send(.getLatest)
    }

    @objc func switchBranch(_ sender: Any?) {
        shown.send(.switchBranch)
    }

    @objc func newBranch(_ sender: Any?) {
        shown.send(.newBranch)
    }

    @objc func cleanUp(_ sender: Any?) {
        shown.send(.cleanUp)
    }

    /// Asks the shown page to send its selection to agents.
    @objc func sendSelection(_ sender: Any?) {
        shown.send(.sendSelection)
    }

    @objc func addComment(_ sender: Any?) {
        shown.send(.addComment)
    }

    /// Asks the shown page to send its review's drafts to agents.
    @objc func sendReview(_ sender: Any?) {
        shown.send(.sendReview)
    }

    /// Asks the shown page to copy its review as a message to paste into an agent's chat.
    @objc func copyMessage(_ sender: Any?) {
        shown.send(.copyMessage)
    }

    @objc func previousComment(_ sender: Any?) {
        shown.send(.previousComment)
    }

    @objc func nextComment(_ sender: Any?) {
        shown.send(.nextComment)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        let unsent = unsentPages
        let count = unsent.reduce(0) { $0 + $1.count }
        guard count > 0 else { return true }
        guard sender.attachedSheet == nil else { return false }
        let alert = NSAlert()
        alert.messageText = "Close this window and discard \(Self.unsentPhrase(count))?"
        if unsent.count > 1 { alert.informativeText = unsent.map { "\($0.name): \(Self.unsentPhrase($0.count))" }.joined(separator: "\n") }
        alert.addButton(withTitle: "Discard and Close")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: sender) { response in
            MainActor.assumeIsolated {
                if response == .alertFirstButtonReturn { sender.close() }
            }
        }
        return false
    }

    func windowDidBecomeKey(_ notification: Notification) {
        selections.focus(shownKey)
        shown.send(.refresh)
        readWorktrees()
    }

    func windowWillClose(_ notification: Notification) {
        for page in pages.values { page.close() }
        onClose(key)
    }

    @discardableResult
    private func addPage(_ client: GitClient, fetchOnOpen: Bool) -> WorktreePage {
        let page = WorktreePage(
            client: client, selections: selections, agentStatus: agentStatus, modes: modes, keeper: keeper, pictureTaker: pictureTaker,
            runs: runs, claude: claude, fetchOnOpen: fetchOnOpen, onRefsChange: { [weak self] in self?.readWorktrees() },
            showWorktree: { [weak self] path, open in
                await self?.showWorktree(at: path, open: open) ?? .failure(code: "windowClosed", message: "The window was closed.")
            })
        page.otherWorktrees = otherWorktrees(than: page.key)
        page.view.frame = content.bounds
        page.view.autoresizingMask = [.width, .height]
        content.addSubview(page.view)
        pages[page.key] = page
        return page
    }

    // the work's merge base is read before switching, so a failure to read it leaves the window as it was
    private func showWorktree(at path: String, open: WorktreeOpen?) async -> BridgeReply {
        let unlisted = BridgeReply(GitError.invalidRequest(field: "path", reason: "isn't a worktree of this repository"))
        let worktree = RepoKey(root: path)
        do throws(GitError) {
            let listed = try await listedWorktrees()
            guard listed.contains(where: { !$0.isBare && !$0.isPrunable && RepoKey(root: $0.root) == worktree }) else { return unlisted }
            let client: GitClient
            if let page = pages[worktree] {
                client = page.client
            } else {
                let runner = GitRunner(git: try GitLocator.find(), environment: ProcessInfo.processInfo.environment)
                client = try await GitClient.open(URL(fileURLWithPath: path, isDirectory: true), runner: runner, histories: FolderHistory.folderURL)
                guard RepoKey(root: client.repo.commonDir) == key else { return unlisted }
            }
            let folder = URL(fileURLWithPath: client.repo.root, isDirectory: true)
            let target: OpenTarget?
            switch open {
            case .work: target = try OpenTarget(folder: folder, commit: nil, uncommitted: true, base: try await client.workBase(), file: nil)
            case .uncommitted: target = try OpenTarget(folder: folder, commit: nil, uncommitted: true, file: nil)
            case nil: target = nil
            }
            let page = show(client)
            if let target { page.navigate(to: target) }
            return .success([:])
        } catch {
            return BridgeReply(error)
        }
    }

    // git can't run in a removed worktree's folder, so a shown worktree that was removed leaves the list to another page's client
    private func listedWorktrees() async throws(GitError) -> [Worktree] {
        do throws(GitError) {
            return try await shown.client.worktrees()
        } catch {
            for page in pages.values where page.key != shownKey {
                if let list = try? await page.client.worktrees() { return list }
            }
            throw error
        }
    }

    private func startWatching(_ page: WorktreePage, title: AppText) {
        guard !page.startWatching(), let window else { return }
        let alert = NSAlert()
        alert.messageText = AppWords.text(title, tools)
        alert.informativeText = "FSEvents couldn't watch \(ListFormatter.localizedString(byJoining: page.watchedFolders)). Refresh with ⌘R."
        alert.beginSheetModal(for: window)
    }

    // the sheet's detail adds the comments closing the window discards
    private func ask(_ question: (message: String, detail: String, button: String), destructive: Bool, in window: NSWindow) async -> Bool {
        let unsent = unsentPages.reduce(0) { $0 + $1.count }
        let alert = NSAlert()
        alert.messageText = question.message
        alert.informativeText = question.detail + (unsent > 0 ? " This window closes and discards \(Self.unsentPhrase(unsent))." : "")
        alert.addButton(withTitle: question.button).hasDestructiveAction = destructive
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }

    private func showFailure(_ title: String, _ error: GitError, in window: NSWindow) async {
        guard case .failure(_, let message) = BridgeReply(error) else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        _ = await alert.beginSheetModal(for: window)
    }

    private func setSubtitle() {
        window?.subtitle = (shown.client.repo.root as NSString).abbreviatingWithTildeInPath
    }

    private func otherWorktrees(than page: RepoKey) -> [String] {
        worktrees.map(\.root).filter { RepoKey(root: $0) != page }
    }

    private func name(of page: WorktreePage) -> String {
        let repository = Worktree.repositoryName(worktrees, fallback: fallbackName)
        // only the main worktree's git dir is the common dir
        guard page.client.repo.gitDir != page.client.repo.commonDir else { return repository }
        return "\(repository) · \(page.client.repo.name)"
    }

    private func readWorktrees() {
        let client = shown.client
        Task {
            do throws(GitError) {
                apply(try await client.worktrees())
            } catch {
                if case .failure(_, let message) = BridgeReply(error) { NSLog("Heres couldn't list the worktrees of %@: %@", client.repo.root, message) }
            }
        }
    }

    private func apply(_ list: [Worktree]) {
        worktrees = list
        window?.title = Worktree.repositoryName(list, fallback: fallbackName)
        for page in pages.values {
            page.otherWorktrees = otherWorktrees(than: page.key)
        }
        let hidden = pages.filter { $0.key != shownKey }.mapValues(\.unsentComments)
        for key in WorktreePage.stale(hidden, listed: list) {
            guard let page = pages.removeValue(forKey: key) else { continue }
            page.close()
            page.view.removeFromSuperview()
        }
    }
}
