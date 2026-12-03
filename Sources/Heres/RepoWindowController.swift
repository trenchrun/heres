import AppKit
import GitCore

/// Owns one repo's window and the web UI in it.
@MainActor
final class RepoWindowController: NSWindowController, NSWindowDelegate {
    let key: RepoKey
    let name: String
    private let bridge: Bridge
    private let selections: SelectionStore
    private let watcher: RepoWatcher
    private let onClose: @MainActor (RepoKey) -> Void

    /// Builds the window for an opened repo, reporting its selection to `selections`; `onClose` runs once it closes.
    init(client: GitClient, selections: SelectionStore, onClose: @escaping @MainActor (RepoKey) -> Void) {
        let repo = client.repo
        let bridge = Bridge(client: client, selections: selections)
        key = RepoKey(root: repo.root)
        name = repo.name
        self.bridge = bridge
        self.selections = selections
        watcher = RepoWatcher(
            root: repo.root, gitDirs: repo.gitDir == repo.commonDir ? [repo.gitDir] : [repo.gitDir, repo.commonDir],
            onRefsChange: { bridge.send(.refresh) }, onWorktreeChange: { bridge.send(.worktree) })
        self.onClose = onClose

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = repo.name
        window.subtitle = (repo.root as NSString).abbreviatingWithTildeInPath
        window.isReleasedWhenClosed = false
        let webView = WebView.make(webRoot: Bundle.main.resourceURL!.appendingPathComponent("web", isDirectory: true), page: "index.html", handler: bridge)
        bridge.webView = webView
        window.contentView = webView
        super.init(window: window)
        shouldCascadeWindows = false
        window.delegate = self
        // set on the controller: init(window:) clears an autosave name set on the window
        let autosaveName = "repo \(key.path)"
        if !window.setFrameUsingName(autosaveName) { window.center() }
        windowFrameAutosaveName = autosaveName
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("RepoWindowController is created in code")
    }

    /// The page's count of unsent comments: drafts, and a new comment's editor holding text.
    var unsentComments: Int {
        bridge.unsentComments
    }

    /// "1 unsent comment" or "<count> unsent comments".
    static func unsentPhrase(_ count: Int) -> String {
        count == 1 ? "1 unsent comment" : "\(count) unsent comments"
    }

    /// Shows the window and starts watching the repo, saying so on the window when that fails; in the background, without making it key.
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
        guard !watcher.start(), let window else { return }
        let alert = NSAlert()
        alert.messageText = "Automatic refresh is off for this repository."
        alert.informativeText = "FSEvents couldn't watch \(ListFormatter.localizedString(byJoining: [watcher.root] + watcher.gitDirs)). Refresh with ⌘R."
        alert.beginSheetModal(for: window)
    }

    /// Shows a target's commit or uncommitted changes in the page, with the file's diff and lines in it when given.
    func navigate(to target: OpenTarget) {
        bridge.queueNavigation(target)
    }

    /// Shows a note set in the page, on its first note, replacing the set it shows.
    func showNotes(_ set: NoteSet) {
        bridge.queueNotes(set)
    }

    /// Hands an agent's replies to the page, without showing the window.
    func showReplies(_ replies: ReviewReplies) {
        bridge.queueReplies(replies)
    }

    @objc func refreshRepo(_ sender: Any?) {
        bridge.send(.refresh)
    }

    @objc func focusSearch(_ sender: Any?) {
        bridge.send(.focusSearch)
    }

    @objc func toggleDiffLayout(_ sender: Any?) {
        bridge.send(.toggleDiffLayout)
    }

    @objc func toggleUncommitted(_ sender: Any?) {
        bridge.send(.toggleUncommitted)
    }

    @objc func previousNote(_ sender: Any?) {
        bridge.send(.previousNote)
    }

    @objc func nextNote(_ sender: Any?) {
        bridge.send(.nextNote)
    }

    @objc func fetchRemotes(_ sender: Any?) {
        bridge.send(.fetch)
    }

    @objc func pullBranch(_ sender: Any?) {
        bridge.send(.pull)
    }

    /// Asks the page to send its selection to agents.
    @objc func sendSelection(_ sender: Any?) {
        bridge.send(.sendSelection)
    }

    @objc func addComment(_ sender: Any?) {
        bridge.send(.addComment)
    }

    /// Asks the page to send its review's drafts to agents.
    @objc func sendReview(_ sender: Any?) {
        bridge.send(.sendReview)
    }

    @objc func previousComment(_ sender: Any?) {
        bridge.send(.previousComment)
    }

    @objc func nextComment(_ sender: Any?) {
        bridge.send(.nextComment)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        let count = bridge.unsentComments
        guard count > 0 else { return true }
        guard sender.attachedSheet == nil else { return false }
        let alert = NSAlert()
        alert.messageText = "Close this window and discard \(Self.unsentPhrase(count))?"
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
        selections.focus(key)
        bridge.send(.refresh)
    }

    func windowWillClose(_ notification: Notification) {
        watcher.stop()
        bridge.close()
        selections.remove(key)
        onClose(key)
    }
}
