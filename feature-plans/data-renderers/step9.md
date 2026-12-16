# Step 9: Notebook view

## Goal

Jupyter notebooks show as their cells and outputs, in the diff pane and in the one scroll's sections, with the header's chooser offering Notebook. Markdown cells render as Rendered Markdown does, and code cells show their line diff. Changed charts compare as Image compare does. Notes, comments and `--lines` targets on a cell's lines sit under or highlight that cell. Product mode turns the view on by default. The README records the four views.

## Files affected

| File | Change |
|---|---|
| `web/js/notebook-view.js` | New: draws the counts, cells, sources, outputs, folds and cards |
| `web/js/prose-view.js` | Exports `proseBlocks`, its document's blocks without margin, cards or actions |
| `web/js/image-view.js` | Exports `compareNode`, one comparison in a layout, with its layout control |
| `web/js/diff-view.js` | Hosts the notebook body, giving it its unified row renderer; places cards under cells; targets highlight cells; passes the image layout on |
| `web/js/main.js` | Loads a notebook's whole-file patch, up to 10 MiB; the cells' image loader; `sectionView` returns `notebook` |
| `web/js/file-kinds.js` | `notebook` → `notebookView`, its chooser |
| `web/test/file-kinds.test.js` | Its switch, chooser and `offersView` |
| `web/js/words.js` | The chooser's label and title, the notebook texts, in both vocabularies |
| `web/css/app.css` | Cells, labels, code, outputs, stderr and errors, marks |
| `Sources/GitCore/Modes.swift` | Product's defaults gain `notebookView` |
| `Tests/GitCoreTests/ModesTests.swift` | Product's defaults |
| `web/test/fixtures/modes.json`, `settings.json` | Regenerated |
| `docs/settings.md` | Notebook view, on in Product mode |
| `README.md` | Product mode's file views gain tables, workbooks, settings and notebooks |

## Change surface

### `file-kinds.js`

| Kind | Switch | Chooser: off / on | Title |
|---|---|---|---|
| `notebook` | `notebookView` | `lines` / `notebook` | `notebookTitle`: "Jupyter notebooks show this way in {mode} mode." |

### The loaded view

`viewedDiff` gains `notebook`. It loads the whole-file patch as documents do, when the result is `text` or `large`.

```js
/** @typedef {{ kind: 'notebook', notebook: ReturnType<typeof notebookDiff>, loadImage: Function }} NotebookView */
```

- **Limit.** When the raw patch is at most 10 MiB (`MAX_NOTEBOOK_SIZE`), `notebookDiff` makes the view. Over it, the file shows its line diff with `tooLong`.
- **Unreadable.** An `error` shows the line diff with `unreadableNotebook`, naming the side and the reason.
- **`loadImage`** is the Markdown image loader `markdownImages(change, at)` gives, for relative and root paths at each side's version. The notebook view resolves `attachment:` sources with `attachmentUrl` before calling it.

### `prose-view.js` and `image-view.js`

```js
/** A prose model's blocks as a node, with inline changes and folds, without the margin, cards, highlights or change actions; an added or removed model shows plain. */
export function proseBlocks({ prose, docKind, words, loadImage, openRows = [], onToggleFold = () => {} });
/** One image comparison (`compareState`'s added, removed or changed) as a node in `layout`, with the layout control that reports to `onLayoutChange`. */
export function compareNode(compare, { layout, words, onLayoutChange });
```

Both views draw through these themselves, so Rendered Markdown and Image compare are unchanged.

### `notebook-view.js`

```js
/** Creates the notebook view in `root`; `renderLines(file)` draws a patch's unified rows with word highlights, as the diff view draws them. */
export function createNotebookView(root, { renderLines, onToggleFold = () => {}, onLayoutChange = () => {} });

view.show({ notebook, words, top, cards, highlight, openRows, imageLayout, loadImage });
view.setImageLayout(layout);
view.dispose();
```

The diff view passes `renderLines`, so `notebook-view.js` doesn't import the diff view. The two modules share no cycle.

**States:**

| State | Shows |
|---|---|
| `changed` | The counts line, then the items |
| `added` or `removed` | Every cell, unmarked |
| `metadataOnly` | "Only run counts and metadata changed." |
| No cells | "No cells" |

**Each cell** shows a label, then its source, then its outputs:

- **The label:**
  - "Markdown";
  - "Code · {language}", with the run count as "run 3" in plain words or `[3]` in git terms;
  - "Raw".
