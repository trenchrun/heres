# Step 1: the `office` fixture set

## Goal

A scripted repository holds the files the three views show: a pet insurance team's office files, edited by its owner and by Claude. It has Word documents, a slide deck and PDFs. `make-fixtures` records it as `?mock=office`, with both sides' `content` of every Word document and deck change, in this set and in any later one. Nothing renders differently yet: the set shows in the line diff, its files as binary with their sizes.

## Files affected

| File | Change |
|---|---|
| `Sources/RepoBuilder/PDFWriter.swift` | New: writes a PDF from pages of text, rectangles and a logo |
| `Sources/RepoBuilder/OfficeParts.swift` | New: a Word document's and a deck's parts from a small description |
| `Sources/RepoBuilder/OfficeRepo.swift` | New: the `office` history, its uncommitted changes and its files' versions |
| `Sources/make-fixtures/main.swift` | `FileKind` gains `word` and `slides`; `recordOffice()`; `officeNotes(hash:)`; the run records the set |
| `web/test/fixtures/office.json` | New, generated |
| `web/test/fixtures/office-notes.json` | New, generated |
| `docs/development.md` | The `office` set, and that every set records Word documents' and decks' `content` |

## Change surface

### `PDFWriter.swift`

```swift
/// Writes a PDF of `pages` in order: Helvetica text, filled rectangles and a small RGB logo, with no dates or ids, so the same pages give the same bytes.
public enum PDFWriter {
    public struct Page { public let width, height: Double; public let rotation: Int; public let items: [Item] }
    public enum Item { case text(String, x: Double, y: Double, size: Double), rectangle(x: Double, y: Double, width: Double, height: Double, rgb: UInt32), logo(x: Double, y: Double, width: Double) }
    public static func document(_ pages: [Page], title: String) -> Data
}

try repo.write("marketing/brochure.pdf", bytes: PDFWriter.document(brochure(prices: .spring), title: "Brochure"))
```

- **Objects:** a catalog, a page tree, one page object and one content stream per page, one Helvetica font, one image XObject for the logo, and an `/Info` dictionary with `/Title`. Content streams aren't compressed. The cross-reference table holds each object's offset.
- **The logo** is an 8 × 8 raw RGB image (`/DeviceRGB`, 8 bits) with black pixels. Its object comes first, right after the header, so its NUL bytes fall within git's first 8,000 bytes and git reads the file as binary.
- **`rotation`** is the page's `/Rotate`: 0, 90, 180 or 270.
- **`title`** changes only the `/Info` dictionary, so two documents with the same pages and different titles look the same.

### `OfficeParts.swift`

Internal to `RepoBuilder`, as `DataRepo`'s `Workbook` is. Each builder turns a description into the named parts `Zip.archive` takes. Parts are laid out as Word and PowerPoint write them: the transitional namespaces with `w:`, `a:`, `p:`, `r:`, `wp:`, `pic:`, `mc:`, `v:` and `m:` prefixes, `[Content_Types].xml`, and `_rels/.rels` naming the main part.

- **A Word document** (`Docx`): blocks of headings (by `Heading n` and `Title` styles, or by a custom style with `w:outlineLvl`), paragraphs, list items (`w:numPr` with a `numId` and level), tables (rows of cells, `w:tblHeader`, `w:vMerge`), and pictures. Runs carry bold, italic, underline, strike, line breaks and tabs, hyperlinks (external, through a relationship, or `w:anchor`), and tracked insertions and deletions. It writes:
  - `word/document.xml`, `word/_rels/document.xml.rels`;
  - `word/styles.xml`, with the heading styles' names and `w:basedOn`;
  - `word/numbering.xml`, with abstract numberings and `num`s, `w:start` and `w:startOverride`;
  - `word/media/*`, each picture's bytes.
- **A deck** (`Pptx`): slides of shapes, in order. A shape is a placeholder (`title`, `ctrTitle`, `subTitle`, `body`, or none) or a text box, with paragraphs at levels, `a:buChar`, `a:buAutoNum` or `a:buNone`, and runs with `b`, `i`, `u`, `strike`, `a:br`, `a:fld` and `a:hlinkClick`. Shapes also include tables, pictures, chart and diagram graphic frames, and a video. A slide has speaker notes and may be hidden. It writes:
  - `ppt/presentation.xml` with `p:sldIdLst`, and `ppt/_rels/presentation.xml.rels`;
  - `ppt/slides/slideN.xml` with its relationships;
  - `ppt/notesSlides/notesSlideN.xml`;
  - `ppt/media/*`.

  It writes no layouts, masters or themes: nothing reads them.

### `OfficeRepo.swift`

```swift
/// The repo the `office` web fixtures are recorded from: a pet insurance team's office files, edited by its owner and by Claude.
/// Later tests find its commits by subject, so the subjects are part of its contract.
public enum OfficeRepo {
    public static func make() throws -> RepoBuilder
}
```

The author, the Claude trailer and the working files' fixed modification time are as `DataRepo`'s.

**History** (the subjects are the contract):

