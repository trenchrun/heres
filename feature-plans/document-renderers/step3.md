# Step 3: kinds, tools and summaries

## Goal

The catalog gains Word view, PDF view and Slides view, off in both modes, listed in Settings' File views with their descriptions. `file-kinds.js` names the three new kinds, without a view yet, so no chooser shows for them. The summary line counts Word documents and PDFs as documents and gains a group for presentations.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/Modes.swift` | Three tools in `.fileViews`, after `notebookView` and before `sitePreview`; Product's defaults leave them off |
| `Tests/GitCoreTests/ModesTests.swift` | The new ids, their region, both modes' defaults unchanged |
| `web/js/tools.js` | `TOOL_NAMES` for the three tools |
| `web/js/modes-model.js` | Settings' descriptions for the three tools |
| `web/test/modes-model.test.js` | The new rows |
| `web/js/file-kinds.js` | Kinds `word`, `pdf`, `slides` |
| `web/test/file-kinds.test.js` | The new kinds; no chooser for them |
| `web/js/changes-summary.js` | `word` and `pdf` in `documents`; the `presentations` group |
| `web/test/changes-summary.test.js` | The groups' phrases, alone and joined, in both vocabularies |
| `web/js/words.js` | `summary.presentations` in both vocabularies |
| `web/test/fixtures/modes.json`, `settings.json` | Regenerated |
| `docs/settings.md` | File views lists the three tools, off in both modes |

## Change surface

### The catalog

`ToolCatalog.tools` gains, in this order after `notebookView`:

| Id | Name (`TOOL_NAMES`) | Description (`modes-model.js`) |
|---|---|---|
| `wordView` | Word view | Word documents as formatted documents, with their changes marked inline and their pictures shown. |
| `pdfView` | PDF view | PDFs as their pages, with unchanged pages folded and changed ones side by side or blended. |
| `slidesView` | Slides view | PowerPoint decks as each slide's text, tables and pictures, with changes marked. |

- They're switches, as the region's other tools are. Product's `on` set subtracts the three, since `productSwitches` unions every `.fileViews` id. Each view's step takes its own back out of that subtraction.
- `modes.json` gains nothing until someone sets one. An older Heres keeps the keys and ignores them, as `modes` specified.

### `file-kinds.js`

```js
/** @typedef {'markdown'|'text'|'image'|'svg'|'table'|'spreadsheet'|'settings'|'notebook'|'word'|'pdf'|'slides'|'other'} Kind */
```

- **Extensions:**
  - `docx`, `docm` → `word`;
  - `pdf` → `pdf`;
  - `pptx`, `pptm` → `slides`.
- `viewTool` returns null for the three until their view steps map them, so `offersView` and `chooserState` stay false and null for them.

### `changes-summary.js`

- **Groups.** `word` and `pdf` join `documents`. The groups, in order:
  - `documents`;
  - `presentations` (`slides`);
  - `tables`;
  - `notebooks`;
  - `settingsFiles`;
  - `images`;
  - `otherFiles`.
- **Phrasing.** Presentations phrase like documents:
  - one file names it without its extension;
  - two name both;
  - more name the first and count the rest.
- **Status.** The rule is unchanged: added, removed, else changed.

`words.summary` gains, in both vocabularies, `presentations`: `{name} and {count} other presentations {status}`. For example, "wording and brochure changed, pitch changed".

## Verification

- **`swift test --filter ModesTests`:**
  - the three ids exist in `.fileViews`, in order, as switches;
  - `validate` takes a boolean for each;
  - both modes' defaults are unchanged: Product's `on` set is the same as before this step.
- **`node --test web/test/file-kinds.test.js web/test/changes-summary.test.js web/test/modes-model.test.js web/test/tools.test.js`:**
  - each new extension's kind, ignoring case, and a deleted file's from its old path;
  - `viewTool` null and no chooser for the new kinds;
  - a Word document and a PDF named among documents;
  - presentations alone, two of them, more than two, and joined with documents and other groups in order;
  - Settings' rows and names for the three tools.
- **`swift run make-fixtures`:** `modes.json` and `settings.json` gain the tools; the other fixtures don't change.
- **Mock-mode review:**
  - `settings.html?mock`: File views lists the three tools, off, with their descriptions, in both modes;
  - `?mock=office&mode=product`: the one scroll's summary and the selected card name the documents and the presentation, and the files still show their sizes.

## Left to later steps

Each kind's view, chooser labels and Product default: step 5 (Word), step 7 (slides), step 8 (PDF).
