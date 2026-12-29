# Step 3 — Versions on the page

## Goal

A version's timeline card shows Get This Version Back… and Save a Copy…, and a commit's menu has both items, in either mode while their tools are on. Get back runs through step 2's sheet. Its notice in the footer carries Undo. Save a copy's notice carries Show in Finder. Both actions are gated like Switch while another action runs. The mock bridge answers all four requests, so every state is reviewed in mock mode.

## Files affected

| File | Change |
|---|---|
| `web/js/version-actions.js` | New pure module: the version's label, the zip's default name, which card buttons show, and the notices of Get back, Undo and Save a copy |
| `web/test/version-actions.test.js` | New: each rule and notice |
| `web/js/words.js` | A `versionActions` group and two `menus` entries in both vocabularies |
| `web/js/menus.js` | `commitMenu` gains Get back and Save a copy after New Branch |
| `web/test/menus.test.js` | The commit menu's items, enabled and disabled while busy |
| `web/js/tools.js` | `ACTION_TOOLS` gains `getBack` and `saveCopy` |
| `web/test/tools.test.js` | The new action kinds hidden while their tools are off |
| `web/js/sync.js` | The gate's `getBack` and `saveCopy` actions with their busy reasons |
| `web/test/sync.test.js` | Both blocked while any action runs, and blocking the others while they run |
| `web/js/details-view.js` | The card's buttons |
| `web/js/main.js` | The wiring: requests, notices, Undo, Show in Finder, busy state and reload |
| `web/index.html`, `web/css/app.css` | The notice's button, and the card's button row |
| `web/js/bridge.js` | The mock's answers to `getBack`, `undoGetBack`, `saveCopy` and `revealSaved` |
| `web/test/bridge.test.js` | The mock's replies and failures |

## Change surface

### `version-actions.js`

```js
/** The sheet's name for a commit: its subject and short hash in git terms, its summary and date in plain words. */
export function versionLabel({ hash, subject, time }, now, words) {}

/** A zip's default name: `<folder>-<first 7 of hash>.zip`, the folder's name made one path component within 255 UTF-8 bytes. */
export function archiveName(folderName, hash) {}

/** The card's buttons: each shown while its tool is active and the card shows a commit, disabled with the gate's reason while it's blocked. */
export function cardActions(tools, { kind }, gate) {}

/** Get back's notice from its reply: text and, unless cancelled, the Undo action; null when cancelled. */
export function getBackNotice(reply, label, words) {}

/** Undo's notice from its reply or its error: text and whether it reports a failure. */
export function undoNotice(outcome, words) {}

/** Save a copy's notice from its reply: text and the Show in Finder action; null when cancelled. */
export function saveNotice(reply, words) {}
```

- **`archiveName`:**
  - It replaces `/`, `:` and NUL with `-`, trims spaces and leading dots, and falls back to `version` when nothing is left.
  - It cuts at a character boundary, so the whole name with its suffix fits 255 bytes.
- **`cardActions`** returns `{ getBack: null | { enabled, reason }, saveCopy: null | { enabled, reason } }`. `kind` is the card's: `commit`, `uncommitted` or `range`. Only `commit` shows buttons.
- **Notices**, from the `versionActions` group:

  | Case | Git terms | Plain words | Button |
  |---|---|---|---|
  | Got back, nothing set aside | Restored files from {label}. | Got back {label}. | Undo |
  | Got back, set aside | Restored files from {label}; uncommitted changes are in {stash}. | Got back {label}; changes not saved as a version yet are set aside. | Undo |
  | Undo, nothing set aside | Undid the restore. | Undid getting the version back. | — |
  | Undo, restored | Undid the restore and brought back your changes. | Put everything back as it was. | — |
  | Undo, kept | Undid the restore; your changes are still in {name}: {message} | Put the files back, but your other changes couldn't come back: {message} | — (failure) |
  | Undo refused | the error's message | the error's message | — (failure) |
  | Saved | Saved {name}. | Saved {name}. | Show in Finder |

  Get back's and Save a copy's own errors show as Switch's do: the error's message in the notice, as a failure.

### Words

- `menus.getBack`: "Restore Files from This Commit…" in git terms, "Get This Version Back…" in plain words.
- `menus.saveCopy`: "Save Commit as Zip…" in git terms, "Save a Copy…" in plain words.
- `versionActions`: the notices above, the card's button titles (the same texts as the menus), `undo`: "Undo", `reveal`: "Show in Finder", and the busy reasons `busyGetBack`: "Getting the version back." in plain words and "Restoring files." in git terms, and `busySaveCopy`: "Saving a copy.".
- The existing tests check the same keys and placeholders in both vocabularies, and no git term in plain words.

### Menus and tools

- `commitMenu({ hash, subject, parents }, words)` adds, after New Branch:
  - `get-back` with action `{ kind: 'getBack', commit: hash }`;
  - `save-copy` with action `{ kind: 'saveCopy', commit: hash }`.

  Each is disabled while the gate blocks it. The menu takes the gate's state as a new optional `busy` option, as `refMenu` takes it.
