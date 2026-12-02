# Step 2 — The page's data

## Goal

The page has the pure logic notes need, tested on a recorded note set:
- which notes are on what the window shows;
- where each goes;
- what the selection report says about the current note;
- whether a note keeps the open range;
- and how note text parses.

Mock mode can hand the page that set.

## Files affected

- `Sources/make-fixtures/main.swift`: `recordScripted` also writes `web/test/fixtures/scripted-notes.json`.
- `web/test/fixtures/scripted-notes.json` (new, generated): the mock note set.
- `web/js/markdown.js` (new): `parseMarkdown`.
- `web/js/notes.js` (new): `notesOn`, `notesByPane`, `placeNotes`, `noteLabel`, `isShowing`, `reportedNote`, `keepsRange`.
- `web/js/bridge.js`: the mock bridge's `?notes`.
- `web/test/markdown.test.js` (new), `web/test/notes.test.js` (new), `web/test/bridge.test.js`: the tests below.

## Change surface

### The mock note set

`recordScripted` builds a `NoteSet` (step 1) on `ScriptedRepo`'s commits, which it finds by subject as it does for the ranges. It writes the set's coded form to `web/test/fixtures/scripted-notes.json`. `scripted.json` doesn't change.

The line numbers come from the content `Sources/RepoBuilder/ScriptedRepo.swift` writes. "Edit main" changes `src/app/main.txt` at line 3 and line 16, in two hunks. Lines 9 and 10 fall between the hunks.

The title is "A tour of the scripted repo". The notes, in this order:

| # | On | File and lines | Placement it shows | Text shows |
|---|---|---|---|---|
| 1 | "Edit main" | — | details pane, on the commit | a paragraph and a bullet list |
| 2 | "Edit main" | `src/app/main.txt`, line 3 | under the added line | inline code and bold |
| 3 | "Edit main" | `src/app/main.txt`, line 3 | stacked after note 2 | italic |
| 4 | "Edit main" | `src/app/main.txt`, old line 3 | under the removed line, in the old column | a numbered list |
| 5 | "Edit main" | `src/app/main.txt`, lines 5–9 | under line 6, the last one shown | — |
| 6 | "Edit main" | `src/app/main.txt`, lines 9–10 | top of the diff, not in the diff | — |
| 7 | "Edit main" | `README.md` | details pane, a file the commit doesn't change | — |
| 8 | range "Rename util" → "Empty commit" | `src/app/main.txt`, line 21 | under the added line; opens the range | a fenced code block |
| 9 | "Copy main" | `src/app/copy.txt` | top of the diff, a file note; keeps the range | — |
| 10 | "Binary and LFS" | `assets/logo.png`, line 1 | top of the diff, no rows; keeps the range | — |
| 11 | "Large file" | `big.txt`, lines 2000–2002 | top until the diff is shown, then under line 2002 | a paragraph long enough to wrap |
| 12 | working-tree range from "Rename util" | `src/helpers.txt`, line 1 | under the added line; replaces the range | — |
| 13 | uncommitted | `src/app/main.txt`, line 3 | under the added line; closes the range | a heading, a link, a quote and an HTML tag, shown as typed |

### Markdown

```js
/** @typedef {{ text: string, code?: true, strong?: true, em?: true }} Run */
/** @typedef {{ type: 'paragraph', lines: Run[][] } | { type: 'list', ordered: boolean, start: number, items: Run[][][] } | { type: 'code', text: string }} Block */

/** Parses note text into blocks: paragraphs with their line breaks, one-level lists and fenced code; other Markdown stays as text. */
export function parseMarkdown(text)
```

```js
const blocks = parseMarkdown(note.text);
```

The rules, in order:
1. `\r\n` and `\r` read as `\n`.
2. **Fences.** A line that starts with three backticks, after up to three spaces, opens a code block. The block ends at the next such line, or at the end of the text. Its lines are kept verbatim, and the opening fence's info string is dropped.
3. **Blank lines** separate blocks.
4. **Lists.**
   - A line starting with `- `, `* ` or `+ ` starts a bullet item. A line starting with digits followed by `. ` or `) ` starts a numbered item.
   - Consecutive items with the same kind of marker form one list. A numbered list starts at its first item's number.
   - A line indented by two or more spaces continues the item above it, indentation removed. That includes a line holding a nested marker, which stays as text.
   - A blank line between items of the same kind keeps the list going.
5. **Paragraphs.** Any other line belongs to a paragraph, and each line stays a line of it.
6. **Inline,** within one line:
   - A run of backticks opens a code span, which the next run of the same length closes. The content stays verbatim.
   - `**` and `__` toggle strong; `*` and `_` toggle emphasis.
   - An `_` with a letter or digit on both sides is text, as in `snake_case`.
   - A marker left unclosed at the end of the line is text.
   - Runs carry the flags that apply to them, so strong and emphasis nest.
7. **Everything else stays as typed:** headings, links, images, quotes, tables, HTML and escapes.

### Notes

The page numbers a set's notes from 1 when it arrives. A note here is a coded note from step 1, with that `number` added.