- **The source:**
  - **Markdown:** `proseBlocks` of the cell's prose.
    - A changed cell's prose comes from its `source`.
    - Any other cell's prose comes from `proseDiff(textPatch(text, text), 'markdown')`.
    - Images resolve `attachment:` sources from the cell, else through `loadImage`, on the side the block shows.
  - **Code and raw, changed:** `renderLines(source.file)`.
  - **Code and raw, otherwise:** the text as code.
  - **A changed cell with `source` null:** its new text.
- **Marks.** A removed cell is marked removed as a whole, and an added one marked added.
- **Outputs,** in order:

  | Output | Shows |
  |---|---|
  | `stream` | Monospaced text, standard error marked |
  | `image` | The image from its `data:` URL in an `<img>`, scaled down to fit |
  | `markdown` | `proseBlocks`, plain |
  | `text` | Monospaced text |
  | `error` | `{name}: {value}`, then the traceback, monospaced |
  | `unshown` | "HTML output isn't shown", or "Output of type {type} isn't shown" |

  - A removed output is marked removed and an added one added.
  - A changed image pair shows through `compareNode` in the window's image layout. Its control changes the layout for every comparison in the window, as Image compare's does.
  - A changed text pair shows its segments, with deleted text struck through and inserted text marked.
  - Text over 200 lines shows its first 200, then "Show {count} more lines".
- **Folds:** "{count} unchanged cells", opening in place.
- **Cards** sit under their cell.
- **Highlights.** A highlighted cell is outlined, and the first one scrolls into view when a target arrives.

### `diff-view.js`

- **The body.** A `notebook` view draws through `createNotebookView`.
- **Placement.** Step 5's helper places cards under items, with `itemOfRow` as the finder, as for prose.
- **Targets.** A `--lines` target highlights the cells holding its rows and opens their folds.
- **Image layout.** `setImageLayout` reaches the notebook view, and its layout control reports through the diff view's `onImageLayoutChange`, so the global `imageLayout` preference is the one Image compare uses.
- **Hidden controls.** The layout toggle is hidden. Comment in the header comments on the file.

### Catalog

`ToolCatalog`'s Product defaults turn `notebookView` on. Engineering's stays off.

### Words

In both vocabularies:

- **The chooser:** `views.notebook` ("Notebook") and `views.notebookTitle`.
- **The `notebooks` group gains:**
  - labels: `markdown`, `code`, `raw`, `run`;
  - `fold` ("{count} unchanged cells");
  - `metadataOnly`, `noCells`;
  - outputs: `htmlNotShown`, `typeNotShown`, `moreLines`.
- **The fallback line:** `unreadableNotebook`: "This notebook can't be read: {reason} in {side}. Its diff shows." It has a text for each `NotebookError` reason.

### Docs

- **`docs/settings.md`:** Notebook view; and File views now lists all four new tools with Product's defaults on.
- **README:** Product mode's What changed lists, in its file views:
  - CSV and TSV files and Excel workbooks as grids;
  - JSON and YAML files as changed settings with color swatches;
  - Jupyter notebooks as cells and outputs.

## Verification

- **`node --test web/test/file-kinds.test.js`:** the kind's switch, chooser and `offersView` for binary and LFS notebooks. Then every web test, to check that Rendered Markdown's and Image compare's tests pass unchanged after the two exports.
- **`swift test --filter ModesTests`:** Product's defaults include `notebookView`; Engineering's don't.
- **`swift run make-fixtures`:** `modes.json` and `settings.json` change only by the default.
- **`scripts/build.sh debug`.**
- **Mock-mode review:**
  - `?mock=data&mode=product`, Rerun the claims analysis:
    - the edited Markdown cell inline;
    - the code cell's rows;
    - the chart compared side by side, then blended from its control, with Image compare elsewhere following;
    - the added and removed cells;
    - the folds;
    - the HTML result showing its text form;
    - the error's traceback without color codes;
    - the attachment image;
  - Start the data folder: the added notebook unmarked.
  - `?mock=data&mode=product&notes`: the notebook note under the chart cell.
  - `?mock=data&on=notebookView` in Engineering mode: the chooser, `[3]` run counts, and choosing Lines and back.
  - `?mock=data&mode=product&navigate=<Rerun the claims analysis>&file=analysis/claims.ipynb&lines=<inside the chart cell>`: that cell highlighted.
  - `?mock=book&mode=product`, and `?mock=book&on=renderedMarkdown,imageCompare`: unchanged from before this step.

## Left to later steps

Comments on notebook cells, settings and table cells: roadmap step 5.3, `renderer-comments`.
