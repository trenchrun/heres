import AppKit
import GitCore

/// Owns one repo's window and the web UI in it.
@MainActor
final class RepoWindowController: NSWindowController, NSWindowDelegate {
    let key: RepoKey
    private let bridge: Bridge
    private let selections: SelectionStore
    private let watcher: RepoWatcher
    private let onClose: @MainActor (RepoKey) -> Void

    /// Builds the window for an opened repo, reporting its selection to `selections`; `onClose` runs once it closes.
    init(client: GitClient, selections: SelectionStore, onClose: @escaping @MainActor (RepoKey) -> Void) {
        let repo = client.repo
        let bridge = Bridge(client: client, selections: selections)
        key = RepoKey(root: repo.root)
        self.bridge = bridge
        self.selections = selections
        watcher = RepoWatcher(gitDirs: repo.gitDir == repo.commonDir ? [repo.gitDir] : [repo.gitDir, repo.commonDir]) { bridge.send(.refresh) }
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
        window.contentView = WebView.make(webRoot: Bundle.main.resourceURL!.appendingPathComponent("web", isDirectory: true), bridge: bridge)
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

    /// Shows the window and starts watching the repo's git dirs, saying so on the window when that fails; in the background, without making it key.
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
        alert.informativeText = "FSEvents couldn't watch \(watcher.gitDirs.joined(separator: " and ")). Refresh with ⌘R."
        alert.beginSheetModal(for: window)
    }

    /// Shows a commit, the file's diff when given, and lines in it when given, in the page.
    func navigate(commit: CommitHash, file: RepoPath?, lines: LineRange?) {
        bridge.queueNavigation(commit: commit, file: file, lines: lines)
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
