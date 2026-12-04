# Step 3 — The worktree switcher and shared pane sizes

## Goal

The toolbar gains a worktree switcher, which asks the window to show another worktree with `showWorktree`. Pane sizes are shared by a window's worktrees, and a page shown again re-reads them on the `shown` event.

## Files affected

- `web/js/labels.js`: `worktreeOptions`.
- `web/test/labels.test.js`.
- `web/index.html`: the switcher, before `#scope`.
- `web/css/app.css`: the switcher.
- `web/js/main.js`: the switcher and `showWorktree`; pane sizes from the `window` scope; the `shown` event.
- `web/js/bridge.js`: the mock `showWorktree` and `?worktreeError`; the mock prefs' `window` scope.
- `web/test/bridge.test.js`.
- `Sources/GitCore/BridgeRequest.swift`: `showWorktree`, and `setPrefs`' `window`.
- `Tests/GitCoreTests/BridgeRequestTests.swift`.
- `Sources/Heres/Bridge.swift`: the `window` scope, the `shown` event, and handing `showWorktree` to its window.
- `Sources/Heres/WorktreePage.swift`: passes the window's handler to its bridge.
- `Sources/Heres/RepoWindowController.swift`: answers `showWorktree`, and sends `shown` in place of `refresh` on a switch.
- `README.md`.

## Change surface

### Switcher options

```js
/** @typedef {{ path: string, label: string, current: boolean }} WorktreeOption */
/** The worktree switcher's options: worktrees except bare and prunable ones, in list order; `hidden` with fewer than two. */
export function worktreeOptions(worktrees, root) // labels.js → { hidden: boolean, options: WorktreeOption[] }
```

- **Label:**
  - It starts with the path's last component (`folderName`). A branch adds ` · <branch>` with `refs/heads/` dropped, and a detached HEAD adds ` · detached`.
  - A locked worktree, `locked` not null, adds ` · locked`.
  - An unborn HEAD shows its branch.
- `current` is `path === root`.

```js
const { hidden, options } = worktreeOptions(parseWorktrees(refsReply), state.root);
```

### The switcher view

- `#worktree` is a `<select>` labelled "Worktree", first in the toolbar.
- **Hidden** when `hidden` is true.
- **Shown:** the options in order, with the page's own worktree selected. The tooltip is the page's own path.
- **Choosing another worktree** requests `showWorktree { path }`, and the menu goes back to the page's own worktree straight away. The window then shows the other worktree's page, so this one is hidden with its own worktree selected.
- **On failure** the notice reads `The worktree couldn't be shown: <message>`.
- **Updates:** the options change with each history load whose refs reply has new `worktrees`.
- **A failed load** keeps the last options, so a page whose worktree was removed can still switch away.

### `showWorktree`

| Request | Params | Reply |
|---|---|---|
| `showWorktree` | `{ path }`: an absolute folder path | `{}` once the window shows that worktree; a failure otherwise |

```swift
case showWorktree(path: String)
```

- **Decoding:** `path` must be a string that is absolute and has no NUL. Otherwise it's `invalidRequest` naming `path`.
- The page's `Bridge` hands the path to a `@MainActor (String) async -> BridgeReply` handler, which `WorktreePage` passes on from its window.
- **The window's answer:**
  1. Read the worktree list from the shown page's client.
  2. The path must be the top level of a listed worktree that isn't bare or prunable, compared as `RepoKey`. Otherwise the reply is `invalidRequest`, field `path`, reason `isn't a worktree of this repository`.
  3. Take the worktree's page if the window has one. Otherwise open a `GitClient` at the path:
     - its common dir must give the window's key, or the reply is the same failure;
     - an error from `GitClient.open` is replied as that `GitError`.
  4. Switch as step 2 does, and reply `{}`.

```js
await bridge.request('showWorktree', { path: option.path });
```

### Pane sizes

```swift
case setPrefs(global: [String: JSONValue]?, window: [String: JSONValue]?, repo: [String: JSONValue]?)
```

- **`prefs`** replies `{ global, window, repo }`.
- **`setPrefs`** takes optional `global`, `window` and `repo`, each merged by top-level key as today. The 64 KB cap covers the whole params.
- **Storage:** `window` is stored in `UserDefaults` under `prefs.window.<the repository key's path>`, as JSON data like the others. The `Bridge` derives the key from `RepoKey(root: client.repo.commonDir)`, so every page of a repository shares it.
- **The page:**
  - It takes pane sizes from `window.splits`, or else `repo.splits`, the sizes stored per worktree before.
  - Dragging a divider saves to `window` only.
  - Scope and Follow HEAD stay in `repo`.
