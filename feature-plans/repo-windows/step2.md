# Step 2 — One window per repository

## Goal

Windows are keyed by repository. A window keeps a page for each worktree it has shown and shows one at a time, and every route that opens a folder switches the window to that folder's worktree. Replies reach hidden pages, pages of removed worktrees close, and the close and quit alerts count every page. The CLI help, the MCP tool descriptions, the `heres` skill, the README and `CLAUDE.md` describe one entry per worktree.

## Files affected

- `Sources/Heres/WorktreePage.swift` (new): one worktree's client, bridge, web view and watcher, moved out of the window controller, plus the closing rule.
- `Sources/Heres/RepoWindowController.swift`: one repository's window, holding its pages, switching, title, worktree list reads, alerts and menu forwarding.
- `Sources/Heres/AppDelegate.swift`: windows by repository; opens route to the window's page; replies go to any page; the quit alert lists pages.
- `Tests/AppTests/WorktreePageTests.swift` (new): the closing rule.
- `Sources/heres-cli/CLI.swift`: the `heres selection` and `heres review` help.
- `Sources/heres-cli/MCPTools.swift`: the `read_selection` and `read_reviews` descriptions, and `read_selection`'s `all`.
- `Tests/CLITests/CLITests.swift`: the help assertion.
- `skills/heres/selection.md`, `skills/heres/reviews.md`, `skills/heres/opening.md`: entries per worktree, and an open switching the window.
- `README.md`, `CLAUDE.md`.

## Change surface

### Pages

```swift
/// One worktree's page in a repository's window: its git client, bridge, web view and watcher.
@MainActor
final class WorktreePage {
    /// The worktree's top level.
    let key: RepoKey
    let client: GitClient
    let webView: WKWebView
    /// Builds and loads the page for an opened worktree; `onRefsChange` runs after the page's own refresh for each ref change it sees.
    init(client: GitClient, selections: SelectionStore, onRefsChange: @escaping @MainActor () -> Void)
    var unsentComments: Int { get }
    /// The other worktrees' top levels, whose events inside this worktree the watcher ignores.
    var otherWorktrees: [String] { get set }
    func send(_ event: Bridge.Event)
    func navigate(to target: OpenTarget)
    func showNotes(_ set: NoteSet)
    func showReplies(_ replies: ReviewReplies)
    /// Starts watching the worktree; false when FSEvents refuses.
    func startWatching() -> Bool
    func stopWatching()
    /// Stops watching and storing the page's reports, and drops its entry from the state file.
    func close()
    /// The hidden pages to close after a worktree list read: worktrees not listed or prunable, unless their page has unsent comments.
    static func stale(_ hidden: [RepoKey: Int], listed worktrees: [Worktree]) -> Set<RepoKey>
}
```

- The bridge, the web view and the watcher, with their wiring, move here unchanged from `RepoWindowController.init`.
- **`stale`:**
  - `hidden` maps each hidden page's key to its unsent comment count.
  - A listed worktree matches a key when `RepoKey(root: worktree.root) == key`.

### The window

```swift
/// Owns one repository's window: a page per worktree it has shown, one shown at a time.
@MainActor
final class RepoWindowController: NSWindowController, NSWindowDelegate {
    /// The repository: its common dir as a key.
    let key: RepoKey
    /// Builds the window showing the client's worktree; `onClose` runs once it closes.
    init(client: GitClient, selections: SelectionStore, onClose: @escaping @MainActor (RepoKey) -> Void)
    /// Makes the client's worktree the shown one, reusing its page or adding one, and returns the page; doesn't order the window.
    func show(_ client: GitClient) -> WorktreePage
    /// The page of a worktree the window holds, shown or hidden.
    func page(for worktree: RepoKey) -> WorktreePage?
    /// The pages with unsent comments, by name, for the quit alert.
    var unsentPages: [(name: String, count: Int)] { get }
    func open(background: Bool)
}
```

- `key` is `RepoKey(root: client.repo.commonDir)`.
- **Content view:** a plain view holding every page's web view, each sized with it. Only the shown one is visible.
- **Frame autosave name:** `repo <key.path>`.
- **Title:** `Worktree.repositoryName` of the latest list, falling back to the first client's `repo.name`.
- **Subtitle:** the shown page's top level, abbreviated with a tilde.
- **Page names:** the repository name for the page of the list's first (main) worktree, and `<repository> · <folder name>` for the others.
- `open(background:)` orders the window as today and starts the first page's watcher. When FSEvents refuses, it shows the alert sheet as today.

**Switching**, in this order:
1. If the worktree is the shown one, nothing changes.
2. Stop the shown page's watcher, and hide its web view.
3. Show the worktree's web view and make it the window's first responder. When the window has no page for it, add one first. The new page loads, and a target queued before it loads is taken when it starts, as today.
4. Start its watcher. When FSEvents refuses, a sheet says automatic refresh is off for this worktree.
5. Set the subtitle. When the window is key, move the page to the front of the state file (`selections.focus`).
6. Send a page that already existed `.refresh`.
7. Read the worktree list.

