# Repo windows — plan summary

## Goal

One window per repository. The window shows one of its worktrees at a time, switched from the toolbar, and each worktree keeps its own view: selection, scope, range, note set and review.

## Scope

- **Windows.**
  - A window per repository, keyed by its git common dir, which the hook and `heres review` already match windows by.
  - Title: the repository's name, which is the main worktree's folder name, or a bare main entry's name without `.git`. Subtitle: the shown worktree's path. A window on the main worktree looks as it does today.
- **Pages.**
  - Each worktree a window has shown keeps a page (its own web view, bridge, git client and watcher) until the window closes. Only the shown page is visible, and only its watcher runs.
  - Returning to a page shows it as it was left. It reloads refs, log, uncommitted changes and range, as a refresh does.
  - **Closing a page:** a hidden page whose worktree is no longer listed, or is prunable, is closed unless it holds unsent comments. The window checks when it opens, when it becomes key, after a switch, and on each ref change. A kept page whose worktree is gone stays until the window closes.
  - **Alerts:**
    - Closing the window counts unsent comments across its pages, and lists the pages when more than one has some.
    - Quitting lists every page with unsent comments.
    - Each page is named `<repository> · <worktree folder>`, or the repository name alone for the main worktree.
- **Switching.** Every route that opens a folder switches its repository's window to the folder's worktree:

  | Route | Effect |
  |---|---|
  | File ▸ Open, Open Recent, the launch argument, `heres`, `heres diff`, `heres notes`, a `heres://open` link, MCP `open` and `show_notes` | Opens the repository's window on the folder's worktree, or switches the open one to it, and brings it to the front |
  | The same with `--background` (or `background`) | The same switch, without bringing the window to the front. A repository without a window opens one behind the front app, as today |
  | `heres review reply` | The replies reach the page holding the review, shown or hidden. Nothing switches |
  | The toolbar's worktree switcher | Switches the window it's in |

  Recents record the opened folder's worktree top level, as today; switcher switches aren't recorded.
- **The switcher.**
  - A popup menu at the toolbar's left edge, before the branch scope. It lists the repository's worktrees, bare and prunable ones left out, in `worktree list` order (main first).
  - Each option reads `<folder name> · <branch>`, or `<folder name> · detached`, with ` · locked` appended for a locked worktree. A `.claude/worktrees/<name>` worktree reads as `<name>`.
  - It's hidden while the repository has a single worktree.
- **Pane sizes** are shared by a window's worktrees, in a new `window` preference scope. Each page falls back to its stored per-worktree sizes. Scope and Follow HEAD stay per worktree.
- **Agent integration.** The state file's format is unchanged.
  - It holds one entry per page, its `repo` being the page's worktree top level.
  - The shown page moves to the front of the entries when the window becomes key, and on a switch while the window is key.
  - `heres selection` without `--all` keeps its rule (the most recently focused entry of the repository), which is the shown worktree of that repository's most recently focused window. `--all` lists every page.
  - `heres mcp` keeps pushing a Send to the sessions in the sending page's worktree (`Sources/heres-cli/MCPChannel.swift:42`). The hook and the waits keep taking Sends from any worktree of the repository (`Sources/heres-cli/Hook.swift:35`).
  - The help, the MCP tool descriptions and the `heres` skill's reference files say "worktree" where an entry used to be a window.
- **Nested worktrees and refresh.** Working-tree events under another worktree's folder that sits inside the watched one, such as `.claude/worktrees/<name>` in the main worktree, no longer refresh the watched worktree's uncommitted changes.
- **Names.** Code that means the working tree stops saying "worktree": the bridge event becomes `workingTree`, along with `RefreshFilter.isWorkingTreeChange` and `RepoWatcher`'s `onWorkingTreeChange`. "Worktree" then means a git worktree throughout.
- **Docs:** README (windows per repository, switching, the switcher, shared pane sizes, the CLI and MCP wording) and `CLAUDE.md` (Architecture, the `heres selection` command).

## Out of scope

- A menu command or shortcut to switch worktrees, and opening a worktree from its label in the graph.
- Creating, removing, locking or pruning worktrees: Heres stays read-only.
- The worktree overview, agent statuses, and routing Sends to the session in their worktree: `worktree-overview` and `agent-status`.
- A worktree in a window or tab of its own.
- Marking worktrees whose hidden page a background open updated.
- Closing hidden pages of live worktrees to save memory.
- Switching automatically away from a shown worktree that was removed: its page shows git's error, and the switcher still works.
- Showing one page's diff layout toggle in the other pages before they reload. The layout is a global preference read when a page starts, as with several windows today.
- Other worktrees' uncommitted changes.

## Approach

