# Step 2: kinds, tools and summaries

## Goal

The catalog gains Table view, Spreadsheet view, Settings view and Notebook view, off in both modes, listed in Settings' File views with their descriptions. `file-kinds.js` names the four new kinds, without a view yet, so no chooser shows for them. The summary line gains groups for tables, notebooks and settings files.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/Modes.swift` | Four tools in `.fileViews`, after `svgCompare` and before `sitePreview` |
| `Tests/GitCoreTests/ModesTests.swift` | The new ids, their region, both modes' defaults unchanged |
| `web/js/tools.js` | `TOOL_NAMES` for the four tools |
| `web/js/modes-model.js` | Settings' descriptions for the four tools |
| `web/test/modes-model.test.js` | The new rows |
| `web/js/file-kinds.js` | Kinds `table`, `spreadsheet`, `settings`, `notebook` |
| `web/test/file-kinds.test.js` | The new kinds; no chooser for them |
| `web/js/changes-summary.js` | Groups `tables`, `notebooks`, `settingsFiles` |
| `web/test/changes-summary.test.js` | The new groups' phrases, alone and joined, in both vocabularies |
| `web/js/words.js` | The summary's new phrases in both vocabularies |
| `web/test/fixtures/modes.json`, `settings.json` | Regenerated |
| `docs/settings.md` | File views: the four tools, off in both modes |

## Change surface

### The catalog

`ToolCatalog.tools` gains, in this order after `svgCompare`:

| Id | Name (`TOOL_NAMES`) | Description (`modes-model.js`) |
|---|---|---|
| `tableView` | Table view | CSV and TSV files as a grid, with changed cells highlighted and rows and columns added and removed. |
| `spreadsheetView` | Spreadsheet view | Excel workbooks as grids, sheet by sheet, with changed cells highlighted. |
| `settingsView` | Settings view | JSON and YAML files as a list of the settings that changed, with colors as swatches. |
| `notebookView` | Notebook view | Jupyter notebooks as their cells and outputs, charts included, with changes marked. |

- They're switches, as the region's other tools are, and in neither mode's `on` set yet. `productSwitches` unions every `.fileViews` id today, so it subtracts these four until each view's step adds its own back.
- `modes.json` gains nothing until someone sets one. An older Heres keeps the keys and ignores them, as `modes` specified.

### `file-kinds.js`

```js
/** @typedef {'markdown'|'text'|'image'|'svg'|'table'|'spreadsheet'|'settings'|'notebook'|'other'} Kind */
```

- **Extensions:**
  - `csv`, `tsv`, `tab` → `table`;
  - `xlsx`, `xlsm` → `spreadsheet`;
  - `json`, `jsonc`, `yaml`, `yml` → `settings`;
  - `ipynb` → `notebook`.
- `viewTool` returns null for the four until their view steps map them, so `offersView` and `chooserState` stay false and null for them.

### `changes-summary.js`

- **Groups.** The groups, in order: `documents`, `tables` (`table` and `spreadsheet`), `notebooks`, `settingsFiles`, `images`, `otherFiles`.
- **Phrasing.** Tables, notebooks and settings files phrase like documents:
  - one file names it without its extension;
  - two name both;
  - more name the first and count the rest.
- **Status.** Each group's status rule is unchanged: added, removed, else changed; `replaced` stays an image's.

`words.summary` gains, in both vocabularies:

| Key | Text |
|---|---|
| `tables` | `{name} and {count} other tables {status}` |
| `notebooks` | `{name} and {count} other notebooks {status}` |
| `settingsFiles` | `{name} and {count} other settings files {status}` |

For example, "claims and 1 other table changed, prices changed and 2 other files changed".

## Verification

- **`swift test --filter ModesTests`:**
  - the four ids exist in `.fileViews`, in order, as switches;
  - `validate` takes a boolean for each;
  - both modes' defaults are unchanged: Product's `on` set is the same as before this step.
- **`node --test web/test/file-kinds.test.js web/test/changes-summary.test.js web/test/modes-model.test.js web/test/tools.test.js`:**
  - each new extension's kind, ignoring case, and a deleted file's from its old path;
  - `viewTool` null and no chooser for the new kinds;
  - each new group alone, two of a group, more than two, joined with other groups in order, and `more` counted as other files;
  - Settings' rows and names for the four tools.
- **`swift run make-fixtures`:** `modes.json` and `settings.json` gain the tools; the other fixtures don't change.
- **Mock-mode review:**
  - `settings.html?mock`: File views lists the four tools, off, with their descriptions, in both modes;
  - `?mock=data&mode=product`: the one scroll's summary and the selected card's name the tables, notebooks and settings files, and the files still show their line diffs.

## Left to later steps

Each kind's view, chooser labels and Product default: step 5 (table, spreadsheet), step 7 (settings), step 9 (notebook).
