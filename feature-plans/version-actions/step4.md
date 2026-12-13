# Step 4 — Files on the page

## Goal

On a commit's changed file, Get This File Back and Save a Copy of This File… sit in a ⋯ button in the file's diff header, in the one scroll's sections and the diff pane, and in the file's menus. A file the version deletes is taken from the parent the page compares with. Submodules aren't offered, and Save a copy is offered for regular files only. The README and the development docs describe the feature.

## Files affected

| File | Change |
|---|---|
| `web/js/version-actions.js` | `fileActions` (what a file offers and where its content comes from) and the file notices |
| `web/test/version-actions.test.js` | Each status and mode, and the notices |
| `web/js/words.js` | The file items, the ⋯ button's tooltip, and the file notices in both vocabularies |
| `web/js/menus.js` | `fileActionsMenu` for the ⋯ button; `fileMenu` gains the same items |
| `web/test/menus.test.js` | Both menus' items and actions |
| `web/js/diff-view.js` | The ⋯ button in the header, with `setFileActions` and `onFileActions` |
| `web/js/changes-scroll-view.js` | Forwards both to each section's diff view |
| `web/js/main.js` | Opening the ⋯ menu; Get back and Save a copy for a file through step 3's paths |
| `web/css/app.css` | The ⋯ button |
| `docs/development.md` | The mock's `getBackReply` and the new `actionError` values |
| `README.md` | Getting a version back and saving a copy, and the writes in "Your work stays yours" |

## Change surface

### `version-actions.js`

```js
/** A changed file's actions on a commit compared with `parent`: null in any other place; else each action or null where it isn't offered, with the commit and path to take it from. */
export function fileActions(change, { place, parent }, tools, gate) {}
```

- **Result:** `{ getBack: null | { source, path, enabled, reason }, saveCopy: null | { source, path, name, enabled, reason } }`.
- **Rules:**
  1. Only a commit place offers anything: not the uncommitted changes, a range or a note's place.
  2. The side is the parent's for status `D`, and the commit's for every other status. `source` is that side's commit: `parent` for `D`, otherwise the commit. `path` is the change's `path`.
  3. The mode is the side's: `oldMode` for `D`, otherwise `newMode`.
  4. Get back is offered for modes `100644`, `100755` and `120000`. Save a copy is offered for `100644` and `100755` only. Nothing is offered for `160000`.
  5. An action whose tool isn't active is null. `enabled` and `reason` come from the gate, as `cardActions` has them.
  6. `name` is the path's last component.
- **Notices:** `getBackNotice` and `undoNotice` take an optional file.

  | Case | Git terms | Plain words |
  |---|---|---|
  | Got back a file, nothing set aside | Restored {file} from {label}. | Got back {file} as it was in {label}. |
  | Got back a file, set aside | Restored {file} from {label}; its uncommitted changes are in {stash}. | Got back {file} as it was in {label}; its unsaved changes are set aside. |

  Undo's and Save a copy's notices are step 3's.

### Words

- `menus.getBackFile`: "Restore This File" in git terms, "Get This File Back" in plain words.
- `menus.saveCopyFile`: "Save This File…" in git terms, "Save a Copy of This File…" in plain words.
- `versionActions.fileActions`: "File actions", the ⋯ button's tooltip and accessible name, in both.

### Menus

```js
/** A file's ⋯ menu: Get This File Back and Save a Copy of This File…, as `fileActions` offers them. */
export function fileActionsMenu(actions, words) {}
```

- **Items:**
  - `get-back-file` with `{ kind: 'getBack', commit: source, file: path }`;
  - `save-copy-file` with `{ kind: 'saveCopy', commit: source, file: path, name }`.

  Each is disabled with the gate's reason, and left out when null.
- `fileMenu(change, { place, drafts, actions, words })` puts the same items after Comment on File, before its separator, when `actions` offers any. Step 3's `ACTION_TOOLS` entries already hide them while the tools are off.
- `runMenuAction`'s `getBack` and `saveCopy` pass `file` through. The label is the selected commit's `versionLabel`, even when `source` is its parent.

### The ⋯ button (view)

- **Inputs:** `setFileActions(on)`, true while the diff shows a commit's file and either tool is active; `onFileActions({ x, y })`, given the button's bottom left corner in CSS pixels.
- **States:**
  - hidden;
  - shown at the header's end, after the Comment button.
- A press opens the menu at the button through `contextMenu`. It takes no focus, so the diff's selection stays.
- `createChangesScroll` takes `onFileActions(key, point)` and `setFileActions(on)`, and applies them to each section's view as it applies `setCommenting`.
- The section header's own right-click keeps opening `fileMenu`, which now holds the same items.

### Wiring in `main.js`

- `showFileActions(change, point)` builds `fileActions` with the shown place and the parent the page compares with, then shows `fileActionsMenu` through `showMenu`. That parent is the one `fetchChanges` is asked with, `'empty'` for a root commit, where no `D` occurs.
- Get back and Save a copy for a file send step 2's requests with `file`, through step 3's busy state, notices and Undo.

## Verification

- **Tests first:**
  - `version-actions.test.js`:
    - statuses `A`, `M`, `D`, `R`, `C` and `T`, with `D` taking the parent and `oldMode`;
    - modes `100644`, `100755`, `120000` and `160000`;
    - each non-commit place giving null;
    - tools off;
    - a blocked gate;
    - the file notices in both vocabularies;
  - `menus.test.js`: `fileActionsMenu`'s items and actions, and `fileMenu` with and without `actions`.
- **Commands:** `node --test web/test/version-actions.test.js web/test/menus.test.js web/test/words.test.js`, then `node --test 'web/test/**/*.test.js'`.
- **Mock-mode review:**
  - `?mock=book&mode=product`:
    - the ⋯ button in each section;
    - the renamed chapter offering both items for its new path;
    - the deleted `images/sketch.jpg` offering both items;
    - the file notices, and Undo;
  - `?mock=scripted&on=getBack,saveCopy`: the diff pane's ⋯ button and the file list's menu, in git terms;
  - the uncommitted changes and a range: no ⋯ button and no items;
  - `&off=getBack,saveCopy`: no ⋯ button.
- **App launch** (one, approved by the plan's launch approval):
  - *Setup:* in a scratchpad repo whose newest commit deletes a file and changes another, add an unsaved change to the changed file. Open it in Product mode with `heres --background --commit <newest> <repo>`.
  - *Script:* through the accessibility tree:
    1. Press the deleted file's ⋯ button, then Get This File Back. No sheet shows, since the file has no changes. Check that the file is back with its content from the parent.
    2. Press the changed file's ⋯ button, then Get This File Back. Capture the sheet that asks, then press Get Back. Check that only that path's change is in the stash.
    3. Press Undo and check that the change is back.
    4. Quit.

## Docs

- **`docs/development.md`,** among the mock's parameters:
  - `getBackReply=clean|stashed|cancelled` chooses Get back's reply;
  - `actionError` also takes `getBack`, `undoGetBack` and `saveCopy`.
- **`README.md`:**
  - Product mode's bullet adds: "Get a version or a file back, with Undo, or save a copy of either, without changing your history."
  - "Your work stays yours" lists "get a version or file back or undo it" among the clicks that write. It says that Save a copy writes only the file you pick.
