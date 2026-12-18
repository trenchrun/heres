# Step 5 — Notes, comments and the summary

## Goal

In code and translation files, notes and comments without a quote sit under the text or row that holds their line. When no text holds it, they go to the top with their lines, instead of under an unrelated text. The version's summary counts code files and names translation files. Agents learn how to find a quote from code or a translation file, and the docs describe the two tools.

## Files affected

| File | Change |
|---|---|
| `web/js/prose-comments.js` | `itemShowingRow`, and `placeProseComments`' `exact` option |
| `web/test/prose-comments.test.js` | The exact rule, on small items and the `app` set |
| `web/js/diff-view.js` | Code and translation documents place notes and comments by the exact rule |
| `web/js/changes-summary.js` | The `translations` and `code` groups |
| `web/test/changes-summary.test.js` | Their phrases, and the `app` set's commits |
| `web/js/words.js` | `summary.translations` and `summary.code`, in both vocabularies |
| `plugin/skills/heres/rendered.md` | Quotes from code and translation files |
| `docs/settings.md` | The two tools, the chooser's list, and code files in What changed |
| `README.md` | Shown text and translations in Product mode, and comments on them |
| `docs/modes-roadmap.md` | Software that isn't a website: translation files' view and the formats read |

## Change surface

### Placement (`prose-comments.js`)

```js
/** The index of the item whose rows hold a hunk row, or null when none does; folds aren't items here. */
export function itemShowingRow(items, row) // → number | null

/** A prose file's comments, then those from older versions found on new; with `exact`, a comment without a quote no item holds goes to the top. */
export function placeProseComments(items, file, comments, rows, older = [], { exact = false } = {})

const placed = placeProseComments(model.items, file, comments, rows, olderOnes, { exact: docKind === 'code' || docKind === 'translations' });
```

This is a decision, as the summary's "Placement in code and translations" states:

1. A comment with a quote is found as now, so where it sits doesn't change.
2. With `exact`, a comment without a quote, which `placeComments` places under a row, sits beside the item `itemShowingRow` gives for that row.
3. When that's null, it goes to `top` with its `located`. Its card names its lines, since `commentLabel` at the top labels by `comment.lines`.
4. Without `exact`, line comments sit beside the nearest item before, as now.

### Notes (`diff-view.js`)

- **The finder:** for a prose document of `docKind` `'code'` or `'translations'`, `renderProse` gives `cardsUnder` a finder built on `itemShowingRow`, and passes the document's top list to `cardsUnder`.
  - A note on a row no item holds goes to the top.
  - Its entry keeps `inDiff: true`, so its card names its lines rather than saying they're not in the diff.
- **Comments** are placed with `{ exact: true }` for the same two kinds.
- **Other prose documents** keep `itemAtRow`.

### The summary (`changes-summary.js`)

- `GROUPS` gains `code: 'code'` and `translations: 'translations'`, and `NAMED` gains `translations`.
- **Phrase order:** documents, presentations, tables, notebooks, settings files, translation files, images, code files, other files.
- **The phrases:**
  - one file of any group: `{name} {status}`, as now;
  - two translation files: `two`, as now;
  - more translation files: `summary.translations`, "{name} and {count} other translation files {status}";
  - two or more code files: `summary.code`, "{count} code files {status}".

  The plain-words texts are the same.

### The skill (`rendered.md`)

- **The opening sentence** lists text selected in a code file's or a translation file's view among the rendered views.
- **A bullet under "Finding the passage":**
  - a quote from a code file holds the text of string literals or JSX text, as the app shows it: escapes decoded, an interpolation as its expression, such as `name` for `\(name)` or `${name}`;
  - texts on one line are separated by a line break;
  - a translation file's quote is the text of one or more rows, the key cell included when it was selected;
  - search the words between interpolations, and the `lines`, which hold the literal or the row.

The file stays under the references' cap that `SkillTests` checks.

### Docs

- **`docs/settings.md`:**
  - **A section "Shown text and Translations view"** covering:
    - the files of each tool;
    - what a text shows: escapes, interpolations, specifiers, and texts sharing a line;
    - which literals count, in short: logs, keys, compared values, class names and code-like words are left out;
    - the code line and Show the code;
    - the empty states, unreadable files, and the size limits;
    - the table's columns;
    - comments, Undo this and Keep this, and notes' placement;
    - that both are on in Product mode.
  - **The chooser's list:** code files offer Diff (Code) and Text, and translation files Diff (Lines) and Text.
  - **What changed:** code sections show their texts.
- **README:** Product mode's list gains code files as the text people see in them, and translation files as their texts beside their keys. The notes and reviews item gains comments on shown text.
- **`docs/modes-roadmap.md`,** in Software that isn't a website:
  - "translation files as tables of text" becomes "translation files as their texts beside their keys";
  - the heuristic's bullet names the formats read: `.strings`, `.xcstrings` and Android's `strings.xml`.

## Verification

- **`node --test 'web/test/**/*.test.js'`:**
  - `prose-comments.test.js`:
    - `itemShowingRow` on unchanged, changed, added and removed items, and a row between items (null);
    - `placeProseComments` with `exact`:
      - a line comment on a text's line sits beside it;
      - a line comment on code between texts goes to the top;
      - an outdated line comment goes to the top as now;
      - quote comments are unchanged;
    - without `exact`, the nearest-item rule is unchanged.
    - On the `app` set, at "Friendlier renewal reminder" in `RenewalView.swift`, `app-notes.json`'s two notes place by the same finder: the first under the reminder's item, the second not held by any item.
  - `changes-summary.test.js`:
    - **On the `app` set:**
      - "Friendlier renewal reminder" gives "4 code files changed";
      - "Add German translations" names `Localizable.xcstrings` among three translation files;
      - "Rename the quote button" gives translation files and `Pricing.tsx` in that order;
      - "Refactor the price calculation" gives "2 code files changed".
    - **On a list of small changes:** one code file is named, and the groups come in order.
    - **On the existing sets:** their phrases are unchanged, except the `book` set's `build.js`, now a code file.
- **`swift test`:** `SkillTests` covers the references' caps.
- **Mock-mode review of `?mock=app&mode=product&notes`:**
  - **Stepping through the notes:**
    - note 1 sits under the reminder's text;
    - note 2 sits at the top of `RenewalView.swift`'s section, labelled with its lines;
    - note 3 sits under the German `renew_button` row;
    - note 4 sits at the top of `api.ts`, above "The text people see didn't change.";
    - note 5 sits at the top of `Localizable.xcstrings`.
  - **Comments:**
    - a comment on selected text in a code section sits in the margin with its quote highlighted;
    - Undo this on a changed translation row adds a draft whose card quotes the new text;
    - after choosing Diff, a line comment on code without text shows under its rows. Choosing Text again moves it to the top.
  - The selected version's summary line reads as the tests expect.
- **Launch, asked first,** of the built app on a scratch repository: two commits changing a Swift file's `Text` and a `Localizable.strings` value, in Product mode.
  - Select part of the changed text and add a comment.
  - Add Undo this on the strings file's row.
  - Send Review, then run `heres review` in the repository. Each comment prints its `quote`, `side`, `lines` and `diffLines`. The lines are the literal's and the entry's, and the diff lines' text holds the quoted words.

## Left for later

- 6.2 `version-notes`: the agent's screenshots and examples kept with versions.
- 6.3 `dropped-screenshots`: screenshots the user drops onto comments.
