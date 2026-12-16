# Data renderers — plan summary

## Goal

Data files show their changes the way people read them. A CSV or TSV file shows as a grid with its changed cells highlighted and its rows added and removed. An Excel workbook shows the same way, sheet by sheet, read by the page itself from the `.xlsx` zip. A JSON or YAML file shows its changed settings in plain words, such as "prices › cats: 12 → 14", with colors as swatches. A Jupyter notebook shows its cells and their outputs, charts included. Each view is a switch in File views, offered in the file's header like the other file views: on in Product mode, off in Engineering mode.

This is step 5.1, `data-renderers`, of [the roadmap's Modes](../../docs/modes-roadmap.md#order). It builds on:

- [`rendered-changes`](../rendered-changes/summary.md): file kinds, the chooser, the whole-file patch, the prose model and view, the image view, the one scroll and summaries;
- [`modes`](../modes/summary.md): the catalog and `modes.json`.

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **Four new tools** in File views. Each view's step switches Product's default on. Values someone set stay theirs.

  | Tool | Id | Files | Chooser: without / with the view | Engineering | Product |
  |---|---|---|---|---|---|
  | Table view | `tableView` | CSV and TSV | the line diff / Table | off | on |
  | Spreadsheet view | `spreadsheetView` | Excel workbooks | the file's sizes / Table | off | on |
  | Settings view | `settingsView` | JSON and YAML | the line diff / Settings | off | on |
  | Notebook view | `notebookView` | Jupyter notebooks | the line diff / Notebook | off | on |

- **File kinds,** from the path's extension, ignoring case, as `file-kinds.js` reads them now:

  | Kind | Extensions |
  |---|---|
  | `table` | `csv`, `tsv`, `tab` |
  | `spreadsheet` | `xlsx`, `xlsm` |
  | `settings` | `json`, `jsonc`, `yaml`, `yml` |
  | `notebook` | `ipynb` |

  - The chooser is hidden for submodules, Git LFS pointers and nested repositories, and for a table, settings or notebook file git reads as binary.
  - A spreadsheet's view needs git to read it as binary, as an image's does.
- **The Table view** (`table`), and **the Spreadsheet view** (`spreadsheet`), one sheet after another in the workbook's order:
  - **The grid.** Column letters across the top and row numbers down the side, both sticky, with the header row sticky under the letters when the table has one. Wide tables scroll sideways inside the view.
  - **Changes.**
    - A changed cell shows its old text struck through before its new text.
    - Removed rows and columns are struck through, and added ones marked.
    - A spreadsheet cell whose formula changed but whose value didn't is marked "Formula changed", with both formulas on hover.
  - **Cell text.** One line per cell, whitespace runs as one space, cut at 200 characters with "…", the whole text on hover.
  - **Folds.** Unchanged rows more than two rows from a change fold into "120 unchanged rows", which opens with a click. A fold opens by itself when it holds a note, a comment or a target.
  - **Counts.** A line at the top, such as "12 cells changed, 3 rows added, 1 column removed". In a workbook, each sheet's heading carries its own counts.
  - **Sheets.** Each sheet's heading names it and whether it was added, removed or renamed ("Notes → Assumptions"). Unchanged sheets are listed by name on one line. Chart sheets and other sheets without cells are named as not shown.
  - **Added and deleted files** show their one side unmarked; the header already says which.
  - **Notes, comments and targets with lines** (CSV and TSV): under the row holding their last line, as prose places them under blocks. A `--lines` target highlights its rows. File-level notes and comments stay at the top. A workbook has only file-level ones.
  - **Fallbacks.**
    - A CSV or TSV file whose whole-file patch is over 4 MiB shows its line diff with the "too long" line.
    - One that can't be read shows its line diff with a line naming the reason and line, such as an unclosed quote.
    - A workbook side that can't be read, or is over the limits, shows the file's sizes with a line naming the reason.
- **The Settings view** (`settings`):
  - **A list of changed settings,** in the new file's order, grouped under their parent's path, such as "theme › colors":
    - a changed value: `primary: #ff6600 → #00aa66`;
    - an added or removed setting, marked;
    - an added or removed group or list, with up to 20 of its settings beneath it, then "and 12 more".
  - **Strings.** Two strings that are both short (60 characters or less, one line) show as `old → new`. Longer ones show inline, with deleted words struck through and inserted words marked.
  - **Colors.** A string that is a CSS hex, `rgb()`, `rgba()`, `hsl()` or `hsla()` color shows a swatch beside it.
  - **List items** are named by their identity, such as "plans › Basic", when the list has one, else by position: "item 3" in plain words, `[2]` in git terms.
  - **Counts.** A line at the top, such as "3 settings changed, 1 added".
  - **Only formatting.** A file whose settings are equal but whose text changed shows "Only the formatting changed."
  - **Added and deleted files** list all their settings, unmarked.
  - **More than 500 changes:** the first 500, then "Show N more settings".
  - **Notes, comments and targets with lines:** under the setting whose lines hold their last line, else at the top. A `--lines` target highlights the settings holding its lines.
  - **Fallbacks,** to the line diff with a line saying why:
    - a whole-file patch over 1 MiB, with the "too long" line;
    - a file that can't be read, naming the reason and the line, such as YAML outside the supported subset.
  - JSON files may hold `//` and `/* */` comments and trailing commas.
- **The Notebook view** (`notebook`), for notebooks in nbformat 4:
  - **Cells** in the new notebook's order, each with a small label: "Markdown", or "Code" with the notebook's language and its run count.
    - Markdown cells render as Rendered Markdown does, with changes inline. Their `attachment:` images show from the cell's attachments, relative images from the same version, and web images as placeholders.
    - Code and raw cells show their source as code, with a changed cell's line diff and word highlights.
    - Removed and added cells are marked as wholes.
  - **Outputs** under their cell:
    - streams as text, standard error marked;
    - images (PNG, JPEG, GIF, SVG) as images, a changed one as Image compare side by side or blended, following the window's image layout;
    - Markdown output rendered;
    - text and JSON as monospaced text, a changed one with its word changes;
    - errors as their name and message, with the traceback without terminal colors.
    - An output with HTML uses the first of its image, Markdown or text forms. With none, it shows "HTML output isn't shown". An output of another type shows "Output of type … isn't shown".
  - **Ignored:** run counts and metadata. A notebook where only those changed shows "Only run counts and metadata changed."
  - **Folds.** Unchanged cells more than two cells from a change fold into "5 unchanged cells", which opens with a click, or by itself for a note, a comment or a target.
  - **Counts.** A line at the top, such as "2 cells changed, 1 added, 1 output changed".
  - **Notes, comments and targets with lines:** under the cell whose lines in the file hold their last line. A `--lines` target highlights its cells.
  - **Fallbacks,** to the line diff with a line saying why:
    - a whole-file patch over 10 MiB, with the "too long" line;
    - a notebook that can't be read, or isn't nbformat 4.
- **Everywhere the file views are.** The four views work in the diff pane and in the one scroll's sections, in either mode.
- **New comments** in these views are file comments, from the header's Comment. For line comments the user picks the line diff.
- **Summaries.** The summary line gains three groups, after documents: tables (CSV, TSV and workbooks), notebooks, and settings files. Examples: "claims and 1 other table changed", "prices changed", "2 notebooks added".
- **Mock mode.** A fifth fixture set, `data`, shown with `?mock=data`: a pet insurance team's data folder, edited by its owner and by Claude.
  - **Files:**
    - a claims CSV, edited, then given a new column;
    - a breeds TSV;
    - a budget workbook, with a date, a percent and a formula, a sheet added and one renamed;
    - a prices JSON, with colors and a list of plans with ids;
    - an editor settings JSONC, with comments;
    - a site YAML, with a block scalar, an anchor and a merge key;
    - a deploy YAML with two documents, which falls back to the line diff;
    - a claims notebook, with Markdown, code, text, an image chart that changes, and an error.
  - **Uncommitted:** changes, and a new CSV.
  - **Notes:** a note set on lines and files, `data-notes.json`.
- **Docs:**
  - `docs/settings.md`: the tools, as each step lands.
  - `docs/development.md`: the `data` fixture set.
  - README: the new file views.

## Out of scope

- **Comments on cells, settings and notebook cells,** with what each sends: roadmap step 5.3, `renderer-comments`, after 5.2. It extends the comment model once for every renderer of 5.1 and 5.2. Until then:
  - file comments work in these views;
  - line comments and notes made in the line diff show in them.
- Word documents, PDFs and slides: `document-renderers` (5.2), which reuses this plan's zip and XML readers.
- Undo this and Keep this, quotes, screenshots and Send Selection in these views.
- Counts on every timeline card, such as "12 cells changed in *Budget*". The summary line stays by kind of file.
- **Notebooks:** HTML output, JavaScript, widgets and Plotly charts. Running notebooks. nbformat 3.
- **Workbooks:**
  - cell formatting, merged cells, charts, images, comments and hidden state;
  - number formats beyond dates, times and percents;
  - recalculating formulas;
  - `.xls`, `.ods` and `.numbers` files.
- **YAML:** several documents in one file, complex keys and directives. These files show their line diff with the reason.
- TOML, XML, property lists, `.env` and `.ini` files.
- Showing moved rows, keys or cells as moves. They show as removed and added, or not at all for key order.
- Sorting, filtering or searching the grid. Editing any file.
- Reading workbooks off the page's main thread.

## Approach

- **No GitCore read or bridge request is added.** Text kinds load their whole-file patch, as documents do: `fileDiff`, `uncommittedDiff` or `untrackedDiff` with `full`. Workbooks load each side with `content`, as images do, up to its 10 MiB.
- **The catalog** gains the four tools in `Modes.swift`. They're off in both modes until each view's step switches Product's on.
- **Pure modules**, each tested under node:
  - `zip.js`: a zip's entries and their bytes, inflated with `DecompressionStream('deflate-raw')`;
  - `xml.js`: a non-validating XML tokenizer and tree;
  - `workbook.js`: an `.xlsx` read into sheets of display texts and formulas;
  - `csv.js`: CSV and TSV records with their lines;
  - `table-diff.js`: two tables merged into columns and rows with folds, and two workbooks into sheets;
  - `json-document.js` and `yaml-document.js`: settings documents as trees with each node's lines;
  - `settings-diff.js`: the list of changed settings;
  - `text-patch.js`: a whole-file patch built from two texts, for notebook cells and later Word documents;
  - `notebook.js` and `notebook-diff.js`: notebook cells and outputs, and their merged sequence.
- **Shared pieces.**
  - `prose-diff.js` exports how it rebuilds a whole-file patch's two sides: rules 1 and 2 of its algorithm.
  - `word-diff.js` exports its shortest edit script for any two arrays of strings, with an optional edit limit.
  - `foldItems` and `itemOfRow` serve the table and notebook views as they serve prose. The settings view finds a row's entry exactly, with `entryOfRow`.
- **Views:**
  - `table-view.js`, `settings-view.js` and `notebook-view.js` render a file's body.
  - The diff view hosts them as it hosts the prose and image views. It places notes and comments under items by `itemOfRow`, as it does for prose.
  - The notebook view reuses the prose view's block rendering and the image view's comparison, which those modules export, and the diff view's rows, which the diff view passes to it.
- **Placement reuses the line diff's.** Every item of a text kind carries its whole-file hunk rows, so `placeNotes`, `placeComments` and line targets work as they do for prose.

**The table diff.** This is a decision; `table-diff.js` implements it:

1. **Header.** A table's first row is its header when it has a cell, every cell is non-empty, the cells are distinct, and at least one isn't a number.
2. **Columns,** when both sides have a header:
   1. Columns with the same header text pair.
   2. Columns left unpaired are grouped by the paired column before them on their side, or the table's start. The k-th unpaired old and the k-th unpaired new column of the same group pair; their header shows changed.
   3. The rest are removed or added.

   Without a header on both sides, columns pair by position, and the wider side's extra columns are added or removed.
3. **Column order.** The new side's columns in order. Each removed column goes after the column paired with its old left neighbour, or first.
4. **Row keys.** A row's key is its cells in the paired columns. Header rows pair with each other and take no part in rows 5 and 6.
5. **Unchanged rows.** The shortest edit script of the two sides' keys keeps the unchanged rows. Over 2,000 edits, the script stops, and the rows pair by position instead: the k-th old row with the k-th new one.
6. **Changed rows.** Between two unchanged rows, each removed row, in order, pairs with the first unpaired added row after the last pair whose paired-column cells are at least half equal, with at least one equal. It looks at most 50 added rows ahead. The rest are removed or added.
7. **Cells.** A paired row's cell is changed when its text differs, or, in a spreadsheet, its formula. Cells in removed and added columns are removed and added.
8. **Order.** Unchanged, paired and added rows follow the new side's order. Each removed row goes just before the first pair after it on the old side, else after the gap's last row.
9. **Folds,** by `foldItems`: two rows of context, at least four rows hidden, kept rows open.
10. **Workbooks.** Sheets pair by name, then the unpaired ones by `sheetId`. A pair with different names is renamed. Sheets follow the new workbook's order, and each removed sheet goes after its old predecessor. A sheet's rows are its rows that hold a cell, with their own row numbers.

**Reading a workbook.** This is a decision; `workbook.js` implements it:

1. **Parts.**
   - `xl/workbook.xml` gives the sheets, in order, with their `sheetId` and relationship ids, and the 1904 date system when set.
   - `xl/_rels/workbook.xml.rels` gives each sheet's part.
   - `xl/sharedStrings.xml` and `xl/styles.xml` are optional.
   - A sheet whose part isn't a worksheet is named and not shown.
   - Element names are read without their namespace prefix, so strict and transitional files read alike.
2. **Strings.** A string item's text is its `t` elements' text, leaving out phonetic runs.
3. **A cell's text,** by its `t` attribute:
   - `s`: its shared string;
   - `inlineStr`: its `is` text;
   - `str`, `e` and `d`: its `v` text as written;
   - `b`: `TRUE` or `FALSE`;
   - otherwise a number, formatted by rule 4.

   A cell with a formula and no value shows `=` and its formula.
4. **Numbers,** by the number format of the cell's style:
   - **Dates and times:** built-in formats 14–22 and 45–47, or a custom code with `y`, `m`, `d`, `h` or `s` outside quotes, brackets and escapes. They show as `YYYY-MM-DD`, `HH:MM:SS` or both, by the parts the code has. The serial number counts from 1899-12-31 in the 1900 system, with Excel's day 60 as 1900-02-29, or from 1904-01-01.
   - **Percents:** formats 9 and 10, or a `%` outside quotes, show the value × 100 with the format's decimal places and `%`.
   - **Any other number** shows with up to 15 significant digits, as Excel's General does.
5. **Formulas.** A cell's formula is its `f` text, when it has one.
6. **Limits.** Each side's file is at most 10 MiB, by `content`. Its inflated parts are at most 100 MiB together. A workbook holds at most 200,000 cells.

**The settings diff.** This is a decision; `settings-diff.js` implements it:

1. **Reading.** Both sides parse, else the file falls back, naming the side, the line and the reason.
2. **Values.** Objects, arrays, strings, numbers, booleans and null:
   - objects are equal regardless of key order;
   - numbers are equal by value, and integers beyond 2⁵³ by their digits.
3. **Objects** pair their entries by key.
4. **Arrays:**
   1. **By identity.** When every item on both sides is an object with a scalar value under the same key, the first of `id`, `key`, `name`, `slug` and `title` that all have, unique on each side, items pair by that value.
   2. **By order.** Otherwise the shortest edit script of the items' canonical text keeps the equal ones. Between two kept items, removed and added items pair k-th with k-th when both are objects, both arrays or both scalars.
   3. The rest are removed or added.
5. **Entries.**
   - Paired objects and arrays compare their contents.
   - Any other unequal pair is changed, a change of type included.
   - Unpaired values are added or removed as wholes.
6. **Order.** Entries follow the new document's order. Each removed entry goes after its old predecessor.
7. **Rows.** An entry's rows are the hunk rows of its key's and value's lines, on its sides.

**The YAML subset.** This is a decision; `yaml-document.js` implements it. Anything else refuses with its line.

| Read | Refused |
|---|---|
| Comments and blank lines; one document, with an optional `---` and `...` | a second document, directives (`%YAML`) |
| Block mappings and block sequences by indentation, `- key: value` in sequences | complex keys (`? `), tabs as indentation |
| Plain, single-quoted and double-quoted scalars on one line, with their escapes | plain and quoted scalars spanning lines |
| Literal (`\|`) and folded (`>`) block scalars, with chomping and indentation indicators | |
| Flow sequences and mappings, nested, over one or more lines | |
| Anchors, aliases resolved to their value, and `<<` merge keys | an alias to an anchor not yet defined |
| Tags, dropped, keeping the value | |

Scalars follow YAML 1.2's core schema: null (`null`, `~`, empty), booleans (`true`, `false`, any case), integers and floats (decimal, `0x`, `0o`, `.inf`, `.nan`), else strings.

**The notebook diff.** This is a decision; `notebook-diff.js` implements it:

1. **Reading.** Both sides parse as nbformat 4, else the file falls back with the reason.
2. **Pairing cells.**
   - By `id`, when every cell on both sides has one, unique on its side.
   - Otherwise, the shortest edit script of each cell's type and source keeps the equal cells. Between two kept cells, removed and added cells pair in order when their types match and `diffTokens`' similarity is at least `MIN_SIMILARITY`. Cells over 20,000 characters don't pair.
3. **Unchanged.** A pair is unchanged when its source and outputs are equal, leaving out run counts and metadata. A notebook whose pairs are all unchanged but whose text changed shows "Only run counts and metadata changed."
4. **Sources.** A changed Markdown cell's prose comes from `proseDiff` of the whole-file patch `text-patch.js` builds from its two sources. A code or raw cell's rows come from that same patch.
5. **Outputs.**
   1. The shortest edit script of the outputs' content keeps the equal ones.
   2. Between kept outputs, removed and added outputs of the same kind pair in order.
   3. Paired images compare as Image compare does, and paired text shows its word changes.
   4. The rest are removed or added.
6. **Order,** as prose rule 8: pairs in order, and between them pairs, then removed, then added cells.
7. **Folds,** by `foldItems`: two cells of context, at least four hidden, kept rows open.
8. **Rows.** A cell's rows are the hunk rows of its JSON object's lines, on its sides.

**Reading a zip.** This is a decision; `zip.js` implements it:

1. The end of the central directory is found in the last 65,557 bytes. It lists the entries by name, and each local header gives its data's offset.
2. It refuses:
   - Zip64 and split archives;
   - encrypted entries;
   - compression methods other than stored (0) and deflated (8).
3. An entry is read from exactly its compressed bytes.
   - A deflated one is inflated by `DecompressionStream('deflate-raw')`.
   - Its CRC-32 and size are checked.
   - An entry whose declared or inflated size passes the caller's limit is refused before it's read whole.
4. The XML reader refuses a `DOCTYPE`, so no entity is ever expanded.

## Dependencies

None added. Swift 6.4.4 (tools 6.0, Swift 6 language mode), Node 24.9, macOS 14 and git ≥ 2.36 at runtime, unchanged.

- **Inflating zips.** `DecompressionStream` with `deflate-raw` is in WebKit since Safari 16.4, so in every macOS 14 web view ([caniuse](https://caniuse.com/mdn-api_decompressionstream_decompressionstream_deflate-raw), [web.dev](https://web.dev/blog/compressionstreams)). It's also in Node 24, for tests.
  - WebKit throws on bytes after the end of the stream ([WebKit bug 299541](https://bugs.webkit.org/show_bug.cgi?id=299541)). The reader passes exactly an entry's compressed bytes.
- **The fixture workbooks** are zips that `RepoBuilder` writes. Their entries are compressed with `NSData.compressed(using: .zlib)` (macOS 10.15), which writes raw DEFLATE. Checked: `DecompressionStream('deflate-raw')` inflates its output on Node 24.9.
- **Text decoding:** `TextDecoder`, in WebKit and Node.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Comments on cells, settings and notebook cells | Roadmap step 5.3, after 5.2. The comment model, the skill and the MCP texts change once for all six renderers (chosen) | — |
| HTML output in notebooks | Its image, Markdown or text form. No HTML enters a page that has the bridge and no Content Security Policy (chosen) | A sandboxed frame with its own CSP |
| CSV and workbooks: one switch or two | Two. Without its view a CSV still has a line diff, while a workbook has only sizes, as with Image and SVG compare | — |
| Engineering's defaults | All four off: Engineering mode stays as it is, and each file offers its view in place | — |
| Which JSON files show as settings | Every `.json` and `.jsonc`, comments and trailing commas accepted | Data files wanting a table |
| How settings show | A list of changed settings, as the roadmap says, not the whole document with folds | Users missing the context around a change |
| Number formats in workbooks | Dates, times and percents. Other numbers as Excel's General shows them, without currency or thousands separators | Users reading currency columns as wrong |
| CSV delimiter | Tab for `.tsv` and `.tab`. For `.csv`, a comma, or a semicolon when that side's first record has more semicolons than commas outside quotes | Other delimiters in the wild |
| YAML several documents | Line diff with the reason | Kubernetes-style files in Product repositories |
| Size limits | CSV and TSV 4 MiB of whole-file patch, settings 1 MiB, notebooks 10 MiB, workbooks 10 MiB a side, 100 MiB inflated and 200,000 cells | A step's benchmark missing its time: that step lowers its limit until it passes |
| Many changes | Folds for rows and cells; the first 500 settings, then Show more | — |

## Risk and rollback

- **Blast radius:**
  - the diff pane's header, which offers a chooser for eight more extensions in either mode;
  - the diff view's bodies, in the diff pane and the one scroll;
  - the catalog, Settings' rows and the `modes.json` defaults;
  - the summary line, on the one scroll and the selected timeline card;
  - the fixtures, with a new set.
- **Read-only guarantee:** unchanged. No git command, GitCore read or bridge request is added. The views read the whole-file patches and `content` that exist.
- **What could break:**
  - **Engineering parity.** The chooser shows on CSV, TSV, workbook, JSON, YAML and notebook files, whose headers had none. Nothing else changes while the tools are off.
  - **Safety in the page.**
    - No parsed text reaches `innerHTML`.
    - Notebook HTML is never rendered, and images load only as `data:` URLs in `<img>`, SVGs included.
    - A swatch's color is set through `style` only after it matches the color patterns.
    - The XML reader refuses a `DOCTYPE`, and the zip reader caps every entry before it's read whole.
    - The page makes no network requests: web images in notebook Markdown aren't loaded.
  - **Performance.** Parsing and diffing run on the page's main thread. The size limits, folds and the one scroll's lazy sections bound them. Each model step has a benchmark:
    - a 4 MiB CSV;
    - a 200,000-cell workbook;
    - a 1 MiB settings file;
    - a 10 MiB notebook.
  - **Stored data.** `modes.json` gains the four tools' keys, which older versions keep and ignore, as `modes` specified. No preference is added; the notebook view reuses `imageLayout`.
- **Rollback:**
  - Revert the steps' commits on `modes`, or don't merge `modes`.
  - Stored choices of the new tools are kept and ignored by a version without them, and Reset to Defaults clears them.

## Step index

Expected size: about 7,500 lines including tests, a large plan. It has:

- one step for the fixtures;
- one for the kinds, tools and summaries;
- for each of tables, settings and notebooks, a model step and a view step;
- one more model step, for the zip, XML and workbook readers.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | The `data` fixture set: `DataRepo` with a zip writer, `make-fixtures` recording the new kinds' whole-file patches and workbook contents, `data-notes.json`; `docs/development.md` | — | `swift run make-fixtures` (earlier sets unchanged); `node --test`; mock-mode review of `?mock=data` in the line diff |
| 2 | Kinds, tools and summaries: the four tools off in both modes, their names and Settings descriptions, the four kinds, the summary's three groups; `docs/settings.md` | 1 | `swift test` (ids, region, defaults unchanged); `node --test` (kinds, no chooser yet, summary phrases in both vocabularies); `swift run make-fixtures`; mock-mode review of `settings.html?mock` and `?mock=data&mode=product` |
| 3 | The zip, XML and workbook readers: `zip.js`, `xml.js`, `workbook.js` | 1 | `node --test` (each refusal and limit, CRC, stored and deflated entries, the tokenizer and tree, every cell type and number format, the recorded budget workbook; the 200,000-cell benchmark) |
| 4 | The table model: `csv.js`, `table-diff.js`; `wholeSides` from `prose-diff.js`, `editScript` from `word-diff.js` | 1, 3 | `node --test` (records and lines, each table-diff rule, the recorded claims, breeds and budget changes, folds and rows; the 4 MiB CSV benchmark) |
| 5 | Table view and Spreadsheet view: `table-view.js`, the diff view's table body and placements under items, loading, the chooser, the one scroll's estimates for the three data views; Product's two defaults | 2, 4 | `node --test`; `swift test` (Product's defaults); `swift run make-fixtures`; mock-mode review of `?mock=data&mode=product`, `?mock=data&on=tableView,spreadsheetView` and `?notes`, a `--lines` target, and `?mock=book` unchanged |
| 6 | The settings model: `json-document.js`, `yaml-document.js`, `settings-diff.js` | 1, 4 | `node --test` (JSON with comments, every YAML row read and refused, lines, each settings-diff rule, the recorded prices, editor and site changes; the 1 MiB benchmark) |
| 7 | Settings view: `settings-view.js`, its body, swatches, Show more, loading and the chooser; Product's default | 5, 6 | `node --test`; `swift test`; `swift run make-fixtures`; mock-mode review of `?mock=data&mode=product` with `?notes`, and in Engineering mode with `?on=settingsView` |
| 8 | The notebook model: `text-patch.js`, `notebook.js`, `notebook-diff.js` | 1, 4, 6 | `node --test` (the synthetic patch against git's, nbformat refusals, each output kind, each notebook-diff rule, the recorded claims notebook; the 10 MiB benchmark) |
| 9 | Notebook view: `notebook-view.js`, its body, outputs, image comparisons, attachments, loading and the chooser; Product's default; README | 5, 8 | `node --test`; `swift test`; `swift run make-fixtures`; mock-mode review of `?mock=data&mode=product` with `?notes`, in Engineering mode with `?on=notebookView`, and in both image layouts |
