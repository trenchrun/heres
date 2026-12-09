# Step 9: Plain status

## Goal

With Plain status on, the toolbar shows the shown folder's agent status as a sentence, such as "Claude is working on website" or "Claude needs you in Draft: new pricing page". It adds the other folders that need you. The same sentence shows on each folder's track header in the timeline. Product mode now uses Plain status instead of Status.

## Files affected

| File | Change |
|---|---|
| `web/js/agent-status.js` | `statusSentence`, `plainStatus` |
| `web/test/agent-status.test.js` | Both |
| `web/js/drafts.js` | `folderPlace` |
| `web/test/drafts.test.js` | `folderPlace` |
| `web/js/words.js` | The sentences |
| `web/js/tools.js` | `shownControls`' `plainStatus` |
| `web/test/tools.test.js` | The control; Product's reply |
| `web/js/timeline-view.js` | `setStatuses`: a sentence on a track's header |
| `web/js/main.js` | Renders the plain status beside the status badge, and the track headers' sentences, on each sessions change and each minute |
| `web/index.html`, `web/css/app.css` | The toolbar's plain status element, its states' colours, the headers' sentences |
| `Sources/GitCore/Modes.swift`, `Tests/GitCoreTests/ModesTests.swift` | Product's defaults: Plain status on, Status off |
| `web/test/fixtures/modes.json` | Re-recorded |
| `web/test/modes-model.test.js` | Product's switches |
| `docs/settings.md` | Product mode's tools |

## Change surface

### `web/js/drafts.js`

```js
/** Where a folder is, for a sentence: the main worktree's folder name, else `draftName` of its draft. */
export function folderPlace({ path, branch, main }, words);
```

The timeline's main track and drafts carry the same names, so a header and the toolbar name a folder alike.

### `web/js/agent-status.js`

```js
/** A status as a sentence, with the agent's name "Claude": working on, needs you in, is done in, or is waiting in `place`. */
export function statusSentence(state, place, words);

/** The toolbar's plain status for the shown folder `root`: { hidden, state, text, title }; `places` maps each folder's path to its place. */
export function plainStatus(statuses, root, places, nowMs, words, { locale, timeZone } = {});
```

```js
const status = plainStatus(worktreeStatuses(state.sessions ?? [], state.worktrees), state.root, places, Date.now(), state.words);
```

| Case | `text` |
|---|---|
| The shown folder has a session | Its sentence, then "· N other folders need you" when others need you |
| Only other folders need you | "Claude needs you in <place>" for one; "Claude needs you in N folders" for more |
| No session needs showing | Hidden |

- `title` lists, one per line:
  1. the task, when the shown folder's session has one;
  2. since when, and the last activity, as `toolbarStatus` words them;
  3. the number of sessions, when there are several;
  4. each other folder that needs you, as a sentence.
- `state` is the shown folder's state, or `needsYou` for the other folders, so it shows in the badge's colours.
- In git terms, the sentences name folders and drafts by `draftName`'s git-terms names, and the rest of the text stays the same.

### `web/js/timeline-view.js`

```js
/** Shows a sentence and its state on each track's header, keyed by track id; tracks without one show their name alone. */
setStatuses(statuses); // Map<string, { state: string, text: string }>
```

### `main.js`

- With Plain status active:
  - the toolbar shows `plainStatus`;
  - the timeline's headers show each folder's sentence, mapped through the layout's `folders`.
- Both re-render on each `agentStatus` event and each minute while one shows, like the badge.
- With Status and Plain status both on, the badge and the sentence both show.
- Turning Plain status off hides both at once.

### Product's defaults (`ToolCatalog.defaults(.product)`)

`plainStatus` is on and `status` is off. The others are unchanged.

## Verification

- `node --test web/test/agent-status.test.js`:
  - `statusSentence` for each state;
  - `plainStatus` with the shown folder in each state, with others needing you and without, with only others needing you (one and several), and with no sessions;
  - the title's lines;
  - a draft's place in both vocabularies.
- `node --test web/test/drafts.test.js`: `folderPlace` for the main worktree, a branch's folder and a detached folder, in both vocabularies.
- `node --test web/test/tools.test.js`: the `plainStatus` control; Product's controls from the re-recorded fixture.
- `swift test --filter ToolCatalogTests`: Product's switches.
- `swift run make-fixtures` changes only `modes.json`'s Product values.
- **Mock-mode review**, `?mock=website&mode=product`:
  - with `&sessions=working`, `needsYou`, `done` and `idle`: each sentence in the toolbar, its tooltip, and the headers of `new-pricing-page` and `bright-running-fox` once x turns to working;
  - with `&sessions=others`: "Claude needs you in 2 folders", with each folder's sentence in the tooltip, then "Claude needs you in Draft: new pricing page" once x turns to working;
  - `?mock=website&on=plainStatus&sessions=working`, Engineering mode: the badge and the sentence side by side, the sentence in git terms;
  - `?mock&sessions=working`: the badge unchanged.

## Tests changed

| Test | Change | Reason |
|---|---|---|
| `ModesTests.swift` `productHasItsDefaultSwitches` | Expects Status off and Plain status on | Product's defaults change |
| `tools.test.js` "parseModeReply reads the fixture's Product reply" | The new switches | Same |
| `tools.test.js` "Product's defaults hide the controls of the tools it has off" | Adds the status badge | Same |
| `modes-model.test.js` "modeRows gives Product its switches…" | Status off, Plain status on | Same |

## Left to later steps

The sentence in the drafts switcher's rows: step 10.
