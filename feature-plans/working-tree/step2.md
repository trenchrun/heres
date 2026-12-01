# Step 2: The page's data for the uncommitted changes

## Goal

The scripted repo ends with a dirty working tree, and its uncommitted changes are recorded into the fixtures. The pure modules turn them into the changes the page shows, classify their diffs with the working side, and decide Follow HEAD's step and the details text. The mock bridge can show a clean tree and a failed read.

## Files affected

- `Sources/RepoBuilder/ScriptedRepo.swift`: a dirty working tree after the last commit.
- `Sources/make-fixtures/main.swift`: records `uncommitted`, and each change's diff and blobs.
- `web/test/fixtures/scripted.json`: regenerated.
- `web/js/parse.js`: `parseUncommitted`, `parseWorking`.
- `web/js/diff-model.js`: the working side in `classify`; the blob ids of an uncommitted change.
- `web/js/uncommitted.js` (new): Follow HEAD's step, the details summary, the toggle's state.
- `web/js/bridge.js`: the mock's `?clean` and `?uncommittedError`.
- `web/test/helpers.js`: a helper returning a recorded uncommitted change with its diff, `working` and blobs.
- `web/test/parse.test.js`, `web/test/diff-model.test.js`, `web/test/uncommitted.test.js` (new), `web/test/bridge.test.js`.

## Change surface

### The scripted repo's working tree

After `Empty commit`, with no new commits, so the commit fixtures stay byte-identical. It holds, using step 1's RepoBuilder helpers:
- an unstaged word edit of a text file;
- a file edited and staged, then edited again on another line;
- a staged move with `git mv`;
- an unstaged deletion, and a staged deletion;
- a mode change;
- `assets/logo.png` with different bytes;
- `models/hull.lfs.bin` replaced by a pointer with another oid and size;
- a conflicted file;
- a stat-dirty unchanged file, which must not be listed;
- untracked: a text file in a new folder, a file with a NUL byte, an empty file, a text file over 3,000 lines, a symlink, and a repository in a folder;
- a file ignored through `.git/info/exclude`, which must not be listed.

### Recording

`recordScripted` records `uncommitted`, then for each change the requests the page makes:
- for each raw entry in `diffIndex`: `uncommittedDiff {parent, path, oldPath?}`, with `parent` the recorded `head`, or `"empty"`, and `blobs {ids: [oldBlob]}` when the old side is an object and not a submodule;
- for each `?` record in `status` not ending in `/`: `untrackedDiff {path}`.

Raw entries are parsed with the existing `Change.parse`, since `diff-index` prints `diff-tree`'s format. It still fails on any failed request.

### Parsers (`parse.js`)

```js
/** Merges `status` and `diffIndex` into the uncommitted changes against `head`: diff-index's entries for the paths status lists, then status's untracked paths. */
export function parseUncommitted({ head, status, diffIndex }) // → { head: string | null, changes: UncommittedChange[] }

/** Reads a diff request's `working` output: the working file's size and LFS pointer, or null when it is absent or not a regular file. */
export function parseWorking({ working }) // → { size: number, lfs: { oid, size } | null } | null

const { head, changes } = parseUncommitted(await bridge.request('uncommitted'));
```

`UncommittedChange` has `parseChanges`' fields, plus `untracked`, `conflicted` and `repository` booleans.

The merge rule:
1. `head`: empty is null. Otherwise it must be one 40 or 64 hex hash and a newline.
2. `status` records:
   - `1 …` and `u …` name tracked paths; `u` also marks the path conflicted.
   - `? <path>` names an untracked path.
   - Any other record (`2`, `!`, `#`) is malformed: the parser throws, naming what was expected.
3. `diffIndex` parses as in `parseChanges`, sharing its entry parsing. The one difference: a raw entry without a numstat entry is allowed here (a stat-dirty file); a numstat entry without a raw entry is still malformed.
4. A raw entry is kept when its path, the new path for a rename or copy, is a tracked status path. It takes its counts from numstat, and is conflicted when that path had a `u` record. A tracked status path with no raw entry (added, then deleted from the working tree) shows nothing.
5. Each untracked path becomes a change with status `A`, `oldPath` null, `oldMode` `000000`, `newMode` null, both blobs null, counts null and `untracked` true. A path ending in `/` is a repository: its path without the slash, and `repository` true.

