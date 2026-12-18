# Step 1 — Renderer comments for agents

## Goal

A review comment can carry where it is in a file view: cells with their sheet, range and values, a setting's path, a notebook cell, a Word paragraph, a PDF page or a slide. GitCore checks these fields wherever a review is read: from the page's `setReview` and `sendReview`, and from the state file. `heres review`, the hook and the MCP review tools print them. The skill and the MCP texts tell agents how to find each one.

No view makes such comments yet. Steps 2 to 7 do.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/Review.swift` | `ReviewPart`, `CellRange` and `SettingKey`; `ReviewComment.part` with its rules; the coded form's new keys |
| `Sources/heres-cli/ReviewOutput.swift` | The compact form also leaves out `values` |
| `Sources/heres-cli/MCPTools.swift` | `read_reviews`' description and the reviews group's instruction name the new fields |
| `plugin/skills/heres/file-views.md` | New: the fields, and how to find and act on each |
| `plugin/skills/heres/SKILL.md` | The review row names `file-views.md` |
| `Tests/GitCoreTests/ReviewTests.swift` | Each field's limits and refusals, the place rules, round trips |
| `Tests/GitCoreTests/SkillTests.swift` | `file-views.md` joins the reference files |
| `Tests/CLITests/ReviewOutputTests.swift` | Printed fields, and the compact form without `values` |
| `Tests/CLITests/HookTests.swift` | Comments with cells at their limits, within the hook's budget |
| `Tests/CLITests/MCPToolsTests.swift` | `read_reviews`' description names each new field |
| `docs/cli.md`, `docs/mcp.md` | The new fields, and the compact form |

## Change surface

### Types (`Review.swift`)

```swift
/// Where a comment is in a file view: cells, a setting, a notebook cell, a Word paragraph, a PDF page or a slide.
public enum ReviewPart: Sendable, Equatable {
    /// A workbook's sheet, a range on it or in a CSV or TSV file, or both, with the range's values as the grid shows them.
    case cells(sheet: String?, range: CellRange?, values: [[String]]?)
    /// A setting's path from the document's root.
    case setting([SettingKey])
    case notebookCell(number: Int, id: String?)
    case paragraph(Int)
    case pdfPage(Int)
    case slide(Int)
}

/// A key in a setting's path: an object's key, or a list position from 0.
public enum SettingKey: Sendable, Equatable {
    case key(String)
    case position(Int)
}

/// Cells in A1 notation: one cell, or the rectangle from the first to the last.
public struct CellRange: Sendable, Equatable, CustomStringConvertible {
    /// Column numbers from 1 (A) and row numbers from 1.
    public let columns: ClosedRange<Int>
    public let rows: ClosedRange<Int>
    /// Parses `B4` or `B4:C6`: columns A to XFD, rows 1 to 1,048,576, the first's column and row at most the last's.
    public init(_ text: String) throws(GitError)
}

