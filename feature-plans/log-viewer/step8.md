# Step 8 — App integration

## Goal

gitview behaves like a Mac app: repos open from the menu, recents, Finder, the Dock and the terminal, one window per repo; it refreshes when refs change, and remembers window frames.

## Files affected

- `Sources/GitCore/RefreshFilter.swift` — decides whether a file event should refresh.
- `Sources/GitCore/RepoKey.swift` — the key that identifies a repo across paths.
- `Sources/gitview/AppDelegate.swift` — the open flow, `application(_:open:)`, reopen, the launch argument.
- `Sources/gitview/MainMenu.swift` — the main menu.
- `Sources/gitview/RepoWindowController.swift` — one repo's window: title, frame autosave, focus refresh, watcher.
- `Sources/gitview/RepoWatcher.swift` — the FSEvents stream for a repo's git dirs.
- `resources/Info.plist` — a folder document type.
- `bin/gitview` — the terminal launcher.
- `scripts/install.sh` — links the launcher.
- `Tests/GitCoreTests/RefreshFilterTests.swift`, `RepoKeyTests.swift` — tests.

## Change surface

**Pure helpers**
```swift
public enum RefreshFilter {
    public static func shouldRefresh(eventPath: String, gitDirs: [String]) -> Bool
}
public struct RepoKey: Sendable, Hashable { public init(root: String) }  // symlinks resolved, standardized, no trailing slash

if RefreshFilter.shouldRefresh(eventPath: path, gitDirs: [info.gitDir, info.commonDir]) { scheduleRefresh() }
```
`shouldRefresh` is true for a path inside one of the git dirs whose relative path is `HEAD`, `packed-refs`, `FETCH_HEAD`, or under `refs/`, and false for names ending in `.lock` and everything else (`objects/`, `logs/`, `index`, `lfs/`, paths outside the dirs).

**Opening.** One flow for every route (menu, recents, Finder's Open With, a folder dropped on the Dock icon, `open -a gitview <dir>`, a path as the first launch argument):
1. `GitClient.open` on the folder.
2. On `notARepository`, `bareRepository` or `gitNotFound`, an alert names the folder and the reason.
3. If a window for the same `RepoKey` exists, focus it; otherwise create one.
4. Note the root as a recent document (`NSDocumentController.noteNewRecentDocumentURL`).
- Launching with nothing to open, or clicking the Dock icon with no windows open, shows the Open panel (folders only, one at a time). Cancelling leaves the app running with no window. Closing the last window doesn't quit.

**Info.plist.** `CFBundleDocumentTypes` with one viewer-role type for `public.folder`, so Open Recent keeps folders and Finder offers Open With.

**Window.** Title: the repo name; subtitle: its root with the home folder shown as `~`. Frame autosave name per `RepoKey`. Sends the page a `refresh` event when it becomes key, when ⌘R is chosen, and 300 ms after the last relevant file event.

**Watcher.** One FSEvents stream per window over the git dir and the common dir (one path when they're equal), with file-level events, stopped when the window closes. Events pass through `RefreshFilter`, then a 300 ms debounce.

**Main menu**
- gitview: About, Hide, Hide Others, Show All, Quit.
- File: Open… (⌘O), Open Recent (with Clear Menu), Close (⌘W).
- Edit: Copy (⌘C), Select All (⌘A), Find… (⌘F → `focusSearch` command).
- View: Refresh (⌘R), Toggle Side-by-Side Diff (⌘D → `toggleDiffLayout` command), Enter Full Screen.
- Window: Minimize (⌘M), Zoom, Bring All to Front.

**bin/gitview** `[path]`: resolves the path (default: the current folder) to an absolute directory, fails with a message when it isn't one, and runs `open -a gitview <path>`. A missing app reports `open`'s error.

**install.sh** additionally links `bin/gitview` into `~/.local/bin` (creating it if needed), replacing an existing link.

## Verification

- `swift test --filter RefreshFilterTests`: true for `refs/heads/main`, `refs/remotes/origin/main`, `packed-refs`, `HEAD` and `FETCH_HEAD` in either dir; false for `refs/heads/main.lock`, `objects/ab/cdef`, `logs/HEAD`, `index`, `lfs/objects/x`, and a path outside both dirs.
- `swift test --filter RepoKeyTests`: a symlinked path, a trailing slash and a `..` segment give the same key as the plain path.
- `scripts/build.sh debug` with no warnings.
- Ask before launching, then check by hand on the installed app (`scripts/install.sh`):
  - ⌘O on ebbfall opens it; ⌘O on it again focuses the same window; a subfolder of ebbfall focuses it too;
  - a plain folder shows the "not a repository" alert;
  - Open Recent lists ebbfall; `gitview ~/Projects/ebbfall` and a folder dropped on the Dock icon open it;
  - refresh on a scratch repo in the scratchpad (never on ebbfall): a commit made in a terminal appears within a second, with the selection kept;
  - ⌘F, ⌘R and ⌘D reach the page; the window frame is restored after reopening.
