# Step 3: the window page applies its mode

## Goal

The window page asks for its repository's mode before it first renders. It shows only the controls, context-menu items and actions of the tools that are active, and applies a change at once when the modes change. Engineering mode looks exactly like today's page.

## Files affected

| File | Change |
|---|---|
| `web/js/tools.js` | New pure module: the modes' and tools' names, the reply's parsing, and which controls and menu actions each tool owns |
| `web/js/main.js` | Asks for `mode` with `repoInfo` and `prefs`; applies the tools; `modeChanged`; Fetch when a window opens needs `fetch` |
| `web/js/sync-view.js` | Shows only the Fetch and Pull buttons that are on |
| `web/js/branches-view.js` | Switching and New Branch each follow their tool; the name alone with both off |
| `web/js/worktrees-view.js` | Review Work follows `ranges`, Remove follows `cleanUp` |
| `web/js/bridge.js` | Mock mode's `mode` from `test/fixtures/modes.json`, picked by `?mode=` |
| `web/test/tools.test.js` | New |
| `web/test/bridge.test.js` | The mock `mode` |
| `CLAUDE.md` | Rules: Fetch runs once when a repository's window opens if its mode has Fetch on |

## Change surface

### `web/js/tools.js`

```js
/** The modes' names, by id: { engineering: 'Engineering', product: 'Product' }. */
export const MODE_NAMES;
/** Each tool's name, by id, as offers and Settings show it. */
export const TOOL_NAMES;
/** Checks the `mode` reply; throws naming the first field that isn't as expected. */
export function parseModeReply(data) // → { mode, own, choices, on: Set<string>, error: string|null }
/** Whether a switch is on or a choice tool is chosen. */
export function isActive(tools, id) // → boolean
```

```js
/** The window's controls each shown or not: one boolean per control in the table below. */
export function shownControls(tools) // → { worktreeSwitcher, agentStatus, rangeControl, uncommittedToggle, notes, comments, fetch, pull, switching, newBranch, cleanUp, reviewWork, removeWorktree }
/** The tool a context-menu action belongs to, null for the actions every mode keeps. */
export function actionTool(action) // → string|null
/** The menu items whose actions' tools are active. */
export function activeItems(items, tools) // → items

const tools = parseModeReply(await bridge.request('mode'));
```

- `parseModeReply`:
  - `mode` is a key of `MODE_NAMES`, `own` a boolean, `choices` an object of strings, `on` an array of strings, and `error` a string or null.
  - `MODE_NAMES` and `TOOL_NAMES` cover every id in `web/test/fixtures/modes.json`. The test enforces it, so a tool added in GitCore can't go unnamed.
- `actionTool` maps `menus.js`'s action kinds:

  | Action kinds | Tool |
  |---|---|
  | `switch` (worktree) | `worktrees` |
  | `work` | `ranges` |
  | `uncommitted` | `uncommitted` |
  | `remove` | `cleanUp` |
  | `send`, `sendSelection` | `selection` |
  | `addComment`, `commentFile`, `sendReview` | `reviews` |
  | `switchBranch` | `switch` |
  | `newBranch` | `newBranch` |
  | `copy`, `link`, `reveal` | none |

  A kind missing from the table throws, so a new menu action has to name its tool.

### The page

| Control | Shown while |
|---|---|
| the worktree switcher (`#worktree`) and its state suffixes | `worktrees`; the suffixes also need `status` |
| the toolbar's agent status (`#agent-status`) | `status` |
| the range control (`#range`) | `ranges` and a range open |
| the Uncommitted toggle (`#uncommitted`) | `uncommitted` |
| the notes bar and notes in the panes | `notes` |
| the review bar, comments and comment editors in the panes | `reviews` |
| the Fetch and Pull buttons (`#sync`) | `fetch`, `pull` |
| switching and New Branch in the branch popover (`#branch`) | `switch`, `newBranch`; with both off, the branch name shows without its popover |
| Clean Up… (`#cleanup-open`) | `cleanUp` |
| Review Work and Remove in the switcher | `ranges`, `cleanUp` |

- **Start:** `start()` asks for `repoInfo`, `prefs` and `mode` together and applies the tools before the log first renders. A failed `mode` request shows the same error as a failed `repoInfo`, with its retry.
- **A reply's `error`** shows as a notice that stays, "Heres couldn't read its modes: <error>". The page applies the reply's tools, which are Engineering's defaults.
- **`modeChanged`:** the page asks for `mode` again and applies it. A tool turned off hides its controls and closes its open popover or dialog. Its state stays: review drafts, notes, an open range and the Uncommitted mode. A tool turned on shows them again. A failed request keeps the current tools and shows the error as a notice.
- **Context menus** show `activeItems` of the items `menus.js` builds.
- **Commands that arrive** for an inactive tool do nothing: a menu event already blocked by step 2's validation, or one already queued.
- **Fetch when a window opens** runs only while `fetch` is on. The page still takes `takeAutoFetch`, so the window's one chance passes.

### Mock mode

- `mode` answers the fixture's reply for `?mode=engineering` or `?mode=product`. Without the query, it answers Engineering.
- `?off=<tool>[,<tool>…]` removes switches from that reply's `on`, for the switches neither mode turns off by default, such as `notes`.
- Any other `mode` value fails with `invalidRequest`: "Invalid mode: expected engineering or product." A tool in `?off` that the reply doesn't have on fails as well, naming it.

## Verification

- `node --test web/test/tools.test.js`:
  - Both fixture replies parse, and each malformed field is rejected by name.
  - Engineering's defaults show every control.
  - Each switch off hides exactly its controls.
  - Switch and New Branch both off leave the branch name without its popover.
  - `actionTool` covers every kind `menus.js` emits, and an unknown kind throws.
  - `activeItems` on Product's defaults.
  - Every fixture id is named.
- `node --test web/test/bridge.test.js`: the mock `mode` with each `?mode` and with `?off`, and each invalid query.
- `node --test 'web/test/**/*.test.js'`.
- **Mock-mode review** (`scripts/dev.sh`):
  - `index.html?mock` beside today's `main`: same controls, menus and shortcuts.
  - `index.html?mock&mode=product`: no range control, Clean Up…, switching, New Branch or Send … to Agent items, and no Remove or Review Work in the switcher. The branch name shows without its popover. Uncommitted, the switcher, notes and reviews stay.
  - `index.html?mock&off=reviews,status,fetch`: no comments, review bar, agent status or Fetch button, and no Fetch when the window opens.