**Worktree list reads** go through the shown page's client. They happen when the window opens, on each ref change the shown page sees, when the window becomes key, and after a switch. After a read:
- each page's `otherWorktrees` becomes the listed top levels except its own;
- the title updates;
- the pages `stale` names are closed and their web views removed.

A failed read keeps the previous list and is logged with `NSLog`.

**Window events:**
- **Becoming key:** move the shown page to the front of the state file, send it `.refresh`, and read the list.
- **Should close:**
  - The message is `Close this window and discard <n> unsent comment(s)?`, with `<n>` summed over the pages.
  - When more than one page has unsent comments, the informative text lists each as `<name>: <count phrase>`.
- **Will close:** close every page, then `onClose(key)`.
- **Menu actions** (refresh, find, toggles, notes, comments, Send, Fetch, Pull) send their events to the shown page.

### Routes (`AppDelegate`)

- `windows` is keyed by the repository key.
- **`show(_ client:background:) -> WorktreePage`:**
  - When the repository's window exists, it calls `show(client)`, and `showWindow` unless background.
  - Otherwise it builds the window and opens it as today.
  - It activates the app unless background, and records `client.repo.root` in Recents, as today.
- **Navigation and note sets** go to the returned page.
- **Replies:** `showReplies(_:in:)` looks for the page of `RepoKey(root: folder.path)` in every window. Without one, it shows today's "The review's window is closed." alert.
- **`applicationShouldTerminate`** lists every window's `unsentPages`, sorted by name.

```swift
let page = show(try await GitClient.open(target.folder, runner: runner), background: target.background)
page.navigate(to: target)
```

### What agents see

Nothing in the state file's format or the CLI's and MCP server's output changes. Each page writes its own entry, as each window does today. The wording follows:
- **CLI help:**
  - `heres selection`: `--all prints every worktree open in a window, the most recently shown first.`
  - `heres review`: `each worktree's sent comments still without a reply, the most recently shown first`.
- **MCP descriptions:**
  - `read_selection`: `all lists every worktree open in a window, the most recently shown first`, and `Each entry has repo, its worktree's top level`.
  - Its `all` property: `true lists every worktree open in a window, the most recently shown first.`
  - `read_reviews`: `each worktree's review, the most recently shown first`.
- **Skill:**
  - `selection.md`: `--all` lists every worktree open in a window, the most recently shown first, and each entry's `repo` is its worktree's top level.
  - `reviews.md`: the reviews of the repo's worktrees, and `repo` is its worktree's top level.
  - `opening.md`: an open also switches the repository's window to the worktree it runs in.
- **README:**
  - one window per repository, and which routes switch it (the summary's table);
  - `--background` switches a window that shows another worktree, without bringing it to the front;
  - the `heres selection` and `heres review` wording above, and the MCP table's `read_selection` row.
- **`CLAUDE.md`:**
  - Architecture: `Sources/Heres` has one window per repository, with a page per worktree it has shown.
  - Commands: `heres selection --all` prints every worktree open in a window.

The text stays within `AgentCosts`' caps, which `MCPToolsTests` and `SkillTests` check.

## Verification

Tests first, per the `tdd` skill. `swift test` and `node --test 'web/test/**/*.test.js'` pass.

**`WorktreePageTests` (new), `stale`:**
- A hidden page of a listed, live worktree is kept.
- One whose worktree isn't listed is closed.
- One listed as prunable is closed.
- One not listed, with unsent comments, is kept.

**`CLITests`:** `theUsageAndHelpDescribeSelection` expects the new `--all` sentence.

**Launch, asked first,** of the built app on a scratch repo with a main worktree, a nested `.claude/worktrees/a` and a sibling worktree `side`:
- **Windows:**
  - `heres` in the main worktree, then `heres diff` in `a`, use one window.
  - The title stays the repository's name, and the subtitle becomes `a`'s path.
- **Background:** with the terminal in front, `heres --background` in `side` switches the window without bringing it forward.
- **Pages keep their state:**
  - Drafts written in `a` are still there after `heres` in the main worktree and `heres diff` in `a` again.
  - So are a range and a note set.
- **The state file:**
  - A Send from `a` makes `heres selection` in the main worktree print `a`'s entry.
  - `heres selection --all` lists one entry per page.
- **Replies:** `heres review reply` to a review in `a`, while the main worktree is shown, appears once `a` is shown again.
- **Alerts:**
  - Quitting with drafts in hidden `a` lists `<repository> · a`.
  - Closing the window counts the drafts of every page.
- **Removed worktrees:** after `git worktree remove side` while it's hidden, its page closes and its entry leaves the state file.
- **Refresh:** editing a file in `a` while the main worktree is shown doesn't refresh its uncommitted changes.
- **Memory:** Activity Monitor shows one web content process per page. Record the count and memory in the step's report.

## Tests retired or changed

`theUsageAndHelpDescribeSelection` checks the new `--all` sentence, since the help now describes entries per worktree. None are retired.

## Left out

The switcher, `showWorktree`, shared pane sizes and the `shown` event: step 3. Until then, a window switches only through the routes above.
