# Step 1: the `data` fixture set

## Goal

A scripted repository holds the data files the four views show: a pet insurance team's data folder, edited by its owner and by Claude. `make-fixtures` records it as `?mock=data`. It records the whole-file patches of every CSV, TSV, JSON, YAML and notebook change, and both sides' contents of every workbook change, in this set and in any later one. Nothing renders differently yet: the set shows in the line diff.

## Files affected

| File | Change |
|---|---|
| `Sources/RepoBuilder/Zip.swift` | New: writes a zip from named entries, deflated, with fixed times |
| `Sources/RepoBuilder/DataRepo.swift` | New: the `data` history, its uncommitted changes and its workbooks |
| `Sources/make-fixtures/main.swift` | `FileKind` gains the new extensions; `recordData()`; `dataNotes(hash:)`; the run records the set |
| `web/test/fixtures/data.json` | New, generated |
| `web/test/fixtures/data-notes.json` | New, generated |
| `docs/development.md` | The `data` set, and that every set records the new kinds' reads |

## Change surface

### `Zip.swift`

```swift
/// Writes a zip archive of `entries` in order: each deflated with Foundation's zlib (raw DEFLATE) unless `stored`, with a fixed modification time.
public enum Zip {
    public static func archive(_ entries: [(name: String, data: Data)], stored: Bool = false) throws -> Data
}

try repo.write("reports/budget.xlsx", bytes: try Zip.archive(Workbook.parts(budgetV1)))
```

- Entries carry their CRC-32, sizes and the UTF-8 flag, and a central directory follows them. No Zip64, no extra fields.
- The time and date fields are fixed, so the same entries give the same bytes and the fixtures' hashes stay put from run to run.
- `NSData.compressed(using: .zlib)` writes raw DEFLATE (RFC 1951), which `DecompressionStream('deflate-raw')` reads.

### `DataRepo.swift`

```swift
/// The repo the `data` web fixtures are recorded from: a pet insurance team's data folder, edited by its owner and by Claude.
/// Later tests find its commits by subject, so the subjects are part of its contract.
public enum DataRepo {
    public static func make() throws -> RepoBuilder
}
```

Its workbooks are built from a small description: sheets of rows of typed cells, shared strings, a styles part with date and percent formats. A private helper turns that into the parts an `.xlsx` holds:

- `[Content_Types].xml`;
- `_rels/.rels`;
- `xl/workbook.xml`, with `sheetId`s;
- `xl/_rels/workbook.xml.rels`;
- `xl/sharedStrings.xml`;
- `xl/styles.xml`, with `numFmts` and `cellXfs`;
- `xl/worksheets/sheetN.xml`.

They're laid out as Excel writes them, in the transitional namespace with `r:` relationship ids.

**History** (subjects are the contract; "Claude" commits carry the Co-Authored-By trailer, as in `BookRepo`):

| Subject | Author | Changes |
|---|---|---|
| Start the data folder | you | Adds every file below in its first version |
| Fix two claim amounts | Claude | `data/claims.csv`: two cells changed, one row removed, two rows added near the end |
| Add a region column | you | `data/claims.csv`: a `Region` column inserted between two others, and one cell changed |
| Raise cat prices and add Premium | Claude | `site/prices.json`: a price changed, a brand color changed, a plan added to `plans` (items with `id`), a key removed |
| Update the budget | Claude | `reports/budget.xlsx`: cells changed (a number, a date, a percent), a formula changed with the same cached value, a row added, sheet `Notes` renamed `Assumptions`, sheet `Q3` added |
| Retitle the site and tidy settings | you | `config/site.yaml`: the title, a nav item's name, the block scalar's text, a value under an anchor's merge; `.vscode/settings.json`: a value changed, a comment edited, a trailing comma added |
| Rerun the claims analysis | Claude | `analysis/claims.ipynb`: a Markdown cell edited, a code cell's source edited, its PNG chart replaced, a cell added, a cell removed, run counts changed on every cell |
| Add breeds and a deploy file | you | Adds `data/breeds.tsv` and `deploy/app.yaml` (two documents) |
| Fix a breed and scale the deploy | Claude | `data/breeds.tsv`: a cell changed; `deploy/app.yaml`: a value changed |