- `ACTION_TOOLS`: `getBack: ['getBack']`, `saveCopy: ['saveCopy']`. `activeItems` then hides each while its tool is off.

### The gate

- `syncStates` gains `getBack` and `saveCopy`, each `{ enabled: busy === null, reason: busy }`.
- While they run, the busy reasons are `busyGetBack` and `busySaveCopy`, so Fetch, Pull, Switch, Remove and Clean Up are blocked too, as each blocks the others now.

### The card (view)

- **Inputs:** `cardActions`' result; `onGetBack()` and `onSaveCopy()`.
- **States:**
  - hidden: no button shows;
  - shown: one or both buttons in a row under the card's details, before notes and comments;
  - blocked: disabled, with the reason as the tooltip.
- A press takes no focus from the timeline. A changed input redraws only the row, so an open comment editor keeps its focus.

### The notice's button (view)

- `showNotice(text, { failure, action })` takes an optional `action: { title, run }`.
  - The button shows beside the text while that notice shows.
  - Any later `showNotice` replaces or removes it.
  - A press runs `run` once and disables the button until the notice changes.
- Undo's `run` sends `undoGetBack` with the reply's `undo`, then reloads. Show in Finder's sends `revealSaved` with the reply's `saved`.

### Wiring in `main.js`

- **Get back** from the card or the menu:
  1. Check `actionBlocker('getBack')`.
  2. Set busy `getBack`.
  3. Send `getBack` with `head` as `switchBranch` sends it, `source`: the commit, `label`: `versionLabel`, and `agentSession` as `switchBranch` computes it.
  4. Show `getBackNotice`'s result, clear busy, and `reload()`.
- **Save a copy:**
  1. Check `actionBlocker('saveCopy')`.
  2. Set busy `saveCopy`.
  3. Send `saveCopy` with the commit and `name`: `archiveName` of the folder's name (the last component of `state.root`).
  4. Show `saveNotice`'s result. No reload, since nothing in the folder changed.

### Mock bridge

- `getBack` answers after the action delay, by `?getBackReply=`:
  - `clean` (the default): `{gotBack: true, stash: null, undo: 'mock-undo'}`;
  - `stashed`: the same with `stash: 'stash@{0}'`;
  - `cancelled`: `{gotBack: false}`.
- `undoGetBack` answers `{stash: null}` when the Get back was `clean`, and `{stash: {restored: true}}` otherwise.
- `saveCopy` answers `{saved: 'mock-saved', name: params.name}`, and `revealSaved` answers `{}`.
- `?actionError=getBack|undoGetBack|saveCopy` fails each with a refusal step 1 gives: "Ignored files are where this version writes: build/" for `getBack`, "Files changed since Heres got the version back. Your earlier changes are in stash@{0}." for `undoGetBack`, and "The saved file is no longer there." for `saveCopy`.
- Recorded replies don't change after a Get back.

## Verification

- **Tests first:**
  - `version-actions.test.js`:
    - labels in both vocabularies;
    - `archiveName` with slashes, a leading dot, an empty result and a name at the byte limit with multi-byte characters;
    - `cardActions` for each kind, tool and gate state;
    - each notice case;
  - `menus.test.js`: the items, their actions and disabled state;
  - `tools.test.js`: `activeItems` drops each kind while its tool is off;
  - `sync.test.js`: the gate;
  - `bridge.test.js`: each mock reply and failure.
- **Commands:** `node --test web/test/version-actions.test.js web/test/menus.test.js web/test/tools.test.js web/test/sync.test.js web/test/words.test.js web/test/bridge.test.js`, then `node --test 'web/test/**/*.test.js'`.
- **Mock-mode review:**
  - `?mock=website&mode=product`: the card's buttons; the sheet-less mock run; the Got back notice with Undo; Undo's notice; Save a copy's notice with Show in Finder;
  - with `&getBackReply=stashed` and `&getBackReply=cancelled`;
  - with `&actionError=getBack`, `&actionError=undoGetBack` and `&actionError=saveCopy`;
  - `?mock=scripted&on=getBack,saveCopy`: the log's commit menu in git terms, with the items, and the commit pane without the card's buttons;
  - Product mode with `&off=getBack`: neither the button nor the menu item.
- **App launch** (one, approved by the plan's launch approval):
  - *Setup:* in a scratchpad repo with three commits, where the newest adds a file and changes another, add an unsaved change and an untracked file. Open it with `build/Heres.app/Contents/Helpers/heres --background --commit <first> <repo>` in Product mode.
  - *Script:* press Get This Version Back… through the accessibility tree; capture the sheet; press Get Back; capture the window. Then check `git status --porcelain` and `git stash list` against the first commit. Press Undo and check that the files, the untracked file and the stash list are back as before. Quit.

## Left to later steps

- Files: the ⋯ button, the file menus, the deleted-file rule, and `docs/development.md`'s mock parameters: step 4.