| Subject | Author | Changes |
|---|---|---|
| Start the office files | you | Adds `policy/wording.docx`, `sales/pitch.pptx` and `marketing/brochure.pdf` in their first versions |
| Tighten the dental cover wording | Claude | `policy/wording.docx`, in section 2 and near the end, with at least ten unchanged paragraphs between them:<br>• a paragraph's words edited<br>• a sentence made bold with the same words<br>• a heading renamed<br>• a second-level bullet added<br>• a numbered item removed<br>• a table cell changed<br>• the logo picture replaced, with its description changed<br>• a paragraph removed, and another added |
| Add the vet's suggested edits | you | `policy/wording.docx`, saved with tracked changes: an insertion and a deletion in one paragraph, a moved sentence (`w:moveFrom` and `w:moveTo`), and a run's formatting change (`w:rPrChange`) |
| Refresh the pitch | Claude | `sales/pitch.pptx`, with slides 4 to 11 unchanged:<br>• slide 1's title edited, and its logo picture replaced<br>• slide 2: a bullet edited, and a level-1 bullet added<br>• slide 3: a table cell changed<br>• slide 13 moved before slide 12<br>• slide 14: its speaker notes edited<br>• slide 15 removed<br>• slide 16 hidden<br>• a new last slide added |
| Update the brochure prices | Claude | `marketing/brochure.pdf`:<br>• a new page 2 inserted, so the pages after it move down one<br>• the old page 4, now 5: a price changed<br>• the cover: its color band recolored, with the same text<br>• the other pages unchanged |
| Add the claim form and old files | you | Adds `claims/claim-form.pdf`, `policy/wording-2019.docx` and `scans/damaged.pdf` |
| Re-export the brochure | you | `marketing/brochure.pdf`: the same pages with another title |
| Fix the claim form's address | Claude | `claims/claim-form.pdf`: page 2's address changed |

**First versions:**

- **`policy/wording.docx`,** about 40 paragraphs:
  - a `Title`;
  - five `Heading 1` sections, some with `Heading 2` subsections, and one heading from a custom style's outline level;
  - paragraphs with bold, italic, underline and strikethrough runs, a line break and a tab;
  - an external link and an internal `#anchor` link;
  - a bulleted list with a second level;
  - a numbered list (`decimal`) with `lowerLetter` and `lowerRoman` levels, and a separate `upperLetter` list starting at C through `startOverride`;
  - a table with a header row (`w:tblHeader`), four rows, and a vertically merged cell;
  - pictures:
    - the logo, a PNG with a description;
    - a small EMF;
  - drawings without pictures:
    - a chart, a `c:chart` graphic;
    - a text box, Word's `mc:AlternateContent` of a `wps` shape with a VML fallback;
  - a paragraph inside a content control (`w:sdt`);
  - a date field's result;
  - an equation (`m:oMath`);
  - a footnote reference and bookmarks, which the reader skips.
- **`sales/pitch.pptx`,** 16 slides:
  - slide 1: a `ctrTitle`, a `subTitle` and the logo picture;
  - body placeholders with bullets at levels 0 and 1;
  - a table with `firstRow`;
  - a numbered text box (`a:buAutoNum`);
  - a chart, a diagram and a video;
  - a text box of plain paragraphs, with a link;
  - runs with each formatting;
  - a slide-number field;
  - speaker notes on slides 2, 3, 8 and 14.
- **`marketing/brochure.pdf`,** six US Letter pages:
  - a cover with a color band, the logo and a title;
  - text pages of plans and prices;
  - page 6 rotated 90°, a wide price table.

**Added later:**

- `claims/claim-form.pdf`: two A4 pages of labels and boxes.
- `policy/wording-2019.docx`: the first bytes of an OLE compound file, as a Word 97 document has, so not a zip.
- `scans/damaged.pdf`: a PDF header, then bytes with NULs and no cross-reference table, which PDFKit doesn't open.

**Uncommitted:**

- `policy/wording.docx`: a word changed in one paragraph.
- `marketing/flyer.pdf`: new, untracked, one A5 page.

### `make-fixtures`

- `FileKind` gains, by extension, ignoring case:
  - `word`: `docx`, `docm`;
  - `slides`: `pptx`, `pptm`.

  Both read `content` of each side, as workbooks do. Untracked ones record `content` of the working file.
- `recordOffice()` records like `recordData()`:
  - `repoInfo`, `refs`, `tracks`, `worktrees` and the log;
  - every commit's changes;
  - the uncommitted changes;
  - the empty `versions` listing.

  It writes `office.json` and `office-notes.json`. The run records it after `recordData()`.
- **The note set** (`officeNotes(hash:)`), "The office files' changes", one file note on each of:
  - `policy/wording.docx` in Tighten the dental cover wording: "Dental cover now names **cleaning** as excluded, as the vets asked."
  - `sales/pitch.pptx` in Refresh the pitch: "The *Results* slide stays hidden until Q3's numbers are in."
  - `marketing/brochure.pdf` in Update the brochure prices: "The new page 2 introduces dental cover, and the cover band takes the new brand color."
  - `claims/claim-form.pdf` in Fix the claim form's address: "Claims now go to the Leeds office."

## Verification

- **`swift run make-fixtures`:**
  - writes `office.json` and `office-notes.json`;
  - leaves `scripted.json`, `website.json`, `book.json`, `data.json` and `folder.json` byte for byte unchanged, since none of their repositories holds the new extensions;
  - writes the same `office.json` when run twice.
- **`swift test`:** unchanged, passing.
- **`node --test 'web/test/**/*.test.js'`:** unchanged, passing.
- **Mock-mode review of `?mock=office`, in the line diff:**
  - every commit's files list;
  - each Word document, deck and PDF as a binary file with its sizes;
  - the uncommitted changes with the new PDF;
  - `?mock=office&notes` showing the four notes, each at the top of its file;
  - `?mock=office&mode=product` loading.

## Left to later steps

- Recording the PDFs' pages: step 2.
- The kinds and tools: step 3.
- The views: steps 5, 7 and 8.

The model steps read these fixtures through `recordedContent`, and step 6's PDF model reads the `pdf` replies step 2 records.
