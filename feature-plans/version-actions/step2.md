# Step 2 — The tools and the bridge

## Goal

The two tools exist in the catalog, with Product's and Engineering's defaults and their rows in Settings. The bridge takes four requests that run step 1's actions. It asks Get back's confirmation in a sheet, picks the destination of Save a copy in a Save panel, and keeps each window's Undo and saved files by id, so no page input names a stash or a path outside what the window wrote. The page doesn't send these requests yet.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/Modes.swift` | `getBack` and `saveCopy` in the Actions region after `cleanUp`; on in Product, off in Engineering |
| `Sources/GitCore/BridgeRequest.swift` | `getBack`, `undoGetBack`, `saveCopy` and `revealSaved`, decoded with their refusals |
| `Sources/GitCore/BridgeReply.swift` | The replies of `getBack`, `undoGetBack` and `saveCopy` |
| `Sources/Heres/Bridge.swift` | Running the requests; Get back's sheet; the Save panel; the window's Undo entry and saved files; nothing kept after close |
| `Sources/Heres/AppWords.swift` | The sheets' texts in both vocabularies |
| `Tests/GitCoreTests/ModesTests.swift` | The catalog's order and both modes' defaults with the new tools |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | Decoding the four requests, and refusing bad fields by name |
| `Tests/GitCoreTests/BridgeReplyTests.swift` | The three replies' shapes |
| `web/js/tools.js` | `TOOL_NAMES` gains both tools |
| `web/js/modes-model.js` | `DESCRIPTIONS` gains both tools |
| `web/test/fixtures/modes.json` | Regenerated with `swift run make-fixtures` |
| `web/test/tools.test.js`, `web/test/modes-model.test.js` | The defaults and rows with the new tools |
| `docs/settings.md`, `CLAUDE.md` | The two tools; Architecture's Heres line |

## Change surface

### The catalog

- `Tool(id: "getBack", region: .actions)` and `Tool(id: "saveCopy", region: .actions)` follow `cleanUp`.
- Engineering's defaults leave both off, and Product's turn both on.
- `modes.json` stores them like any switch. Older files without them get the mode's default.

| Id | `TOOL_NAMES` | `DESCRIPTIONS` |
|---|---|---|
| `getBack` | Get this version back | "Get This Version Back… on a version's card and menu, Get This File Back in a file's ⋯ menu, and Undo." |
| `saveCopy` | Save a copy | "Save a Copy… on a version's card and menu, and Save a Copy of This File… in a file's ⋯ menu." |

### Bridge requests

Unknown keys are refused, as in every request. Hashes are full length.

| Kind | Params | Reply `data` |
|---|---|---|
| `getBack` | `head: {branch?, commit}` as `switchBranch` has it; `source`: hash; `file?`: path; `label`: 1 to 200 characters naming the version in the sheet; `agentSession`: bool | `{gotBack: false}` when cancelled; else `{gotBack: true, stash: <name> \| null, undo: <id>}` |
| `undoGetBack` | `undo`: id | `{stash: null}`, `{stash: {restored: true}}`, or `{stash: {restored: false, name, message}}` |
| `saveCopy` | `commit`: hash; `file?`: path; `name`: the default file name, one path component without NUL, 1 to 255 bytes in UTF-8 | `{saved: null}` when cancelled; else `{saved: <id>, name: <the file name written>}` |
| `revealSaved` | `saved`: id | `{}` |

- **Ids** are UUID strings the bridge makes.
  - An `undo` or `saved` id the window doesn't hold fails with code `unknownId` and the message "This is no longer available."
  - The window holds one Undo entry: each successful `getBack` replaces it. `undoGetBack` removes it once it has run, and keeps it when it refuses, since nothing changed. Undo may then be tried again.
  - Saved ids last until the window closes.
- **Failures.** Step 1's refusals and git's errors reach the page as `BridgeReply(error)` gives them, as Switch's do.
- **The window closing** drops the Undo entry and the saved ids. A request whose window closed meanwhile replies `windowClosed`, as `screenshot` does.

```swift
case getBack(GetBackRequest, label: String), undoGetBack(id: String), saveCopy(commit: CommitHash, file: RepoPath?, name: String), revealSaved(id: String)
```

Example call site, on the page (step 3):

```js
const reply = await bridge.request('getBack', { head: { branch: head.ref, commit: head.hash }, source: hash, label, agentSession });
```

### The sheet

It is asked through `getBack`'s `ask`, as `confirm` asks Switch's questions: a sheet on the window, answered no when there's no window. It is built from `GetBackQuestion` and the request's `label`, in the window's vocabulary.

| `AppText` | Git terms | Plain words |
|---|---|---|
| `getBackAll` | Restore files from {label}? | Get back the version {label}? |
| `getBackAllDetail` | Tracked files in “{folder}” change to match this commit, staged. | The files in “{folder}” change to how they were in this version. |
| `getBackFile` | Restore {file} from {label}? | Get back {file} as it was in {label}? |
| `getBackFileDetail` | {file} changes to match this commit, staged. | {file} changes to how it was in this version. |
| `getBackSetsAside` | Uncommitted changes are stashed first, and Undo brings them back. | Changes not saved as a version yet are set aside first, and Undo puts them back. |
| `getBackButton` | Restore | Get Back |

- `getBackSetsAside` is added to the detail when `setsAside` is true. For the whole tree it is added even when false, so the user knows Undo exists.
- With `agentSession`, the detail adds "A Claude Code session is working in “{folder}”.", in both vocabularies.
- The buttons are `getBackButton` and Cancel, with Esc on Cancel.

### The Save panel

- It is shown as a sheet on the window, with `nameFieldStringValue` set to `name` and the file type taken from the name's extension.
- It asks before replacing, as `NSSavePanel` does.
- On OK, `saveCopy` runs:
  - **A version:** `saveArchive(commit, prefix:, to:)`. The prefix is the chosen file name without a final `.zip`, or the whole name when it doesn't end in `.zip`.
  - **A file:** `saveFile(commit, path:, to:)`.
- On success, the URL is recorded under a new saved id.

### Show in Finder

`revealSaved` calls `NSWorkspace.activateFileViewerSelecting` with the saved file's URL. A file deleted meanwhile fails with code `revealFailed` and the message "The saved file is no longer there."

## Verification

- **Tests first:**
  - `ModesTests`: the order, the defaults per mode, and a `modes.json` that turns `getBack` off in Product;
  - `BridgeRequestTests`:
    - each request decoded;
    - `label` empty or over 200 refused;
    - a `name` with `/`, NUL, empty, or over 255 bytes refused;
    - short hashes refused;
    - unknown keys refused, each naming its field;
  - `BridgeReplyTests`: each reply shape, including `stash: null`;
  - `tools.test.js` and `modes-model.test.js`: both tools named and described, in each mode's rows.
- **Commands:**
  - `swift test --filter ModesTests`, `--filter BridgeRequestTests`, `--filter BridgeReplyTests`, `--filter AppWordsTests` (its table tests cover the new texts);
  - `swift run make-fixtures`;
  - `node --test web/test/tools.test.js web/test/modes-model.test.js`;
  - `scripts/build.sh debug`, with no warnings in changed code.
- **Mock-mode review:** `settings.html?mock`. Actions lists Get this version back and Save a copy after Clean Up, on in Product and off in Engineering, with their descriptions.

## Docs

- **`docs/settings.md`:** after Get latest, add
  - **Get this version back:** "Get This Version Back… on a version's card and menu writes the folder's files as they were in it, and Get This File Back in a file's ⋯ menu writes one file. Changes not saved as a version yet are set aside first; Undo in the notice puts everything back while nothing has changed since. Getting the whole version back always asks first; a file asks only when it has unsaved changes or an agent works in the folder. Ignored files where the version writes stop it."
  - **Save a copy:** "Save a Copy… saves a version as a zip of its files, and Save a Copy of This File… saves one file, as the folder would hold them, to a place you pick. The folder and its versions don't change."

  The sentence on Product mode's tools gains both.
- **`CLAUDE.md`, Architecture, Heres:** after "the Settings window, …", add "Get back's confirmation sheet, the Save panel of Save a copy, and each window's Undo entry and saved files".