**First versions:**

- `data/claims.csv`: a header (`Claim`, `Pet`, `Species`, `Amount`, `Date`, `Status`) and 30 records. One quoted field holds a comma, and one holds a line break, so a record spans two lines.
- `site/prices.json`: `currency`, `prices` (`cats`, `dogs`), `colors` with hex strings (`brand`, `accent`), and `plans`, a list of objects with `id`, `name` and `monthly`.
- `.vscode/settings.json`: JSON with `//` and `/* */` comments.
- `config/site.yaml`, which uses:
  - a mapping of scalars;
  - a nav sequence of `- name: … / url: …`;
  - a `description: >` folded block scalar;
  - a flow sequence `tags: [pets, insurance]`;
  - a `defaults: &defaults` anchor merged into two sections with `<<: *defaults`;
  - a quoted string with an escape.
- `reports/budget.xlsx`, with sheets `Budget` and `Notes`:
  - `Budget`: a header row; 12 rows of numbers, one with a date format, one with a percent format; and a `SUM` formula with its cached value.
  - `Notes`: two rows of text.
- `analysis/claims.ipynb`, nbformat 4.5, every cell with an `id`, `language_info.name` `python`, and these cells:
  - a Markdown title;
  - a code cell with a `stream` output;
  - a code cell whose `execute_result` has `text/plain` and `text/html`;
  - a code cell whose `display_data` is a small PNG chart;
  - a Markdown cell with an `attachment:` image;
  - a code cell with an `error` output whose traceback holds ANSI colors.

  The PNGs are base64 constants, as `BookRepo`'s images are.
- `deploy/app.yaml` (added later): two documents separated by `---`.

**Uncommitted:**

- `data/claims.csv`: one cell changed.
- `site/prices.json`: a price changed.
- `data/new-signups.csv`: new, untracked.

### `make-fixtures`

- `FileKind` records, in every set, by extension, ignoring case:
  - whole-file patches (`full: true` on `fileDiff` and `uncommittedDiff`) for `csv`, `tsv`, `tab`, `json`, `jsonc`, `yaml`, `yml` and `ipynb`, as for documents;
  - `content` of both sides for `xlsx` and `xlsm`, as for images. Untracked ones record `content` of the working file.

  Its doc says it follows `web/js/file-kinds.js`.
- `recordData()` records like `recordBook()`: `repoInfo`, `refs`, `tracks`, `worktrees`, the log, every commit's changes, and the uncommitted changes. It writes `data.json` and `data-notes.json`.
- **The note set** (`dataNotes(hash:)`), one note on each of:
  - `data/claims.csv`, on the lines of the record that spans two lines, in Fix two claim amounts;
  - `site/prices.json`, on the cats price's line, in Raise cat prices and add Premium;
  - `config/site.yaml`, on an unchanged key's line, which shows at the top of the Settings view;
  - `analysis/claims.ipynb`, on a line inside the chart cell, in Rerun the claims analysis;
  - `reports/budget.xlsx`, a file note, in Update the budget.

## Verification

- `swift run make-fixtures`:
  - writes `data.json` and `data-notes.json`;
  - leaves `scripted.json`, `website.json`, `book.json` and `folder.json` byte-for-byte unchanged, since none of their repositories holds the new extensions;
  - running it twice writes the same `data.json`.
- `swift test`: unchanged, passing.
- `node --test 'web/test/**/*.test.js'`: unchanged, passing.
- **Mock-mode review of `?mock=data`, in the line diff:**
  - every commit's files list;
  - the CSV's column insertion as a line diff;
  - the workbook's sizes for a binary file;
  - the notebook's JSON lines;
  - the uncommitted changes with the new CSV;
  - `?mock=data&notes` showing the five notes;
  - `?mock=data&mode=product` loading.

## Left to later steps

The kinds and tools (step 2), and each view (steps 5, 7, 9). The model steps read these fixtures through `recordedDiff` and recorded `content` replies.
