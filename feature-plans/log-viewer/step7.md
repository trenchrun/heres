# Step 7 — Diff view

## Goal

Selecting a file shows its diff, unified or side-by-side, with the changed words highlighted, and a dedicated state for binary, LFS, mode-only, submodule, empty, unchanged-rename and large diffs.

## Files affected

- `web/js/diff-parse.js` — `parsePatch`.
- `web/js/word-diff.js` — `tokenize`, `diffTokens`, `pairLines`.
- `web/js/diff-model.js` — `classify`, `unifiedRows`, `splitRows`.
- `web/js/diff-view.js` — renders the states and rows, the layout toggle, the large-diff gate.
- `web/js/main.js` — wires file selection to `fileDiff` (and `blobs` for binary changes) through `latest()`; the `toggleDiffLayout` command.
- `web/index.html`, `web/css/app.css` — the diff pane.
- `web/test/diff-parse.test.js`, `web/test/word-diff.test.js`, `web/test/diff-model.test.js` — tests.

## Change surface

**Parsing**
```js
/** @typedef {{ kind: ' '|'-'|'+', text: string, oldLine: number|null, newLine: number|null, noNewline: boolean }} Line */
/** @typedef {{ header: string, oldStart: number, oldCount: number, newStart: number, newCount: number, lines: Line[] }} Hunk */
/** @typedef {{ oldPath: string|null, newPath: string|null, oldMode: string|null, newMode: string|null,
               binary: boolean, submodule: boolean, hunks: Hunk[] }} FilePatch */
export function parsePatch(text)  // → FilePatch[]

const file = parsePatch(data.diff).find((f) => f.newPath === change.path) ?? null;
```
- Handles `diff --git` headers, mode lines, `new file`, `deleted file`, `rename from/to`, `copy from/to`, `similarity index`, `Binary files … differ`, `Subproject commit` lines, hunk headers with an optional section name, and `\ No newline at end of file` (sets `noNewline` on the preceding line).
- The patch can hold more than one file (a copy's source path is in the pathspec); the view takes the entry whose `newPath` (or `oldPath`, for a deletion) is the selected path.
- A malformed hunk header or a hunk whose line counts don't match throws, naming what was expected.

**Classification**
```js
export function classify(change, file, blobs, rawSize)
// → { state: 'submodule'|'lfs'|'binary'|'modeOnly'|'unchangedRename'|'empty'|'large'|'text', ...details }
```
Checked in this order:
1. `submodule`: mode `160000` on either side; details: old and new commit.
2. `lfs`: either blob is an LFS pointer; details: old and new LFS sizes and short oids.
3. `binary`: `binary` set; details: old and new blob sizes.
4. `modeOnly`: no hunks and the modes differ; details: the modes.
5. `unchangedRename`: a rename or copy with similarity 100 and no hunks.
6. `empty`: an added or deleted file with no hunks.
7. `large`: more than 3,000 diff lines or more than 1 MB of raw diff; shows the counts and a "Show diff" button that renders it as `text`.
8. `text`.

**Words and pairing.** The pairing rule is the decision:
1. A change block is a maximal run of `-` lines followed by `+` lines within a hunk.
2. Pair the k-th removed line with the k-th added line, for k below the shorter run's length. Unpaired lines get no word highlights.
3. Tokens: runs of letters, digits and `_` (Unicode-aware), runs of whitespace, and any other single character.
4. For each pair, compute the token diff (Myers, shortest edit script). Similarity is 2 × unchanged characters ÷ (old length + new length). Below 0.4, the pair gets no word highlights.
5. Skip word diffs for lines over 1,000 characters and blocks over 200 lines.
```js
export function tokenize(text)               // → string[]
export function diffTokens(oldText, newText) // → { old: [start, end][], new: [start, end][], similarity }
export function pairLines(hunk)              // → Map<lineIndex, { pair: lineIndex, ranges: [start, end][] }>
```

**Rows**
```js
export function unifiedRows(file)  // → [{ type: 'hunk', header } | { type: 'line', line, ranges }]
export function splitRows(file)    // → [{ type: 'hunk', header } | { type: 'pair', left: {line, ranges}|null, right: {line, ranges}|null }]
```
In split rows, context lines fill both sides; within a change block, row k holds removed line k on the left and added line k on the right, with `null` filler on the shorter side.

**View.** A header with the path (`old → new` for renames and copies), the status, the +/− counts, and the layout toggle. The layout is stored in the global prefs (`diffLayout`, default `unified`); the toggle and the `toggleDiffLayout` command switch it. Unified shows old and new line numbers; split shows each side's line numbers. Text is monospaced and selectable; long lines scroll horizontally, not wrap. States: nothing selected ("Select a file"); loading; error; and each classification above.

## Verification

- `node --test web/test/diff-parse.test.js`, on the scripted fixtures: "Edit main" gives hunks with correct line numbers; "Rename util" gives `rename from/to` paths and a hunk; "Binary and LFS" marks `assets/logo.png` binary; "Make script executable" gives modes and no hunks; "Large file" parses 4,000 added lines; the copy's patch holds two files and the lookup picks the copy; `\ No newline` sets `noNewline`; a corrupt hunk header throws.
- `node --test web/test/word-diff.test.js`: `tokenize` splits words, whitespace and punctuation, keeping `naïve` whole; `diffTokens` on `let total = a + b` → `let total = a + c` marks only `b`/`c`; unrelated lines fall below 0.4; equal runs pair index by index and the extra lines stay unpaired; a 1,001-character line gets no ranges.
- `node --test web/test/diff-model.test.js`: each classification from a fixture (the LFS pointer change → `lfs` with sizes 12345 → 23456; `assets/logo.png` → `binary`; mode change → `modeOnly`; an empty added file → `empty`; `big.txt` → `large`), in the stated precedence; `splitRows` fills the shorter side with `null`.
- Mock-mode review: unified and side-by-side on "Edit main", including the whitespace-only line; the toggle survives a reload; every non-text state renders.
