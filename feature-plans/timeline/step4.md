# Step 4: plain words in the actions, the app's menus and its alerts

## Goal

The actions in the page take the window's vocabulary: Fetch and Pull with the tracking indicator and their notices, the branch popover, New Branch and Clean Up. The app's menu titles follow the main window's Words choice, and its alerts follow their window's choice. With Git terms, every text reads as today.

## Files affected

| File | Change |
|---|---|
| `web/js/words.js` | The entries of the actions |
| `web/js/sync.js` | `trackingLabel`, `actionStates`' labels and reasons, `fetchNotice`, `autoFetchNotice`, `pullNotice` and `pullBlocker` take the vocabulary |
| `web/js/branches.js` | `branchRows`' texts, `branchNameProblem`, `newBranchForm` and `switchNotice` take the vocabulary |
| `web/js/branches-view.js`, `web/js/new-branch-view.js`, `web/js/cleanup-view.js` | Their texts from the vocabulary; `setWords` |
| `web/js/cleanup.js` | Its items', button's and results' texts take the vocabulary |
| `web/js/main.js` | Passes the vocabulary to the above |
| `web/test/sync.test.js`, `branches.test.js`, `cleanup.test.js` | Pass the git-terms vocabulary |
| `Sources/Heres/AppWords.swift` | New: the app's two tables of menu titles and alert texts, and filling their placeholders |
| `Sources/Heres/MainMenu.swift` | Builds with the git-terms titles; `updateToolItems` also sets the titles from the main window's tools |
| `Sources/Heres/RepoWindowController.swift` | Its alerts from its repository's table |
| `Sources/Heres/Bridge.swift` | The Switch and Remove alerts from the repository's table |
| `Tests/AppTests/AppWordsTests.swift` | New |

## Change surface

### Page

The calls follow step 2's rule. For example:

```js
export function actionStates({ tracking, remotes, running }, words);
```

### `Sources/Heres/AppWords.swift`

```swift
/// A text of the app's that differs by the Words tool: a menu title or an alert's text.
enum AppText: String, CaseIterable, Sendable { case repositoryMenu, fetch, pull, switchBranch, newBranch, toggleUncommitted, toggleDiffLayout /* … each alert text */ }

/// The app's two vocabularies; each text is a template with {placeholders}.
enum AppWords {
    static let gitTerms: [AppText: String]
    static let plainWords: [AppText: String]
    /// The table for a repository's tools: plain words while plainWords is chosen, else git terms, as for no window.
    static func table(_ tools: ResolvedTools?) -> [AppText: String]
    /// Fills a template's {placeholders}.
    static func fill(_ template: String, _ values: [String: String]) -> String
}
```

```swift
alert.messageText = AppWords.fill(AppWords.table(tools)[.removeWorktree] ?? "", ["name": folder])
```

- **The git-terms table** holds today's texts, so a menu built at launch reads as today.
- **`MainMenu.updateToolItems()`** already runs when a window becomes main and when the modes change. It now also sets these titles from the main window's tools: the Repository menu's own title and its items, View ▸ Toggle Side-by-Side Diff and View ▸ Toggle Uncommitted Changes.
- **Alerts** take their texts from their repository's table:
  - Switch's three alerts, among them Bring Changes, and Remove Worktree's, in `Bridge`;
  - the mode change's failure and automatic refresh being off, in `RepoWindowController`.

### Examples of plain texts (the rest follow the summary's table)

| Where | Git terms (today) | Plain words |
|---|---|---|
| Repository menu | Repository · Fetch · Pull · Switch Branch… · New Branch… | Folder · Check for New Versions · Get New Versions · Switch Draft… · New Draft… |
| View menu | Toggle Side-by-Side Diff · Toggle Uncommitted Changes | Toggle Side-by-Side Changes · Toggle Unsaved Changes |
| Status bar | Fetch · Pull ↓3 · origin/main ↑1 ↓3 · No upstream | Check for New Versions · Get 3 New Versions · 1 not online · 3 new online · No online copy |
| Pull's reason | HEAD is detached: check out a branch to pull. | The folder isn't on a draft, so there's no online copy to get versions from. |
| Notice | main was already up to date with origin/main. | The folder already has every version in its online copy. |
| Alert | Leave 2 commits behind? · Remove the worktree “x”? · Bring Changes stashes them… | Leave 2 versions behind? · Remove the draft's folder “x”? · Bring Changes sets them aside… |
| Clean Up | Worktrees · Branches | Drafts' folders · Drafts |

## Verification

- `node --test 'web/test/**/*.test.js'`: the vocabulary test covers the new entries, and the changed modules' existing tests pass the git-terms vocabulary and keep their assertions.
- `swift test --filter AppWordsTests`:
  - both tables hold every `AppText`;
  - each pair has the same placeholders;
  - no plain text contains a git term, from the same list as `GIT_TERMS`;
  - `fill`;
  - `table` picks by the Words choice, and git terms for no tools.
- **The leftovers check** from step 2, on this step's page modules, `MainMenu.swift`, `Bridge.swift` and `RepoWindowController.swift`.
- **Mock-mode review**, both with `?mock` (unchanged) and with `on=plainWords` added:
  - the status bar with `aheadBehind=0,3` and `aheadBehind=2,3`;
  - `actionError=fetch` and `actionError=pull`;
  - the branch popover, with its switch and pull items;
  - New Branch with a name that exists;
  - Clean Up's phases.
- `scripts/build.sh debug`.
- **Launch, asked first,** on a scratch repository with a linked worktree, after choosing Plain words for Engineering in Settings:
  - the Folder menu's titles;
  - View's two items;
  - the Remove Worktree alert, cancelled;
  - the titles turning back to git terms after a Reset to Defaults.

## Tests changed

The existing tests of the sync, branch and cleanup functions gain the git-terms vocabulary as an argument. Their assertions don't change.

## Left to later steps

Get latest's texts: step 11. Its menu title: step 12.
