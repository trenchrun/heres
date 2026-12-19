# Step 3 — Kept notes in the window

## Goal

The window shows the notes agents keep with a version. They appear:

- in the commit pane, or in the expanded timeline card in Product mode;
- in the diff and the one scroll, where walk-through notes go.

Each note shows its image, which opens at full size, and a marker on the timeline card counts them. A set kept while the window is open appears at once.

## Files affected

| File | Change |
|---|---|
| `web/js/version-notes.js` | `markLabel` |
| `web/js/notes-view.js` | `keptNoteCard`, the set heading, the unreadable line, and `createImageViewer` |
| `web/js/details-view.js` | `setVersionNotes`: the kept block, before the walk-through notes, in both layouts |
| `web/js/diff-view.js` | The card builder draws kept notes' cards; the constructor takes `keptImages` |
| `web/js/changes-scroll-view.js` | Passes `keptImages` to its sections' diff views |
| `web/js/timeline-view.js` | `setMarks`: the marker on cards |
| `web/js/main.js` | Loading marks, a shown commit's sets and images; placing kept notes; the `versionNotes` event; the viewer |
| `web/js/words.js` | The `versionNotes` group, in both vocabularies |
| `web/js/modes-model.js` | The Notes tool's description |
| `web/css/app.css` | Kept cards, images, the marker and the viewer |
| `web/test/version-notes.test.js` | `markLabel` |
| `docs/settings.md` | The Notes tool and where kept notes show |
| `docs/development.md` | The `app` set's kept notes and `?versionNoteImageError` |

## Change surface

### Data flow in `main.js`

- **State:**
  - the marks, a `Map` from commit to `Mark`, or null before they load;
  - each commit's sets, once loaded;
  - each image's data URL, by `imageKey`, kept for the window's life.
- **Marks load:**
  - when the page first loads its repository;
  - on the `versionNotes` event;
  - when the Notes tool turns on.

  A failed load shows the failure notice "Your agent's notes couldn't be loaded: {error}" once per failure, and leaves the marks as they were.
- **Sets load** when a marked commit is shown, compared with its first parent. The event drops every commit's sets and reloads the shown one's. A failed load shows the same text in the details, in place of the kept block.
- **Placement.** The shown commit's `keptNotes(sets)` go before the walk-through notes into the existing `notesOn` and `notesByPane`.
  - The details entries that are kept go to `details.setVersionNotes(detailsGroups(sets, entries), kind)`. The others go to `details.setNotes` as today.
  - Each file's list, kept and walk-through together, goes to `diff.setNotes` and the one scroll's cards. There `placeNotes` and each file view's existing placement put kept cards where they'd put a walk-through note.
  - `noteCount()`, the notes bar, stepping, `revealNote` and the report's `note` count walk-through notes only.
- **With the Notes tool off,** nothing kept is loaded or shown, and no marker shows.

### Views

```js
/** Builds a kept note's card: its label, its text and its image, which `images.load` fetches and a click opens with `images.open`. */
export function keptNoteCard(note, { label, images, words })
/** A full-size image over the page, closed by Esc or a click. */
export function createImageViewer(root) // → { open(url, alt), close() }
```

- **`images`** is `{ load(note) → Promise<string>, open(url, alt) }`. `main.js` creates it once: `load` requests `versionNoteImage` and caches its data URL, and `open` is the viewer's. The details view, the diff view and the one scroll take it as `keptImages`.
- **A kept card's states:**

  | State | Shows |
  |---|---|
  | No image | the label and the text |
  | Loading | the label, the text, and a placeholder where the image will go |
  | Shown | the image scaled to the card's width, never upscaled, then the text; a click opens the viewer |
  | Failed | the label, the text, and "The picture couldn't be loaded: {error}" |

  The current-note highlight and `revealNote` leave kept cards out. Clicking a kept card selects nothing.
