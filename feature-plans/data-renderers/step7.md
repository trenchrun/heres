# Step 7: Settings view

## Goal

JSON and YAML files show their changed settings in plain words, in the diff pane and in the one scroll's sections, with the header's chooser offering Settings. Colors show as swatches. Notes, comments and `--lines` targets on a setting's lines sit under or highlight that setting, and the rest go to the top. Product mode turns the view on by default.

## Files affected

| File | Change |
|---|---|
| `web/js/settings-view.js` | New: draws the counts, grouped entries, values, swatches, groups' leaves, Show more and cards |
| `web/js/diff-view.js` | Hosts the settings body; places cards under entries by `entryOfRow`, else at the top; targets highlight entries |
| `web/js/main.js` | Loads a settings file's whole-file patch into the view, up to 1 MiB; `sectionView` returns `settings` |
| `web/js/settings-diff.js` | `countsText` and `pathLabels` for the view |
| `web/test/settings-diff.test.js` | Both, in both vocabularies |
| `web/js/file-kinds.js` | `settings` → `settingsView`, its chooser |
| `web/test/file-kinds.test.js` | Its switch, chooser and `offersView` |
| `web/js/words.js` | The chooser's label and title, the settings texts, in both vocabularies |
| `web/css/app.css` | Headings, entries, changed and inline marks, swatches, leaves |
| `Sources/GitCore/Modes.swift` | Product's defaults gain `settingsView` |
| `Tests/GitCoreTests/ModesTests.swift` | Product's defaults |
| `web/test/fixtures/modes.json`, `settings.json` | Regenerated |
| `docs/settings.md` | Settings view, on in Product mode |

## Change surface

### `file-kinds.js`

| Kind | Switch | Chooser: off / on | Title |
|---|---|---|---|
| `settings` | `settingsView` | `lines` / `settings` | `settingsTitle`: "JSON and YAML files show this way in {mode} mode." |

### `settings-diff.js`

```js
/** The counts line in the window's words, such as "3 settings changed, 1 added"; '' when nothing changed. */
export function countsText(counts, words);
/** A path's labels: keys as written, items by their identity, else "item 3" in plain words or "[2]" in git terms. */
export function pathLabels(path, words);
```

### The loaded view

`viewedDiff` gains `settings`. It loads the whole-file patch as documents do, when the result is `text` or `large`.

```js
/** @typedef {{ kind: 'settings', settings: ReturnType<typeof settingsDiff> }} SettingsView */
```

- **Limit.** When the raw patch is at most 1 MiB (`MAX_SETTINGS_SIZE`), `settingsDiff` makes the view. Over it, the file shows its line diff with `tooLong`.
- **Unreadable.** An `error` shows the line diff with `unreadableSettings`, naming the side ("the old version" or "the new version"), the reason and the line.

### `settings-view.js`

```js
/** Creates the settings view in `root`. */
export function createSettingsView(root);

view.show({ settings, words, top, cards, highlight });
view.dispose();
```

`cards` maps an entry index to the card nodes under it, and `highlight` is a set of entry indices.

**States:**

| State | Shows |
|---|---|
| `changed` with entries | The counts line, then each group of `groupEntries` under a heading of its parent's labels joined by " › " (none for top-level settings), then its entries |
| `added` or `removed` | Every setting under its parent's heading, unmarked |
| `formattingOnly` | "Only the formatting changed." |
| No entries and no formatting change | "No settings" (an empty document) |
| Over 500 entries | The first 500, then "Show N more settings", which shows the rest in place |

**An entry** shows its last path label, then by `op`:

- **`changed`, scalars:**
  - with `inline` null: `old → new`, the old struck through;
  - with `inline`: the text with deleted words struck through and inserted words marked.
- **`changed`, a type change to or from a group:** the old as removed, then the new as added, each as below.
- **`added` / `removed` scalar:** the value, marked added or removed.
- **`added` / `removed` group:** "Added" or "Removed", with its `leaves` beneath, each with its path's labels relative to the group, then "and N more" when `count` is larger.

**Values:**

- Strings as text, with an empty string as "empty", in italics.
- A value over 200 characters is cut with "…", its full text on hover.
- A scalar with a `color` shows a small swatch before its text. The swatch's background is set through `style.backgroundColor` to the matched text, never by building CSS text.
- **Highlights.** A highlighted entry is outlined, and the first one scrolls into view when a target arrives.

### `diff-view.js`

- **The body.** A `settings` view draws through `createSettingsView`.
- **Placement.** Step 5's helper places cards under items, with `entryOfRow` as the finder. A note or line comment whose last row is in no entry goes to the top with its lines label, as unplaced cards do in the line diff.
- **Targets.** A `--lines` target highlights the entries holding its rows. With none, nothing highlights.
- **Hidden controls.** The layout toggle is hidden. Comment in the header comments on the file.

### Catalog

`ToolCatalog`'s Product defaults turn `settingsView` on. Engineering's stays off.

### Words

In both vocabularies:

- **The chooser:** `views.settings` ("Settings") and `views.settingsTitle`.
- **A `settings` group:**
  - counts: `changed`, `added`, `removed`, each with one and other forms;
  - `item` ("item {n}" in plain words, "[{index}]" in git terms);
  - `separator` (" › ");
  - `added`, `removed`, `more` ("and {count} more");
  - `showMore` ("Show {count} more settings");
  - `formattingOnly`, `noSettings`, `empty`.
- **The fallback line:** `unreadableSettings`: "This file can't be read as settings: {reason} in {side}, line {line}. Its diff shows."

## Verification

- **`node --test web/test/settings-diff.test.js web/test/file-kinds.test.js`:**
  - `countsText` with one and other forms, and '' for none;
  - `pathLabels` by key, identity and position, in both vocabularies;
  - the kind's switch, chooser and `offersView` for binary and LFS files.
- **`swift test --filter ModesTests`:** Product's defaults include `settingsView`; Engineering's don't.
- **`swift run make-fixtures`:** `modes.json` and `settings.json` change only by the default.
- **`scripts/build.sh debug`.**
- **Mock-mode review:**
  - `?mock=data&mode=product`:
    - Raise cat prices and add Premium: the price, the swatches, the added plan with its leaves, the removed key;
    - Retitle the site and tidy settings: the YAML changes with headings, the folded scalar's inline change, the JSONC value;
    - the deploy file's fallback line;
    - the uncommitted price.
  - `?mock=data&mode=product&notes`: the prices note under the cats price; the site note at the top with its lines.
  - `?mock=data&on=settingsView` in Engineering mode: the chooser, `[2]`-style labels, and choosing Lines and back.
  - `?mock=data&mode=product&navigate=<Raise cat prices and add Premium>&file=site/prices.json&lines=<the cats price>`: that entry highlighted.
  - `?mock=book&mode=product`: unchanged from before this step.

## Left to later steps

Notebooks: steps 8 and 9.
