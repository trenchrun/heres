import GitCore
import WebKit

/// One worktree's page in a repository's window: its git client, bridge, web view, website preview, site servers and watcher.
@MainActor
final class WorktreePage {
    /// The worktree's top level.
    let key: RepoKey
    let client: GitClient
    let webView: WKWebView
    /// The page's view: the web view, which fills it, with the website preview over it.
    let view: NSView
    private let bridge: Bridge
    private let preview: SitePreview
    private let servers: ServerFinder
    private let watcher: RepoWatcher
    private let selections: SelectionStore

    /// Builds and loads an opened worktree's page, which fetches once loaded when `fetchOnOpen`; `onRefsChange` runs on each ref change and after a removal.
    init(
        client: GitClient, selections: SelectionStore, agentStatus: AgentStatusStore, modes: ModeStore, keeper: VersionKeeper, pictureTaker: SitePictureTaker,
        runs: ServerRuns, claude: ClaudeCommand, fetchOnOpen: Bool, onRefsChange: @escaping @MainActor () -> Void,
        showWorktree: @escaping @MainActor (String, WorktreeOpen?) async -> BridgeReply
    ) {
        let repo = client.repo
        let bridge = Bridge(
            client: client, selections: selections, agentStatus: agentStatus, modes: modes, keeper: keeper, pictureTaker: pictureTaker,
            runs: runs, claude: claude, fetchOnOpen: fetchOnOpen, showWorktree: showWorktree, readWorktrees: onRefsChange
        )
        key = RepoKey(root: repo.root)
        self.client = client
        self.bridge = bridge
        self.selections = selections
        webView = WebView.make(webRoot: Bundle.main.resourceURL!.appendingPathComponent("web", isDirectory: true), page: "index.html", handler: bridge)
        bridge.webView = webView
        preview = SitePreview(
            client: client, pictures: PictureSchemeHandler(client: client, folder: SitePictures.folder(besides: SelectionSnapshot.fileURL)), page: webView,
            onEvent: { [weak bridge] event in bridge?.send(.preview(event)) },
            onMark: { [weak bridge] side, message in bridge?.send(.previewMark(side, message)) }
        )
        bridge.preview = preview
        view = NSView()
        for subview in [webView, preview.view] {
            subview.frame = view.bounds
            subview.autoresizingMask = [.width, .height]
            view.addSubview(subview)
        }
        let watcher = RepoWatcher(
            root: repo.root, gitDirs: repo.gitDir == repo.commonDir ? [repo.gitDir] : [repo.gitDir, repo.commonDir],
            onRefsChange: { [weak bridge] in
                bridge?.send(.refresh)
                onRefsChange()
            },
            onWorkingTreeChange: { [weak bridge] in bridge?.filesChanged() })
        self.watcher = watcher
        servers = ServerFinder(client: client, runs: runs) { [weak watcher] in watcher?.otherWorktrees ?? [] }
        bridge.servers = servers
    }

    /// The page's count of unsent comments: drafts, and a new comment's editor holding text.
    var unsentComments: Int {
        bridge.unsentComments
    }

    /// The other worktrees' top levels, whose events inside this worktree the watcher ignores.
    var otherWorktrees: [String] {
        get { watcher.otherWorktrees }
        set { watcher.otherWorktrees = newValue }
    }

    /// The folders the watcher watches: the top level and the git dirs.
    var watchedFolders: [String] {
        [watcher.root] + watcher.gitDirs
    }

    func send(_ event: Bridge.Event) {
        bridge.send(event)
    }

    /// Turns keeping versions of the repository on or off as the page's `setKeptVersions` does, sheet included.
    func setKeptVersions(_ on: Bool) async -> BridgeReply {
        await bridge.setKeptVersions(on)
    }

    /// Stops the servers Heres started in the worktree.
    func stopServers() {
        bridge.stopServers()
    }

    /// Shows a target's commit or uncommitted changes in the page, with the file's diff and lines in it when given.
    func navigate(to target: OpenTarget) {
        bridge.queueNavigation(target)
    }

    /// Shows a note set in the page, on its first note, replacing the set it shows.
    func showNotes(_ set: NoteSet) {
        bridge.queueNotes(set)
    }

    /// Hands an agent's replies to the page, shown or hidden.
    func showReplies(_ replies: ReviewReplies) {
        bridge.queueReplies(replies)
    }

    /// Starts watching the worktree; false when FSEvents refuses.
    func startWatching() -> Bool {
        watcher.start()
    }

    func stopWatching() {
        watcher.stop()
    }

    /// Stops watching, storing the page's reports, its preview's pages and its servers, and drops its entry from the state file.
    func close() {
        watcher.stop()
        bridge.close()
        preview.close()
        selections.remove(key)
    }

    /// The hidden pages to close after a worktree list read: worktrees not listed or prunable, unless their page has unsent comments.
    static func stale(_ hidden: [RepoKey: Int], listed worktrees: [Worktree]) -> Set<RepoKey> {
        let live = Set(worktrees.filter { !$0.isPrunable }.map { RepoKey(root: $0.root) })
        return Set(hidden.filter { key, unsent in unsent == 0 && !live.contains(key) }.keys)
    }
}