- **Older values:** per-worktree `splits` stay stored, and are only read as the fallback.

### The `shown` event

- **Swift** sends `{ type: 'shown' }` to an existing page that becomes the shown one. It replaces step 2's `.refresh` on a switch.
- **The page** re-reads `prefs` and applies the pane sizes, then reloads as on `refresh`.
- **A failed prefs read** sets the notice `The pane sizes couldn't be read: <message>`, and the page still reloads.

### Mock mode

- `showWorktree` replies `{}`, and the page stays.
- With `?worktreeError`, it fails with `{ code: 'invalidRequest', message: "Invalid path: isn't a worktree of this repository." }`.
- Mock prefs hold `{ global, window, repo }` and merge `window`. Prefs in `sessionStorage` from before this step lack `window`, which reads as `{}`.

### README

- The worktree switcher, before the branch scope.
- Pane sizes shared by a window's worktrees.

## Verification

Tests first, per the `tdd` skill. `swift test` and `node --test 'web/test/**/*.test.js'` pass.

**`labels.test.js`, `worktreeOptions`:**
- On the scripted refs reply, with root `/fixtures/scripted`:
  - the options are `scripted · main` (current), `agent-detached · detached`, `x · x · locked` and `y · y`;
  - `stale` is left out, and the switcher isn't hidden.
- With root `/fixtures/y`, `y · y` is current.
- A bare main entry with one linked worktree gives one option, hidden.
- A single worktree is hidden.
- An unborn HEAD on branch `fresh` reads `<folder> · fresh`.

**`BridgeRequestTests`:**
- `showWorktree` decodes an absolute path.
- It rejects, each naming `path`: a missing path, a number, `relative/path`, and a path containing NUL.
- `setPrefs` decodes `window`.

**`bridge.test.js`:**
- The mock `showWorktree` replies `{}`.
- With `?worktreeError`, it fails with the message above.
- The mock's `setPrefs` merges `window`, and `prefs` returns it.

**Mock-mode review in Safari** (`scripts/dev.sh`, `?mock`):
- The switcher sits at the toolbar's left with the four options above. `scripted · main` is selected, with the tooltip `/fixtures/scripted`.
- Choosing `y · y` returns the menu to `scripted · main`.
- With `?mock&worktreeError`, choosing `y · y` shows the notice.
- Dragging a pane divider and reloading keeps the sizes.

**Launch, asked first,** of the built app on the scratch repo from step 2 (main, `.claude/worktrees/a`, `side`):
- **The switcher:** it lists the three worktrees, and switching shows each page as it was left.
- **Pane sizes:**
  - Resizing panes in one worktree and switching shows the same sizes.
  - `side`, visited for the first time, opens with the window's sizes.
- **A single-worktree repository** shows no switcher.
- **A removed shown worktree:** after `git worktree remove` of the shown worktree, the page shows git's error. The switcher still switches away, and the removed worktree's page closes.

## Tests retired or changed

These change because `setPrefs` gains `window`; their inputs and the behaviour they check are unchanged. None are retired.
- `BridgeRequestTests`: `setPrefsDecodesItsObjects`, `setPrefsDecodesWithoutEitherObject` and `setPrefsJustUnder64KBDecodes` expect `window: nil` in the decoded request.
- `bridge.test.js`: `mock setPrefs merges top-level keys into the prefs it returns` expects `window: {}` in the reply.

## Left out

A menu command or shortcut to switch worktrees, which is out of scope (summary).
