# Renderer comments — plan summary

## Goal

The user comments on what the data and document views show, as they already do on rendered Markdown and website pages:

- cells of a table or a workbook;
- a setting;
- a notebook cell, or text in it;
- text in a Word document;
- a slide, or text on it;
- a PDF page, or text in its changed text.

Each comment carries where it is in the file's own terms, so an agent finds it without Heres: a sheet and a range such as B4:C6 with their values, a setting's key path, a cell's number and id, a paragraph's number, a page's or a slide's number. A text file's comment also carries its lines. One click asks the agent to undo or keep a change in a Word document, a settings file or a table. Cards sit under what they're on, or beside a Word document's text, and each comment carries a screenshot while Screenshots is on.

This is step 5.3, `renderer-comments`, of [the roadmap's Modes](../../docs/modes-roadmap.md#order). It builds on:

- [`rendered-comments`](../rendered-comments/summary.md): the rendered fields, prose comments, Undo this and Keep this, screenshots, comments on newer versions;
- [`data-renderers`](../data-renderers/summary.md): the Table, Spreadsheet, Settings and Notebook views;
- [`document-renderers`](../document-renderers/summary.md): the Word, Slides and PDF views, and the paragraph numbers the Word model keeps;
- [`agents-outside-cli`](../agents-outside-cli/summary.md): Copy as message;
- [`review-comments`](../review-comments/summary.md): the review, its cards, delivery and replies.

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **What a comment holds.** A comment gains nine optional fields. Comments without them are unchanged.

  | Field | Holds | Limit |
  |---|---|---|
  | `sheet` | A workbook sheet's name on `side` | 1 to 100 UTF-16 code units, not blank |
  | `range` | Cells in A1 notation on `side`: `B4` or `B4:C6`. In a CSV or TSV file, row 1 is its first record, a header included | columns A to XFD, rows 1 to 1,048,576, the start's column and row at most the end's |
  | `values` | The range's cells on `side`, row by row, each as the grid shows it | exactly the range's size; at most 50 cells and 1,000 UTF-16 code units together |
  | `setting` | A setting's path from the document's root: keys as strings, list positions on `side` as integers from 0 | 1 to 32 segments, the keys together at most 500 UTF-16 code units |
  | `cell` | A notebook cell's number from 1 on `side` | 1 or more |
  | `cellId` | That cell's `id`, when the notebook gives one | 1 to 64 of `A–Z a–z 0–9 - _` |
  | `paragraph` | A Word paragraph's number from 1 on `side`, counting every paragraph of the body in order, those in tables included | 1 or more |
  | `pdfPage` | A PDF page's number from 1 on `side` | 1 or more |
  | `slide` | A slide's number from 1 on `side`, as PowerPoint numbers it, hidden slides included | 1 or more |

  - **One place.** A comment has at most one of: the website fields (`page`, `element`), the table fields (`sheet`, `range`, `values`), `setting`, the notebook fields (`cell`, `cellId`), `paragraph`, `pdfPage`, `slide`.
  - `values` needs `range`, and `cellId` needs `cell`.
  - `quote` doesn't come with the table fields or `setting`.
  - `side` comes with each new field, as it does with `quote`, `element` and `page`, and equals `lines.side` when both are present.
  - `lines` doesn't come with `sheet`, `paragraph`, `pdfPage` or `slide`, whose files git reads as binary.
  - **Lines.** A comment on a text file (CSV, TSV, settings, notebook) carries the `lines` and `diffLines` of what it's on, as prose comments do. Over 400 lines, it carries neither, and its other fields locate it.
  - **Values.** `values` is left out when the range holds more than 50 cells or their text passes 1,000 UTF-16 code units.
- **Where comments are made.** In either mode, with the Reviews tool on, in the diff pane and in each section of the one scroll.

  | View | The user marks | The comment holds |
  |---|---|---|
  | Table view | cells | `range`, `values`, `side`, and the `lines` and `diffLines` of their rows |
  | Spreadsheet view | cells | `sheet`, `range`, `values`, `side` |
  | Spreadsheet view | a sheet's Comment | `sheet`, `side` |
  | Settings view | a setting's Comment, or text selected in settings | `setting`, `side`, `lines`, `diffLines` |
  | Notebook view | a cell's Comment | `cell`, `cellId`, `side`, `lines`, `diffLines` |
  | Notebook view | text selected in a cell | the same, and `quote` |
  | Word view | text selected | `quote`, `side`, `paragraph` |
  | Slides view | a slide's Comment | `slide`, `side` |
  | Slides view | text selected in a slide | the same, and `quote` |
  | PDF view | a page's Comment | `pdfPage`, `side` |
  | PDF view | text selected in a changed page's text | the same, and `quote` |
  | Word, Settings, Table and Spreadsheet views | Undo this or Keep this on a change | the change's fields, and the text "Undo this change." or "Keep this change." |

  - **Marking cells.**
    - A click on a cell selects it. Shift-click extends the selection to the rectangle from the first cell. A click on a row number selects its row, and on a column letter its column over the sheet's rows; Shift-click extends them too.
    - The selection is highlighted as a spreadsheet's is. It stays within one grid.
    - Dragging still selects text. Text selected across cells counts as the rectangle from the cell it starts in to the cell it ends in.
    - A cell selection and a text selection replace each other. Esc, a click in the view outside the grid's cells, row numbers and letters, and showing another file clear it.
  - **A unit's Comment.** Pointing at a setting, a notebook cell's label, a slide's label, a page's label or a sheet's heading shows Comment, which opens the editor on it at once.
  - **Comment and ⇧⌘K** use the shown file view's cell selection or text selection when it holds one, else they comment on the file, as now.
  - **Text selected across units** comments on the one unit holding it. Across settings, it comments on their closest common group. Across notebook cells, slides or pages, or across settings without a common group, it refuses with a notice.
  - **Undo this and Keep this** show on pointing at a change, in a file whose view shows it changed:
    - in a Word document, as in rendered Markdown;
    - on a setting changed, added or removed;
    - on a changed cell, and on an added or removed row's number, in a CSV or TSV file or in a sheet whose cells changed.

    A click adds a draft at once, which can be edited or deleted like any.
- **Screenshots.** While Screenshots is on, each new comment and Undo/Keep draft in these views takes one, as in rendered prose: of the selected cells, the unit, the selection or the change. Settings' description of Screenshots names comments in file views too.
- **Cards.**
  - **Under what they're on**, after its notes:
    - a range's cards under its last row, in a workbook too;
    - a sheet's cards under its heading;
    - a setting's under it;
    - a notebook cell's under the cell;
    - a slide's at the end of its card;
    - a page's under the page.

    A sheet, a fold or a row holding a card or the editor opens.
  - **Word** comments sit in the prose margin beside the document, with their quotes highlighted, as rendered Markdown's do.
  - **Highlights.** A range's cells are highlighted, the current comment's more strongly. The current comment's setting, notebook cell, slide or page is outlined.
  - **Labels.** A card names its place: "Budget · B4:C6", "prices › cats", "Cell 3", "Slide 4", "Page 3". A Word card names its file, as a prose card does.
  - **Top.** File comments, and comments not found, show at the top, with Changed since in plain words or Outdated in git words.
- **Finding a comment again** on its own place follows [the rule under Approach](#approach). Only comments on the working tree can drift, since a commit or a range shows the same files each time.
- **Newer versions.** A Word comment's quote is searched on later versions of its file, as a rendered Markdown comment's is, with "From your review of …". Other comments in these views stay on their own place.
- **Agents.**
  - `heres review`, the prompt hook and the MCP review tools print the new fields. The compact form also leaves out `values`.
  - The `heres` skill gains a reference file, `file-views.md`, named in `SKILL.md`. It covers:
    - each field, and how to reach it: the CSV row count, a sheet and range in a workbook, a key path, a cell's id or number, the paragraph count, page and slide numbers;
    - `values` as the grid shows them;
    - Undo this and Keep this on a range or a setting;
    - reading the screenshot.
  - The MCP review tools' descriptions and the server's instructions name the new fields.
  - Copy as message gives each comment's sheet, range, values, setting, cell, paragraph, PDF page or slide.
- **Mock mode.** Comments are made in `?mock=data` and `?mock=office`, whose sets hold every view's changes. No fixture changes.
- **Docs:**
  - `docs/cli.md` and `docs/mcp.md`: the new fields;
  - `docs/settings.md`: Screenshots in file views;
  - README: comments on cells, settings, notebook cells, Word text, slides and PDF pages;
  - `docs/modes-roadmap.md`: the comments table gains slides, and says which views offer Undo this and Keep this.

## Out of scope

- **Newer versions,** except Word quotes: settings by key, slides by their deck id and notebook cells by id could follow later.
- **Quote highlights** in slides, notebook cells and PDF text. Their cards show the quote, and the unit is outlined.
- **Undo this and Keep this** on notebook cells, slides, PDF pages, added or removed columns, and added or removed sheets.
- Rectangles on images and on PDF pages' drawings, and selecting text on a page's drawing.
- Copying selected cells, and moving the cell selection with the keyboard.
- Sending these marks with Send Selection (⌘↩), and `heres selection` reporting them.
- Agent notes on cells, settings, slides or pages. Notes stay on files and lines.
- Comments on a whole version, and on chart sheets.

## Approach

- **GitCore.** `ReviewComment` gains `part`, one of the new places, with its rules and its coded form, flat beside the other fields. No bridge request is added: `setReview` and `sendReview` carry the new fields, which GitCore checks.
- **The CLI.** The compact form also leaves out `values`. No new command.
- **Pure modules,** each tested under node:
  - `prose-comments.js` gains Word's rules: `paragraph` in place of `lines`, and finding a quote near its paragraph;
  - `table-comments.js`: a cell rectangle's fields on a side, table changes, and finding a range;
  - `unit-comments.js`: settings, notebook cells, slides and pages: a unit's fields, a selection's unit, setting changes, and finding a comment's unit;
  - `review.js`: the new places' card labels, and the lines and diff lines of hunk rows, shared by prose and the new modules;
  - `review-message.js`: the new fields in Copy as message.

  `settings-diff.js` gives each list position on both sides, and `notebook-diff.js` each cell's number on both sides.
- **Views.**
  - The Word view draws through the prose view, with its margin, highlights, Undo/Keep and selection.
  - `table-view.js` keeps the cell selection, highlights ranges, places cards under rows and headings, and offers the sheet's Comment and Undo/Keep.
  - `settings-file-view.js`, `notebook-view.js`, `slides-view.js` and `pdf-view.js` place cards under units, outline the current one, offer a unit's Comment, and report selected text by unit through `selected-text.js`. The settings view also offers Undo/Keep.
  - `diff-view.js` and `changes-scroll-view.js` report the shown view's mark, and pass the units' Comment and changes' actions to the page, as they pass prose's.
- **The page** (`main.js`) turns a mark into a comment through the module of the shown view's kind, takes its screenshot, and opens the editor or adds the draft.

**A cell rectangle's fields.** This is a decision; `table-comments.js` implements it:

1. **The rectangle** is a run of the grid's rows (its header first) and a run of its merged columns.
2. **A cell is on `old`** unless its row or column was added, and **on `new`** unless its row or column was removed.
3. **The side** is `old` when every cell of the rectangle is on `old` only, else `new`.
4. **The range** spans the side's cells in the rectangle: from the smallest to the largest row number, and the first to the last column letter, on that side. A removed row's number and a removed column's letter are its old ones.
5. **The values** are the range's cells on the side, row by row, each as the grid shows it: `shownText` of its text, or of its old text on `old`. They're left out over 50 cells or 1,000 UTF-16 code units.
6. **The lines,** in a CSV or TSV file, are those of the rows' records on the side, from their hunk rows, as `selectedLines` gives them.

**A unit's side and number.** This is a decision; `unit-comments.js` implements it:

1. **A unit** is a setting entry, a notebook cell, a slide or a page.
2. **Its side** is `old` when it was removed, else `new`. A text selection's side follows the prose rule: `old` when every selected character is deleted text.
3. **Its number on a side:**
   - a notebook cell's index from 1 among that side's cells;
   - a slide's position;
   - a page's index from 1.
4. **A setting's path** takes each list position on the side. An entry whose path is empty, the document's root, gives a comment on its lines.
5. **Text selected across settings** gives their longest common path, with the lines of all of them. With no common segment, it refuses.

**Finding a comment on its own place.** This is a decision; `table-comments.js` and `unit-comments.js` implement it, and `prose-comments.js` for Word:

1. **By lines.** A comment with `diffLines` is located by `locateComment`. In place or moved, it goes under the unit holding its located lines' last row. A range's highlight is the rows holding its located lines, in its columns on its side. Outdated, it goes to the top.
2. **By place.** A comment without `diffLines` is found on its side:
   - `sheet` and `range`: the sheet of that name, then the rows and columns of those numbers and letters, all present; with `values`, the cells must still show them;
   - `sheet` alone: the sheet's heading;
   - `setting`: the entry with that path;
   - `cell`: the cell with `cellId` when it has one, else with that number;
   - `slide`, `pdfPage`: the slide or page with that number.
3. **A quote** in a notebook cell, a slide or a page must be in that unit's text on its side, whitespace runs as one space.
4. **Word.** A quote is searched as in prose, nearest to its `paragraph`. A comment with `paragraph` and no quote, from a change of pictures alone, goes beside the item of that paragraph.
5. **Not found** goes to the top with Changed since.

## Dependencies

None added. Swift 6.4.4 (tools 6.0, Swift 6 language mode), Node 24.9, macOS 14 and git ≥ 2.36 at runtime, unchanged. No git command, bridge request or Apple framework is added. Screenshots use the existing `screenshot` request.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Marking cells | Click and Shift-click, rows and columns by their headers, as in a spreadsheet; text selection still maps to cells (chosen) | — |
| Undo this, Keep this | Word, settings, and table cells and rows, which agents undo reliably (chosen) | Users wanting them on slides or notebook cells |
| Newer versions | Word quotes only (chosen) | Users missing settings or slide comments on the agent's fix: follow them by key, deck id and cell id |
| Field names | One field per place, flat beside the others; `pdfPage`, since `page` is a website address | — |
| Values | As the grid shows them, up to 50 cells and 1,000 code units, else left out: enough to confirm a range without filling the hook's budget | Agents missing cut values |
| Lines over 400 | Left out with their diff lines, the other fields locating the comment; prose still refuses | — |
| A quote with cells or a setting | None: the range's values and the setting's lines show what the user saw | — |
| Quote highlights in slides, notebooks and PDF text | None; the unit is outlined and the card shows the quote | Long slides or cells where the quote is hard to see |
| Settings selection across groups | Their common group, else refused | Users commenting on unrelated settings at once |

## Risk and rollback

- **Blast radius:**
  - the review's comment model, the state file, and every agent-facing review output;
  - the Word view, which moves onto the prose view;
  - the table, settings, notebook, slides and PDF views, which gain selection, controls and cards;
  - the diff view's and the one scroll's selection reporting, and `addComment` in the page;
  - the settings and notebook models, which gain positions and numbers per side.
- **Read-only guarantee:** unchanged. No git command or bridge request is added. Comments and screenshots are written where they are today, in Heres' Application Support folder.
- **What could break:**
  - **Engineering parity.** These views are off in Engineering mode unless turned on. The line diff and its comments don't change. Rendered Markdown's prose comments keep their tests; the Word view's move onto the prose view keeps the document-renderers mock reviews passing.
  - **Selection.** The grid's clicks select cells instead of placing a caret, and its text selection still works for copying. A cell selection and a text selection never both hold.
  - **The agent's context.**
    - A comment carries one place, and no quote with cells or a setting. At their limits, the new fields add about 1,300 characters, less than `quote`, `page` and `element` together. The hook's forms keep the review within its 9,000 characters, and the compact form drops `values`.
    - `file-views.md`, `SKILL.md`, and the MCP texts stay under their caps (`SkillTests`, `MCPToolsTests`).
  - **Version skew.** `Review` decoding rejects unknown keys. An older `heres` reading a state file written by a newer app fails on the new fields. The CLI ships inside the app, so only an old command linked by hand is affected.
  - **Performance.** Locating comments runs per drawn file, over its units. A range's values check reads the shown cells.
- **Stored data.** No preference or file is added. The state file's comments carry the new fields.
- **Rollback:**
  - Revert the steps' commits on `modes`, or don't merge `modes`.
  - A reverted app reads no review written with the new fields, since reviews live while their window is open.

## Step index

Expected size: about 5,500 lines including tests. A large plan:

- the model for agents;
- Word comments, with the labels and messages of every new place;
- tables, as a model then its view, with the views' shared plumbing;
- the other units, as a model, then settings and notebooks, then slides and pages.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Renderer comments for agents: `ReviewPart` on `ReviewComment` with its rules and coded form; the compact form without `values`; the MCP texts; the skill's `file-views.md`; `docs/cli.md`, `docs/mcp.md` | — | `swift test` (each field's validation and refusal, the one-place rule, round trips, printed and compact forms, the hook within its budget, the skill's and MCP texts' caps) |
| 2 | Comments on Word documents: the Word view on the prose view, `paragraph` in `prose-comments.js`, Undo/Keep, newer versions; every new place's card label and Copy as message lines | 1 | `node --test` (Word's selection, changes and finding rules on the `office` set; labels and messages for each place in both vocabularies); mock-mode review of `?mock=office&mode=product`, and `?mock=book&mode=product` unchanged |
| 3 | The table comments model: `table-comments.js` (a rectangle's fields, table changes, finding a range), the shared lines of hunk rows in `review.js` | 1 | `node --test` (each rule on small tables and on the `data` set's claims, breeds and budget changes) |
| 4 | Comments on tables: the cell selection, range highlights, cards under rows and headings, the sheet's Comment, Undo/Keep on cells and rows; the views' marks, units' Comment and changes' actions through the diff view, the one scroll and the page; Screenshots' description; `docs/settings.md` | 2, 3 | `node --test`; mock-mode review of `?mock=data&mode=product` and `?mock=data&on=tableView,spreadsheetView` |
| 5 | The unit comments model: `unit-comments.js` (settings, notebook cells, slides, pages), list positions per side in `settings-diff.js`, cell numbers per side in `notebook-diff.js` | 1, 3 | `node --test` (each rule on small documents and on the `data` and `office` sets; settings and notebook tests unchanged but for the new fields) |
| 6 | Comments on settings and notebooks: their views' Comment, selection, cards, outlines, and Undo/Keep on settings | 4, 5 | `node --test`; mock-mode review of `?mock=data&mode=product`; launch, asked first, on a scratch repository with a CSV and a JSON file, then `heres review` |
| 7 | Comments on slides and PDF pages: their views' Comment, selection, cards and outlines; README, the roadmap's comments table | 6 | `node --test`; mock-mode review of `?mock=office&mode=product` in both image layouts; launch, asked first, on a scratch repository with a Word document and a PDF |