`parseWorking`:
- empty output is null;
- otherwise the first line must be a decimal size, or it is malformed;
- the content after it, present only for sizes up to 1,024, is read with the existing LFS pointer reader.

### Diff model (`diff-model.js`)

```js
/** Returns the ids of an uncommitted change's blobs for the `blobs` request: its old side, when that is an object and not a submodule commit. */
export function uncommittedBlobIds(change)

/** …existing doc; `working`, given for an uncommitted change, is the new side in place of the new blob: a `parseWorking` result. */
export function classify(change, file, blobs, rawSize, working = undefined)
```

With `working` given, an LFS old side and a working file that isn't a pointer give the `lfs` state with the new side `{ size, oid: null }`. A working pointer gives its own oid and size. A deleted file (`working` null) has no new side. A binary takes its new size from `working`.

### Mode decisions (`uncommitted.js`)

```js
/** Whether the mode turns on after a load: Follow HEAD on, the mode off, changes going from none to some, and HEAD (or nothing, without commits) selected. */
export function followUncommitted({ enabled, mode, previousCount, count, selected, head }) // → boolean

/** The details pane's text: what the changes are compared with, and their counts. */
export function uncommittedSummary({ head, branch, changes }) // → { base: string, counts: string }

/** The toolbar toggle's badge, tooltip and warning for the latest load, or for its error. */
export function toggleState({ changes, error }) // → { badge: string, title: string, warning: boolean }
```

- `followUncommitted` is false on the window's first load (`previousCount` null), which keeps the log's own selection.
- `uncommittedSummary` examples:
  - `base`: "Compared with HEAD a1b2c3d on main", "Compared with HEAD a1b2c3d, detached", "Compared with an empty tree: no commits yet".
  - `counts`: "3 changed files · 1 untracked · 1 conflicted" (zero parts left out), "No uncommitted changes".
- `toggleState`:
  - `badge`: the file count, empty for none.
  - `title`: "3 uncommitted changes", or the error's message with `warning` true.
  - Before the first load, `changes` is null: no badge, title "Uncommitted changes".

### Mock bridge

The recorded kinds replay as before. Two overrides:
- `?clean` answers `uncommitted` with the recorded `head` and empty `status` and `diffIndex`.
- `?uncommittedError` fails `uncommitted` with the `timeout` code and `BridgeReply`'s timeout message.

## Verification

- `swift run make-fixtures` writes `web/test/fixtures/scripted.json`. `git diff web/test/fixtures` shows only added requests (`uncommitted`, `uncommittedDiff`, `untrackedDiff`, and new `blobs` keys), no changed reply. A second run writes it identically.
- `swift test` still passes.
- `node --test 'web/test/**/*.test.js'`, tests first:
  - **`parse.test.js`:**
    - `parseUncommitted` on the fixture: each kind above once with its status and counts; the move once as `R`; the doubly edited file once; the conflict flagged; the untracked entries, with null counts and the repository without its slash; the stat-dirty and ignored files absent; `head` the recorded HEAD.
    - Malformed `head`, a `2` or `!` record, and a numstat entry without a raw one throw.
    - `parseWorking` on recorded outputs: the pointer, a size only, empty, and malformed input.
  - **`diff-model.test.js`:** `classify` with `working` for the recorded LFS file (`lfs`, HEAD's pointer size → the working size), the PNG (`binary` with both sizes), the deletion (no new side), and a working pointer. `uncommittedBlobIds` for a tracked change, an untracked change and a submodule.
  - **`uncommitted.test.js`:** `followUncommitted` cases:
    - turns on: 0 → n with HEAD selected; nothing selected in a repo without commits;
    - stays off: first load, mode on, another commit selected, Follow HEAD off, n → m.
    - `uncommittedSummary` and `toggleState` strings for each case above.
  - **`bridge.test.js`:** `?clean` and `?uncommittedError` replies, and the recorded `uncommitted` reply replayed.

## Left to later steps

The views and wiring (step 3), the `worktree` event from the app and navigation (step 4).
