# Step 10: Drafts

## Goal

With Drafts on, a toolbar switcher lists the folder and each draft's folder, from the worktree overview:

- their unsaved changes;
- versions not yet combined;
- last activity;
- whether they're combined;
- with Plain status on, their agent's sentence.

Picking one opens it. In the timeline, a draft's track header opens its folder. Product mode now uses Drafts instead of Worktrees.

## Files affected

| File | Change |
|---|---|
| `web/js/drafts.js` | `draftRows` |
| `web/test/drafts.test.js` | `draftRows` |
| `web/js/drafts-view.js` | New view: the switcher's button and popover |
| `web/js/timeline-view.js` | Track headers that open their folder |
| `web/js/main.js` | The switcher; the overview loaded for whichever popover opens; headers that open folders |
| `web/index.html`, `web/css/app.css` | The switcher's button and popover, the headers' open state |
| `web/js/words.js` | The rows' texts |
| `web/js/tools.js` | `shownControls`' `draftSwitcher` and `openFolders`; the `switch` menu action also belongs to Drafts |
| `web/test/tools.test.js` | The controls, the action's tools, Product's reply |
| `Sources/GitCore/Modes.swift`, `Tests/GitCoreTests/ModesTests.swift` | Product's defaults: Drafts on, Worktrees off |
| `web/test/fixtures/modes.json` | Re-recorded |
| `web/test/modes-model.test.js` | Product's switches |
| `docs/settings.md` | Product mode's tools |

## Change surface

### `web/js/drafts.js`

```js
/** The drafts switcher's label and rows from the worktrees reply's overview; `statuses` gives sentences when Plain status is on, `layout` is the timeline's. */
export function draftRows(overview, root, nowMs, words, { statuses = new Map(), layout = null, locale, timeZone } = {});
// → { label: string, rows: DraftRow[] }
/** @typedef {{ path: string, title: string, current: boolean, openable: boolean, changes: string, versions: string|null, activity: string|null,
               combined: boolean, missing: boolean, status: { state: string, text: string }|null }} DraftRow */
```

```js
drafts.show(draftRows(state.overview, state.root, Date.now(), state.words, { statuses: active('plainStatus') ? statuses : new Map(), layout: state.timeline }));
```

| Field | From the overview's entry |
|---|---|
| `title` | `folderPlace`: the main worktree's folder name, or the draft's name |
| `label` | The shown folder's `title` |
| `changes` | `uncommitted`: "No unsaved changes", or the count of changes not saved as a version yet. "Unknown" when it's null |
| `versions` | `comparison.ahead` above 0 while not `combined`: the versions not yet combined into the base. Otherwise null |
| `activity` | `lastActivity`, in the log's date format, or null |
| `combined` | `comparison.merged` by content, or the folder's track in `layout` has `combinedBy`. Merged by ancestry alone isn't enough: a new draft's folder at a version of the base is merged by ancestry too |
| `missing` | `prunable`, shown as "Folder missing" |
| `openable` | Not missing, and not the shown folder |
| `status` | `statusSentence` of the folder's status, at its `folderPlace` |

Rows keep the overview's order, the main worktree first.

### `web/js/drafts-view.js`

```js
/** Creates the switcher on its toolbar button: `onOpen` when the popover opens, `onPick` with a row's path, `onRetry` after an error. */
export function createDraftsView(root, button, { onOpen, onPick, onRetry });
// methods: setLabel(text), showLoading(), showError(text), show({ label, rows }), close(), setWords(words)
```

| State | Behaviour |
|---|---|
| Hidden | While only one folder is listed, or Drafts is off, as the worktree switcher is |
| Closed | The button shows the shown folder's `label`, with its path as the tooltip |
| Loading | When the popover opens, until the overview arrives |
| Error | The overview's error, with Retry |
| Rows | Each row's title, its changes, versions, activity, "Combined", "Folder missing" and sentence. The shown folder is marked |

- Picking an openable row, by click or Return, opens that folder and closes the popover.
- Arrow keys move through the rows, and Escape closes it, as in the worktree switcher.

### `web/js/timeline-view.js`

```js
/** Makes the headers of tracks with a folder open it on click, calling `onOpenFolder` with its path; false makes them plain. */
setOpenFolders(enabled);
```

### `web/js/tools.js`

- `shownControls` gains `draftSwitcher` (Drafts on) and `openFolders` (Drafts or Worktrees on).
- `actionTool` gives the `switch` kind, a worktree menu's Show Worktree, both Worktrees and Drafts.

### `main.js`

- The overview loads when either switcher's popover opens, as it does for the worktree switcher today. Its reply redraws whichever is open.
- The drafts switcher shows `draftRows` and redraws on each `agentStatus` event while it's open.
- Picking a row shows that folder, as the worktree switcher's rows do.
- The timeline's headers open their folder while `openFolders` is shown.

### Product's defaults (`ToolCatalog.defaults(.product)`)

`drafts` is on and `worktrees` is off. The others are unchanged.

## Verification

- `node --test web/test/drafts.test.js`, `draftRows` on the `website` set's full `worktrees` reply:
  - the main folder and the four draft folders, titled in both vocabularies;
  - the changes of `new-pricing-page`, `bright-running-fox` and the main folder;
  - two versions not yet combined in `new-pricing-page`, and one in `quiet-river`;
  - the shown folder not openable;
  - a missing folder, a draft merged by content, and one combined by a merge in the layout, from small inline overviews;
  - `bright-running-fox`, merged by ancestry, not combined;
  - sentences only when `statuses` is given.
- `node --test web/test/tools.test.js`:
  - `draftSwitcher` and `openFolders` with each switch;
  - the `switch` action shown with Drafts alone;
  - Product's controls and menus from the re-recorded fixture.
- `swift test --filter ToolCatalogTests`: Product's switches.
- `swift run make-fixtures` changes only `modes.json`'s Product values.
- **Mock-mode review:**
  - `?mock=website&mode=product`: the switcher's label, its rows, keys, picking a row, and a track header opening its folder;
  - `&sessions=working`: the rows' sentences;
  - `&off=plainStatus`: the rows without them;
  - `?mock=website&on=drafts`, Engineering mode: both switchers, sharing one overview load;
  - `?mock=website&mode=product&off=drafts`: no switcher, and plain headers.

## Tests changed

| Test | Change | Reason |
|---|---|---|
| `ModesTests.swift` `productHasItsDefaultSwitches` | Expects Worktrees off and Drafts on | Product's defaults change |
| `tools.test.js` "parseModeReply reads the fixture's Product reply" | The new switches | Same |
| `tools.test.js` "Product's defaults hide the controls of the tools it has off" | Adds the worktree switcher | Same |
| `tools.test.js` "actionTool gives each menu action kind its tool…" | The `switch` kind's tools include Drafts | Drafts also shows another folder |
| `modes-model.test.js` "modeRows gives Product its switches…" | Worktrees off, Drafts on | Same |
