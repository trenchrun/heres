# Step 6 — Commit details and the changed-files tree

## Goal

Selecting a commit shows its details and its changed files as a directory tree, with a parent selector for merges, in resizable panes whose splits are remembered per repo.

## Files affected

- `web/index.html`, `web/css/app.css` — the details and files panes, the splitters.
- `web/js/main.js` — wires commit selection to `commit` and `changes` requests (through `latest()`), and file selection to the diff pane's placeholder.
- `web/js/details-view.js` — the details pane.
- `web/js/file-tree.js` — `buildTree`.
- `web/js/files-view.js` — the tree view with the parent selector.
- `web/js/panes.js` — draggable splits stored in the repo prefs.
- `web/test/file-tree.test.js` — tests.

## Change surface

**Layout.** The log on the left; on its right, the details above the changed files; the diff below both at full width. The vertical split (log | right side) and the horizontal split (top | diff) are draggable and stored in the repo prefs as `splits` (`{ log, top }`, fractions of the window, clamped so no pane collapses below a minimum).

**Tree building**
```js
/** @typedef {{ type: 'dir', name: string, path: string, children: TreeNode[], fileCount: number }
            | { type: 'file', name: string, change: Change }} TreeNode */
export function buildTree(changes)  // → TreeNode[]

const roots = buildTree(parseChanges(data));
```
- A file sits under the directories of its new path (`path`).
- A directory with a single child directory and no files merges with it into one node named `a/b`.
- Directories come before files; each group is sorted by name, case-insensitively, then by exact name.
- `fileCount` counts the files below a directory.

**Details pane.** States: nothing selected ("Select a commit"); loading; error with the message; loaded:
- the full message (subject emphasized, body below, wrapped);
- author with date; the committer with date only when either differs from the author;
- the full hash with a Copy button (`copyText`);
- parents as short hashes; clicking one selects it in the log, clearing the search first when it is filtered out; disabled when it is outside the loaded commits;
- the refs pointing at the commit, labelled as in the log.

**Files pane**
```js
export function createFilesView(root, { onSelectFile })
// → { setCommit({ hash, parents }), setChanges(changes, parentIndex), select(path) }
```
- For a merge, a selector with one entry per parent ("Parent 1 · abcd1234"), first parent by default. Switching reloads `changes` against that parent. A root commit compares with `"empty"` and shows no selector.
- States: loading; error; "No changes" (empty commits, merges identical to the chosen parent); loaded tree.
- Each file row shows its status with a distinct letter and colour, its name, `old → new` for renames and copies, and +/− counts (or "binary"). Directories collapse and expand, show their file count, and start expanded.
- Click or ↑/↓ (when the pane has focus) selects a file and calls `onSelectFile(change, parent)`. When a commit's changes load, the previously selected path is selected again if present, else the first file.

## Verification

- `node --test web/test/file-tree.test.js`: files nest under their directories; a single-child directory chain merges (`src/app` when `src` holds only `app`); a directory with files doesn't merge; directories sort before files and names sort case-insensitively; `fileCount` counts nested files; a rename sits under its new path's directory.
- Mock-mode review: "Merge feature/a" shows the parent selector and different trees per parent; "Initial commit" has no selector; "Empty commit" shows "No changes"; the committer line appears only where it differs; splits survive a reload.