1. **A page per worktree.** The page keeps its whole state in one module-level `state` object (`web/js/main.js:120`), and its views keep DOM state of their own. A web view per worktree keeps each view intact without refactoring the page. The window's content view holds every page's web view, sized with the window, so a switch doesn't relayout the page. A hidden web view keeps running and receives replies.
2. **The worktree list in Swift.** The app needs it itself: for the watcher's exclusions, the window title, checking a switch's target, and closing pages of removed worktrees. So GitCore parses `worktree list --porcelain -z` into `Worktree` values (top level, bare, prunable), under the parsing rule's exception for repo info the app needs. The page keeps `parseWorktrees` for its labels and the switcher. The command is the one the `refs` request already runs.
3. **Findings** from a scratch repo with git 2.39.5:
   - `worktree list` prints the main worktree first, then linked worktrees sorted by path.
   - A worktree nested in the main one shows in the main worktree's `status` as one untracked folder, and edits inside it don't change that output. So ignoring events under nested worktrees loses nothing.
   - A worktree whose folder was deleted is listed as `prunable`.
4. **Bridge.**
   - Request `showWorktree { path }`: the page asks its window to show another listed worktree.
   - `prefs` and `setPrefs` gain the `window` scope.
   - Event `shown`: a page made visible again re-reads its pane sizes and reloads.
   - The `worktree` event is renamed `workingTree`.
5. **Routing.** `AppDelegate` finds the window by `RepoKey(root: commonDir)`. The window makes the client's worktree the shown one, reusing its page or adding one. Navigation, notes and replies go to that page's bridge, as they go to the window's today.

## Dependencies

None new. Swift 6.1.2 (tools 6.0, Swift 6 language mode), Node 24, macOS 14, git ≥ 2.36 at runtime: all unchanged.

## Open questions and defaults

- **Memory.** Each page is a web view, and WebKit typically runs each in its own web content process, tens of MB each. Default: keep every live worktree's page. Step 2's launch check counts the processes. If several pages weigh too much, closing idle hidden pages becomes a follow-up.
- **A shown worktree that's removed** shows git's error, and the user switches away. Switching away closes its page under the closing rule. An automatic switch to the main worktree would hide what happened, and fails when the main worktree is bare.
- **A removed worktree's page with unsent comments** stays until the window closes, and the close and quit alerts count it. It can't be shown again, since the switcher no longer lists it. It isn't closed outright because that would lose the comments silently.
- **Window frames** are saved under the repository key (`repo <common dir>`). Frames saved under a top level are not carried over, so each window opens centred once.
- **The switcher's label format** (`<folder> · <branch>`) is reviewed in mock mode. A change there changes only `worktreeOptions`' labels.
- **Hidden pages don't refresh.** Their watchers stop, and showing them reloads. A review card in a hidden page follows its lines only once the page is shown.

## Risk and rollback

- **Blast radius:**
  - window management (`AppDelegate`, `RepoWindowController`) and every route that opens Heres;
  - the state file's entries (format unchanged, one per page);
  - the page's preferences (a new `window` scope);
  - the watcher's working-tree filter, the bridge event names, the CLI help and the MCP tool descriptions.
- **Read-only guarantee:** the only git commands added are `worktree list` (a read already in the `refs` request) and `rev-parse` from `GitClient.open` in a listed worktree that a switch names. Both run under the existing read environment.
- **What could break:**
  - **Memory** grows with the worktrees a window has shown (Open questions).
  - **Background opens now switch the window**, so a window the user is looking at can change worktree under them. A background open already replaces what a window shows today.
  - **Agents reading `heres selection --all`** see one entry per page instead of per window, in the same format.
  - **Stored preferences:** old per-worktree pane sizes are read as a fallback, and scope and Follow HEAD keep their keys. Window frames reset once.
- **Rollback:** revert the steps' commits. The `prefs.window.*` defaults become unused, and there's nothing to migrate.

## Step index

Expected size: about 1,300 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | The worktree list in GitCore, nested worktrees out of the working-tree refresh, the repository's name as the window title, and the working-tree names | — | `swift test` (the list's parsing and rejections, `repositoryName`, `worktrees()` on a temporary repo, the filter's nested exclusion); `node --test` |
| 2 | One window per repository: worktree pages, switching from every route, replies to hidden pages, closing pages of removed worktrees, per-page alerts, and the agent-facing wording | 1 | `swift test` (the closing rule, the CLI help); launch, asked first, on a scratch repo with nested and sibling worktrees |
| 3 | The worktree switcher, `showWorktree`, pane sizes shared by the window, and the `shown` event | 2 | `node --test` (switcher options, mock requests); `swift test` (`showWorktree` and `window` decoding); mock-mode review in Safari; launch, asked first |