let range = try CellRange("B4:C6") // columns 2...3, rows 4...6; description "B4:C6"; CellRange("B4").description == "B4"
```

- Letters are uppercase. `description` writes one cell's range as one cell.
- A malformed range throws `invalidRequest(field: "range", reason: "expected A1 notation such as B4 or B4:C6")`. A range whose last cell comes before its first throws with "ends before it starts".

`ReviewComment` gains a stored `part: ReviewPart?` and an init parameter `part: ReviewPart? = nil`, after `screenshot`. Its limits are public constants:

| Constant | Value |
|---|---|
| `maxSheet` | 100 UTF-16 code units |
| `maxValueCells` | 50 |
| `maxValues` | 1,000 UTF-16 code units, the cells together |
| `maxSettingKeys` | 32 segments |
| `maxSettingKeyText` | 500 UTF-16 code units, the keys together |
| `maxCellId` | 64 characters |

### Rules

The init validates, in this order, and throws `invalidRequest` naming the field:

1. **Cells.**
   - A sheet or a range is required: `sheet`, "is required without a range".
   - `sheet` is 1 to `maxSheet` UTF-16 code units, not blank.
   - `values` requires a range: "requires a range".
   - `values` has the range's size: "expected 3 rows of 2 cells, the range's size".
   - At most `maxValueCells` cells: "has more than 50 cells". Their texts together at most `maxValues`: "is longer than 1000 UTF-16 code units together". A cell may be empty.
2. **A setting.**
   - 1 to `maxSettingKeys` segments: `setting`, "expected 1 to 32 keys and positions".
   - Positions are 0 or more: `setting[2]`, "expected 0 or more".
   - Keys may be empty. They're `maxSettingKeyText` UTF-16 code units together at most.
3. **A notebook cell.** `cell` is 1 or more. `cellId` is 1 to `maxCellId` of `A–Z a–z 0–9 - _`: "expected 1 to 64 letters, digits, - or _", as nbformat allows.
4. **Numbers.** `paragraph`, `pdfPage` and `slide` are 1 or more: "expected 1 or more".
5. **One place.** `page` (with `element`) and `part` don't come together: the part's first key, "can't come with a page".
6. **No quote** with cells or a setting: `quote`, "can't come with cells or a setting".
7. **No lines** with a sheet, a paragraph, a PDF page or a slide, whose files are binary: `lines`, "can't come with a sheet, paragraph, pdfPage or slide".
8. **Side.** `side` is needed with a part, as with a quote, an element or a page. The messages become "is required with a quote, an element, a page or a place in a file" and "requires a quote, an element, a page or a place in a file". It still equals `lines.side`.

The existing rules stand. `lines` without `diffLines` stays allowed only with `page`. A comment on a text file over 400 lines carries neither, and its part locates it.

### The coded form

The part is coded flat, beside the other fields, each key absent when it doesn't apply:

| Part | Keys |
|---|---|
| `cells` | `sheet` (string), `range` (string, as `description` writes it), `values` (array of arrays of strings) |
| `setting` | `setting`: an array of strings and integers |
| `notebookCell` | `cell` (integer), `cellId` (string) |
| `paragraph`, `pdfPage`, `slide` | that key, an integer |

```json
{"number": 3, "commit": "…", "file": "budget.xlsx", "sheet": "Budget", "range": "B4:C5", "values": [["Cats", "12"], ["Dogs", "14"]], "side": "new", "text": "…"}
{"number": 4, "commit": "…", "file": "prices.json", "lines": {"side": "new", "start": 7, "end": 7}, "diffLines": […], "setting": ["plans", 1, "price"], "side": "new", "text": "…"}
```

- **Reading** rejects unknown keys as now, and these, naming the field:
  - keys of two places, by rule 5's message or "can't come with" the other place's key;
  - `values` that isn't an array of arrays of strings: "expected rows of strings";
  - a `setting` item that's neither a string nor an integer: "expected a key or a position".
- Every entry point reading a review gets the fields: the page's `setReview` and `sendReview`, the state file, and `heres review reply`'s check of comment numbers.

### What agents get (`ReviewOutput.swift`, `MCPTools.swift`)

- `heres review`, `--wait`, the hook and the MCP review tools print the fields as coded.
- **The compact form**, used when a review doesn't fit and when quoted lines are off, also leaves out `values`, as it leaves out `diffLines` and `element.html`.
- **`read_reviews`' description** adds, in its list of fields:
  - sheet and range, cells in A1 notation on side, and values, their texts as shown, absent as diffLines are;
  - setting, a path of keys and list positions from 0;
  - cell and cellId, a notebook cell's number from 1 and its id;
  - paragraph, a Word paragraph's number;
  - pdfPage, and slide.
- **The reviews group's instruction** says to find file-view comments by these fields as well as by the quote.
- Both stay within their caps: `AgentCosts.mcpToolGroup` and `AgentCosts.mcpInstructions`.

### The skill

`file-views.md`, at most `AgentCosts.skillReference` (4,000) bytes, for comments with `sheet`, `range`, `setting`, `cell`, `paragraph`, `pdfPage` or `slide`:

- **The fields**, each on `side`:
  - `range` in A1 notation. In a CSV or TSV file, row 1 is the first record, a header included, as a spreadsheet opening it counts. A record may span lines, and `lines` gives them exactly. In a workbook, `sheet` names the sheet; a `sheet` without `range` is on the whole sheet.
  - `values`: the cells as Heres' grid shows them. Dates are `YYYY-MM-DD`, percents end in `%`, other numbers show as Excel's General does, and a formula without a value shows `=` and its formula. Texts are cut at 200 characters with "…". It's absent for large ranges and in the compact form.
  - `setting`: strings are keys, integers are list positions from 0 on `side`; `["plans", 1, "price"]` is `plans[1].price`.
  - `cell`: the notebook cell's number from 1; `cellId`, its `id`, to edit it by when present.
  - `paragraph`: counted from 1 over every paragraph of the document's body in order, those in tables included, not those in text boxes, headers, footers or notes. Trust the quote's words over the number.
  - `pdfPage`: the page's position in the file, not its printed number. A PDF is often built from another file: change that source when there is one.
  - `slide`: the slide's position, hidden slides included. A quote may be in its speaker notes.
- **Finding it.** Text files carry `lines` and `diffLines` up to 400 lines, as other comments do. Binary files (workbooks, Word, PDFs, decks) carry none: read them with a library, such as openpyxl, python-docx or python-pptx, at the place the fields give.
- **Undo this change** on cells or a setting restores what the version before the change had there: the commit's first parent, `HEAD` for the uncommitted changes, or `base` for a range, read with `git show <rev>:<file>`. On `old`, put back what was removed. On `new`, take out what was added, or put back the old value.
- **Keep this change** asks to leave it. Reply that it stays.
- **Screenshots** and replies are as `rendered.md` and `reviews.md` say.

`SKILL.md`'s review row becomes: "`reviews.md`, `rendered.md` for comments with a `quote` or a `page`, and `file-views.md` for comments with cells, a setting, a cell, a paragraph, a PDF page or a slide". `SKILL.md` stays under `AgentCosts.skillCore`.

### Docs

- `docs/cli.md`: the review's paragraph lists the new fields after the rendered ones. The compact form's line names `values`.
- `docs/mcp.md`: the rendered fields' paragraph names the new ones.

## Verification

`swift test`:

- `ReviewTests`:
  - each field at its limits accepted: a sheet of 100 UTF-16 code units; `A1` and `XFD1048576`; values of 50 cells and 1,000 code units, empty cells included; a setting of 32 segments and keys of 500 code units together; an empty key; position 0; `cellId` of 64 characters; numbers of 1;
  - each refused one past its limit, with its field and reason: a blank sheet; `range` malformed (`b4`, `A0`, `XFE1`, `A1048577`, `B4:`), and ending before it starts; values off the range's size, over 50 cells or 1,000 code units; no segments, 33 segments, a negative position, keys over 500; `cell` 0, a `cellId` with a space or of 65 characters; numbers of 0;
  - `values` without a range; `cellId` without `cell`; neither sheet nor range;
  - a part with a page; a quote with cells and with a setting; lines with a sheet, a paragraph, a PDF page and a slide, and accepted with a range or a setting;
  - `side` required with each part, and equal to `lines.side`;
  - `CellRange`'s description for one cell and for a rectangle;
  - a review with each part round-trips through its coded form; two places' keys, `values` of numbers and a `setting` item of `true` are rejected naming their field.
- `ReviewOutputTests`: each part prints as coded; without quoted lines, comments leave out `values` and keep `sheet` and `range`.
- `HookTests`: three comments with cells, values at 1,000 code units and texts at 2,000, fit only compact and are added without their values, within 9,000 characters.
- `SkillTests`: `file-views.md` is named in `SKILL.md` and within the reference cap; the core within its cap.
- `MCPToolsTests`: `read_reviews`' description names `sheet`, `range`, `values`, `setting`, `cell`, `cellId`, `paragraph`, `pdfPage` and `slide`; the group and the instructions within their caps.

## Left for later

- Making these comments in the page, their cards and Copy as message: steps 2 to 7.