- **The details' kept block** (`setVersionNotes(groups, kind)`) is the same in the commit pane and the timeline card. Each group shows:
  - a set: its heading, its title or "Notes from your agent", then "kept {time}" in the log's date format, then its notes' cards, labelled by `noteLabel` with the details placement;
  - an unreadable set: one line, "A note set couldn't be read: {error}".

  An empty list removes the block.
- **The timeline marker** (`setMarks(labels)`) takes a `Map` from hash to `markLabel`'s `{text, title}`.
  - A card whose commit is in the map shows the text in its head, with the title as its tooltip, in a range's column too.
  - The unsaved changes' card never gets one.
  - It redraws only the cards' markers.
- **The viewer:**
  - It shows the image at its own size, scaled down to fit the window, over a dimmed page.
  - Esc or a click anywhere closes it. Focus returns to where it was.
  - While it's open, the page's other shortcuts don't run.
- **`markLabel(mark, words)`** → `{text, title}` or null:

  | Notes | Unreadable | Text |
  |---|---|---|
  | 1 | any | "1 note" |
  | n > 1 | any | "{n} notes" |
  | 0 | > 0 | "Unreadable notes" |
  | 0 | 0 | null |

  The title is `words.versionNotes.markTitle`.

### Words

These go in `versionNotes`, the same in both vocabularies except where two are given:

| Key | Git terms | Plain words |
|---|---|---|
| `heading` | Notes from your agent | — |
| `kept` | kept {time} | — |
| `mark`, `markOne`, `markUnreadable` | {count} notes, 1 note, Unreadable notes | — |
| `markTitle` | Notes your agent kept with this commit | Notes your agent kept with this version |
| `imageFailed` | The picture couldn't be loaded: {error} | — |
| `unreadable` | A note set couldn't be read: {error} | — |
| `loadFailed` | Your agent's notes couldn't be loaded: {error} | — |
| `imageAlt` | A picture from your agent | — |

### Settings

The Notes tool's description becomes "An agent's notes: the notes bar, the notes in the panes, the notes agents keep with versions, and Previous Note and Next Note."

## Verification

- `node --test web/test/version-notes.test.js`: `markLabel` in each row of its table, in both vocabularies.
- `node --test 'web/test/**/*.test.js'`. The words test checks that both vocabularies have the new keys.
- **Mock-mode review** in Safari, on the `app` set's recorded kept notes (`web/test/fixtures/app.json`):
  - `?mock=app&mode=product`:
    - "Friendlier renewal reminder" shows "3 notes" and "Add German translations" shows "1 note", with their tooltips.
    - Expanding "Friendlier renewal reminder":
      - the card holds the "Renewal reminder" set, with the screenshot note and the checks note;
      - then the unreadable set's line.
    - The example email note sits under the subject's text in `server/reminders.py`'s Shown text section.
    - Clicking the screenshot opens the viewer, and Esc closes it.
  - `?mock=app`: the commit pane shows the same block. The email note sits under its line in the line diff, unified and split, with the rows still aligned and line selection unchanged.
  - `?mock=app&mode=product&notes`:
    - walk-through notes and kept notes together, the kept block first;
    - stepping and the bar's count ignore kept cards;
    - a walk-through note's card is still highlighted as current.
  - `?mock=app&versionNoteImageError`: both images show the failed line.
  - With the Notes tool off in Settings, no marker or kept card shows.
  - The plain and git words.
- **Launch, asked first** (`--launch` approves it):
  1. Open a scratch repository with two commits.
  2. Run `swift run heres-cli notes --keep` there with a PNG, on HEAD. The marker and the card appear without a refresh.
  3. Keep a second set and see it added.
  4. Check the scratch repository in both modes through View ▸ Mode.
  5. Afterwards, set the repository back to the default mode, and delete its folder under `version-notes/` in Heres' Application Support folder.

## Left to later steps

- The Version notes switch and `keep_notes`: step 4.
- The instruction that asks agents for kept notes: step 5.
