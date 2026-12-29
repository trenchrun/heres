# Step 11: Get latest

## Goal

With Get latest on, a status-bar button runs Fetch, then Pull when the branch is behind its upstream and hasn't diverged, as one action with one busy state and one notice. The fetch when a window opens runs while Fetch or Get latest is on. Product mode now uses Get latest instead of Fetch and Pull.

## Files affected

| File | Change |
|---|---|
| `web/js/sync.js` | Get latest's state in `actionStates`; `pullsAfterFetch`; `getLatestNotice` |
| `web/test/sync.test.js` | All three |
| `web/js/sync-view.js` | The Get Latest button |
| `web/index.html` | The button, in the status bar beside Fetch and Pull |
| `web/js/main.js` | Runs the sequence; the fetch when a window opens |
| `web/js/words.js` | Get latest's label, busy label, reason and notices |
| `web/js/tools.js`, `web/test/tools.test.js` | `shownControls`' `getLatest`; Product's reply |
| `Sources/GitCore/Modes.swift`, `Tests/GitCoreTests/ModesTests.swift` | Product's defaults: Get latest on, Fetch and Pull off |
| `web/test/fixtures/modes.json` | Re-recorded |
| `web/test/modes-model.test.js` | Product's switches |
| `docs/settings.md`, `CLAUDE.md` | Product's tools; Get latest among the actions, and the fetch when a window opens |

## Change surface

### `web/js/sync.js`

```js
/** Whether Get latest pulls after its fetch: a tracking branch behind its upstream and not ahead of it. */
export function pullsAfterFetch(tracking);
/** Get latest's notice from its fetch, and its pull when one ran: { text, failure }. */
export function getLatestNotice({ before, after, fetchError, pull, pullError, blocker }, words);
// pull: pullNotice's input, or null when it didn't run; blocker: pullBlocker after the fetch, or null
```

`actionStates` gains `getLatest: { enabled, label, reason, emphasised }`, and `running` takes `'getLatest'` for both of its parts:

| Field | Rule |
|---|---|
| `enabled` | As Fetch: nothing running and a remote to fetch from |
| `label` | "Getting Latest…" while it runs. Else "Get Latest ↓N" when `pullsAfterFetch` and behind by N. Else "Get Latest" |
| `reason` | As Fetch's |
| `emphasised` | When the label has a count |

While it runs, every other action's reason is that Get latest is running.

```js
showNotice(getLatestNotice({ before, after, fetchError: null, pull, pullError: null, blocker: pullBlocker(trackingState(loaded)) }, state.words));
```

**Notices** (one per run):

| Case | Notice |
|---|---|
| The fetch failed | A failure, with git's message after the lead-in. No pull ran |
| The pull ran and moved the branch | How many versions came in, and the fetch's other changes |
| The pull ran and failed | A failure, with git's message: the new versions were fetched but didn't come in |
| No pull, with a blocker | The fetch's changes, and why the new versions couldn't come in: `pullBlocker`'s reason |
| No pull, not behind | The fetch's notice, as Fetch's |

In git terms, the moved and up-to-date cases read as `fetchNotice` and `pullNotice` do today, joined.

### The sequence (`main.js`)

1. Run the `fetch` action.
2. Reload the refs, the upstreams and the counts, as after Fetch.
3. If `pullsAfterFetch` of the reloaded tracking state, run the `pull` action.
4. Reload, as after Pull.
5. Show one notice from `getLatestNotice`.

- `running` is `'getLatest'` from the fetch to the notice.
- A failed fetch skips the pull and its reload.
- The fetch when a window opens runs when Fetch or Get latest is active, and only fetches.

### Product's defaults (`ToolCatalog.defaults(.product)`)

`getLatest` is on, and `fetch` and `pull` are off. The others are unchanged. With every step landed, Product's defaults are the summary's table.

### Docs

- **`CLAUDE.md` Rules:**
  - Get latest is listed among the actions: Fetch, then Pull's commands when the checked-out branch is behind its upstream and hasn't diverged.
  - The fetch when a window opens runs "if its mode has Fetch or Get latest on".
- **`docs/settings.md`:** Product's tools as they stand at the end of this plan.

## Verification

- `node --test web/test/sync.test.js`:
  - `pullsAfterFetch` for each tracking state: behind, ahead, diverged, even, detached, no upstream, gone, and counts not known;
  - `getLatest`'s state: enabled with remotes and nothing running, the label's count only while it would pull, and every action's reason while it runs;
  - `getLatestNotice`'s case for each row of the table, with `failure` set only for the failures.
- `node --test web/test/tools.test.js`: the `getLatest` control; Product's controls from the re-recorded fixture.
- `swift test --filter ToolCatalogTests`: Product's switches.
- `swift run make-fixtures` changes only `modes.json`'s Product values.
- **Mock-mode review**, `?mock=website&mode=product`:
  - "Get Latest ↓2", its busy state, and its notice;
  - `&aheadBehind=1,2`: no count, and the notice's reason;
  - `&actionError=fetch`, then `&actionError=pull`: each failure notice;
  - `?mock=website&on=getLatest`, Engineering mode: Fetch, Pull and Get Latest side by side, in git terms;
  - `?mock`: Fetch and Pull unchanged.

## Tests changed

| Test | Change | Reason |
|---|---|---|
| `ModesTests.swift` `productHasItsDefaultSwitches` | Expects Fetch and Pull off and Get latest on | Product's defaults change |
| `tools.test.js` "parseModeReply reads the fixture's Product reply" | The new switches | Product's defaults change |
| `tools.test.js` "Product's defaults hide the controls of the tools it has off" | Adds Fetch and Pull | Same |
| `modes-model.test.js` "modeRows gives Product its switches…" | Fetch and Pull off, Get latest on | Same |

## Left to later steps

Repository ▸ Get Latest (⇧⌘L) and README: step 12.