```js
/** @typedef {{ number: number, commit?: string, uncommitted?: true, base?: string, file?: string, lines?: { side: 'old' | 'new', start: number, end: number }, text: string }} Note */
/** @typedef {{ kind: 'commit', hash: string, parent: string, firstParent: string } | { kind: 'uncommitted' } | { kind: 'range', base: string, head: string | null }} Shown */

/** Returns the notes on what the window shows, in set order: a commit against its first parent, the uncommitted changes, or a range. */
export function notesOn(notes, shown)

/** Sorts notes into the details pane's (no file, or a file the changes don't list) and each listed file's, matched by path or old path. */
export function notesByPane(notes, changes)   // → { details: [{ note, unchanged }], byFile: Map<path, Note[]> }

/** Places a file's notes in its diff: at the top, or under the row of the last line each one's diff shows; `rows` is false when it shows no rows. */
export function placeNotes(file, notes, rows)   // → { top: [{ note, inDiff }], under: Map<`${hunk}:${index}`, [{ note, side }]> }

/** Names where a note is, for its card. */
export function noteLabel(note, { placement, kind, inDiff })   // placement: 'details' | 'top' | 'under'

/** Whether the window shows what a note is on: its place, and its file when it has one, matched by path or old path. */
export function isShowing(note, shown, file)   // file: { path, oldPath } | null

/** The report's note: the current note's number, count and text while the window shows what it is on, or null. */
export function reportedNote(notes, current, shown, file)

/** Whether showing a note keeps the open range: true for a note on a commit, without a base, that the range's log has loaded. */
export function keepsRange(note, { range, isLoaded })
```

```js
const { details, byFile } = notesByPane(notesOn(state.notes.notes, shown), changes);
```

- **`notesOn`** decides which notes are on what is shown:
  - A commit: a note with that `commit` and no `base`, while `parent` is `firstParent` (the commit's first parent, or `"empty"` for a root commit).
  - The uncommitted changes: a note with `uncommitted` and no `base`.
  - A range: a note with the same `base`, and either the range's `head` as `commit`, or `uncommitted` for a working-tree range.
- **`notesByPane`** lists a note in `details` when it has no file, or when no change's path or old path is its file. `unchanged` is true in the second case. `byFile` is keyed by the change's path.
- **`placeNotes`:**
  - With `rows` false, every note goes to `top`, in order, with `inDiff` true.
  - A note without lines goes to `top` with `inDiff` true.
  - A note with lines finds its positions with `targetPositions` (`web/js/diff-selection.js`). It goes under the last position, with its side, or to `top` with `inDiff` false when none are shown.
  - `top` and each `under` list keep the set's order.
- **`noteLabel`'s cases,** with "–" between line numbers:
  - Lines: "Line 3", "Lines 40–58", "Old line 3", "Old lines 5–9".
  - Lines at the top with `inDiff` false: the same followed by ", not in the diff".
  - A file note: "File".
  - In the details pane without a file: "On this commit", "On the uncommitted changes" or "On this range", by `kind`.
  - In the details pane with an unchanged file:
    - for a commit, "`<file>`, which this commit doesn't change";
    - for the uncommitted changes, "`<file>`, which has no uncommitted changes";
    - for a range, "`<file>`, which this range doesn't change".
    - The lines follow when it has them.
- **`isShowing`** is true when `notesOn` would list the note for `shown`, and the note has no file or its file matches `file` by path or old path.
- **`reportedNote`** returns `{ number, count, text }` for the current note while `isShowing` holds for it, and null otherwise or when there is no current note.
- **`keepsRange`** is true when a range is open, and the note has a `commit` and no `base`, and `isLoaded(commit)` holds. While a range is open, the log lists only the range's commits.

### Mock bridge

- `?notes` makes the first `takeNavigation` reply `{ notes: <the set> }`. The set is read from `test/fixtures/<set>-notes.json`, then `dev-fixtures/<set>-notes.json`, where `<set>` is the `mock` set's name. Later `takeNavigation` calls return `{}`, as for `?navigate`.
- When no file exists, the reply fails with `invalidFixtures`, naming the files looked for.
- `?notes` with `?navigate` fails with `invalidRequest`: "Use ?navigate or ?notes, not both."

## Verification

- `swift run make-fixtures`: writes `scripted-notes.json`, and `git diff web/test/fixtures/scripted.json` is empty.
- `node --test 'web/test/**/*.test.js'`, with new tests:
  - **`markdown.test.js`:**
    - one test per rule: a fence, an unterminated fence, the info string dropped, blank-line blocks, bullet and numbered lists with their start, a continuation line, a nested marker kept as text, a blank line inside a list, paragraph line breaks;
    - code spans of one and two backticks, with `*` inside;
    - strong, emphasis, and the two nested; `snake_case`; an unclosed marker;
    - a heading, a link and HTML kept as typed.
  - **`notes.test.js`,** on `scripted-notes.json` and the patches and changes in `scripted.json`:
    - `notesOn` for "Edit main" against its first parent lists notes 1–7, and lists none against another parent; it lists note 8 only in the commit range, note 12 only in the working-tree range, and note 13 only in the Uncommitted mode;
    - `notesByPane` for "Edit main" puts notes 1 and 7 in `details`, 7 marked unchanged, and notes 2–6 under `src/app/main.txt`;
    - `placeNotes` on "Edit main"'s `src/app/main.txt` patch:
      - notes 2 and 3 under the added line 3, in that order;
      - note 4 under the removed line 3, on the old side;
      - note 5 under line 6;
      - note 6 at the top, not in the diff;
      - with `rows` false, all at the top;
    - `noteLabel`, one case each: single line, range, old side, not in the diff, file, details on the commit, details unchanged with lines;
    - `isShowing`: true for note 2 on "Edit main" with `src/app/main.txt` shown, and for note 1 with any file or none; false for note 2 with another file, and on another commit;
    - `reportedNote`: the current note's fields while it is showing; null while it isn't, and with no current note;
    - `keepsRange`: true for note 9 with the commit range open and "Copy main" loaded; false with no range, for a note with a base, and for a commit not loaded.
  - **`bridge.test.js`:**
    - `?mock&notes` replies the set once, then `{}`;
    - a missing notes file fails naming the files;
    - `?notes` with `?navigate` fails.

## Left to later steps

- Drawing the bar and cards, stepping, and reporting `note`: step 3.
