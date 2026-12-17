# Document renderers — plan summary

## Goal

Word documents, PDFs and slide decks show their changes the way people read them.

- A Word document shows in Rendered Markdown's reading layout, with its changes inline like tracked changes. The page reads it from the `.docx` zip itself.
- A PDF shows its pages, the two versions paired page by page. Unchanged pages fold, and changed pages compare side by side or blended, as images do. The app draws the pages with macOS's PDFKit.
- A slide deck shows each slide's text, tables and pictures, with changes inline and slides added, removed and folded.

Each view is a switch in File views, offered in the file's header like the other file views: on in Product mode, off in Engineering mode.

This is step 5.2, `document-renderers`, of [the roadmap's Modes](../../docs/modes-roadmap.md#order). It builds on:

- [`data-renderers`](../data-renderers/summary.md): the zip and XML readers, the workbook's way of reading an Office file through `content`, and the notebook's pairing of cells;
- [`rendered-changes`](../rendered-changes/summary.md): file kinds, the chooser, the prose model and view, Image compare, the one scroll and summaries;
- [`modes`](../modes/summary.md): the catalog and `modes.json`.

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **Three new tools** in File views. Each view's step switches Product's default on. Values someone set stay theirs.

  | Tool | Id | Files | Chooser: without / with the view | Engineering | Product |
  |---|---|---|---|---|---|
  | Word view | `wordView` | Word documents | the file's sizes / Document | off | on |
  | PDF view | `pdfView` | PDFs | the file's sizes / Pages | off | on |
  | Slides view | `slidesView` | PowerPoint decks | the file's sizes / Slides | off | on |

- **File kinds,** from the path's extension, ignoring case:

  | Kind | Extensions |
  |---|---|
  | `word` | `docx`, `docm` |
  | `pdf` | `pdf` |
  | `slides` | `pptx`, `pptm` |

  - Each view needs git to read the file as binary, as the Spreadsheet view does. A PDF git reads as text shows its line diff, as today.
  - The chooser is hidden for submodules, Git LFS pointers and nested repositories.
- **The Word view** (`word`):
  - **The whole document** in Rendered Markdown's reading layout:
    - deleted words struck through and inserted words marked;
    - removed and added paragraphs marked as wholes;
    - a "Formatting changed" mark on a paragraph whose words are the same but whose formatting changed.
  - **What it shows:**
    - headings;
    - paragraphs and line breaks;
    - bold, italic, underline and strikethrough;
    - links, with their address on hover, not followed;
    - bulleted and numbered lists, nested, numbered 1, a, A, i or I as the document numbers them;
    - tables;
    - pictures from the document itself.
  - **Placeholders.** A picture in a format the web view can't show, such as EMF, shows a placeholder naming its type. A chart, shape, diagram or text box shows a placeholder saying it isn't shown.
  - **Tracked changes** inside the document show accepted: its insertions kept, its deletions left out. A line at the top says so.
  - **Folds.** Unchanged stretches more than two paragraphs from a change fold into "12 unchanged paragraphs", as in Rendered Markdown.
  - **Added and deleted files** show as a plain document, as in Rendered Markdown.
- **The PDF view** (`pdf`):
  - **Pages, paired.** Unchanged pages fold into "8 unchanged pages", which opens with a click, however short the run.
  - **A changed page** shows its two versions as Image compare does, side by side or blended with a slider, following the window's image layout.
    - Its label is "Page 3", or "Page 3 → 4" when its number changed.
    - Under it, when the page's text changed, its text shows with deleted words struck through and inserted words marked.
  - **Added and removed pages** show alone, marked.
  - **Only the file changed.** A PDF whose pages all look the same and hold the same text shows "The pages look the same: only the PDF's data changed."
  - **Counts.** A line at the top, such as "2 pages changed, 1 added".
  - **Loading.** Each page draws when it comes within a screen of the visible area, at the width it shows at, times the screen's scale. Until then a placeholder of its size holds its place.
  - **Added and deleted files** show all their pages, unmarked.
- **The Slides view** (`slides`):
  - **Slides** in the new deck's order, each a card labeled "Slide 3", or "Slide 4, was 3" when its number changed, and "Hidden" for a hidden slide. Each card shows:
    - its title, as a heading;
    - its text, with each paragraph's level nesting it in a list where the slide shows bullets;
    - its tables and pictures;
    - a placeholder for each chart, diagram, video, sound and embedded object, saying it isn't shown;
    - its speaker notes, under "Speaker notes".
  - **Changes.**
    - A changed slide shows its content and notes with changes inline, as the Word view does.
    - Removed and added slides are marked as wholes. A moved slide shows as removed and added.
  - **Folds.** Unchanged slides more than two slides from a change fold into "5 unchanged slides".
  - **Counts.** A line at the top, such as "2 slides changed, 1 added, 1 removed".
  - **Added and deleted files** show every slide, unmarked.
- **In all three views:**
  - **Notes and comments** are file-level, at the top, since git reads these files as binary.
  - **Fallbacks** show the file's sizes, with a line saying why:
    - a side over 10 MiB;
    - a Word document or deck with more than 1 MiB of text a side;
    - a PDF with more than 500 pages;
    - a password-protected PDF;
    - a side that can't be read, naming the reason, and the part and line for a Word document or deck.
- **Everywhere the file views are.** The three views work in the diff pane and in the one scroll's sections, in either mode.
- **New comments** in these views are file comments, from the header's Comment.
- **Summaries.** Word documents and PDFs join the documents group. Slide decks form a new group, presentations, after documents: "pitch changed", "pitch and 1 other presentation added".
- **Reads.** Two bridge requests:
  - `pdf`: a PDF's pages with their sizes, text and fingerprints;
  - `pdfPage`: one page drawn as a PNG at a width.

  The app reads the file's bytes as `content` does and answers them with PDFKit.
- **Mock mode.** A sixth fixture set, `office`, shown with `?mock=office`: a pet insurance team's office files, edited by its owner and by Claude.
  - **Files:**
    - a policy wording Word document;
    - a pitch deck;
    - a brochure PDF;
    - later, a claim form PDF, a Word document that isn't a zip and a PDF that can't be read.
  - **Uncommitted:** a change to the Word document, and a new PDF.
  - **Notes:** file notes, `office-notes.json`.
- **Docs:**
  - `docs/settings.md`: the tools, as each step lands.
  - `docs/development.md`: the `office` fixture set.
  - README: the new file views.
  - `docs/modes-roadmap.md`: the PDF row says the app draws pages with PDFKit.
  - `CLAUDE.md`'s Architecture gains the `PDFPages` module. "Parsing lives in JS" gains PDFs' pages as an exception. Approving this plan approves that edit.

## Out of scope

- **Comments on what these views show,** with what each sends:
  - a Word document's quoted text with its paragraph number;
  - a PDF's text or page with its page number;
  - a slide.

  These are roadmap step 5.3, `renderer-comments`. Until then, selecting text in these views makes no quote, and Undo this and Keep this don't show. The Word and Slides models keep each paragraph's number for it.
- `.doc`, `.ppt`, `.rtf`, `.odt`, `.odp`, `.pages` and `.key` files: Quick Look, roadmap step 11.
- **Word:**
  - pages, columns and margins;
  - headers and footers, footnotes and endnotes, and Word's own comments;
  - text boxes' and shapes' text, charts and SmartArt;
  - fonts, colors, sizes and alignment, and any formatting from styles beyond headings and lists;
  - tracked changes as Word marks them;
  - equations' layout: their text shows.
- **Slides:**
  - drawing slides as they look: positions, layouts, masters and themes;
  - layouts' and masters' placeholder text;
  - animations and transitions, and PowerPoint's comments;
  - charts' data, and embedded video and sound.
- **PDFs:**
  - form fields' values and annotations as separate items;
  - bookmarks, attachments and page labels: pages show their position;
  - selecting text on a page;
  - asking for a password.
- Files over 10 MiB a side.
- Showing moved paragraphs, slides or pages as moves. They show as removed and added.
- Counts on every timeline card, such as "3 paragraphs changed in *Chapter 4*". The summary line stays by kind of file.
- Reading Word documents and decks off the page's main thread.

## Approach

- **GitCore:**
  - the catalog's three tools, off in both modes until each view's step switches Product's on;
  - `BridgeRequest` decodes `pdf` and `pdfPage`;
  - `GitClient.fileContent(at:path:)` reads a file's bytes at a version as the `content` request does, with the same commands and limit, for the PDF requests.
- **`PDFPages`,** a new macOS-only library target, like `ProcessLookup`:
  - reads a PDF's pages and draws one page as a PNG with PDFKit;
  - answers the two requests with `GitClient`;
  - keeps the last four PDFs each worktree page read at a commit.

  The app's bridge and `make-fixtures` both answer through it, so mock mode replays what the app sends.
- **Word documents and decks** load each side with `content`, as workbooks do, and are read in the page.
- **Pure modules**, each tested under node:
  - `ooxml.js`: what every Office file's reader needs (parts within an inflated budget, relationships, part names, elements and attributes by local name, the Alternate Content choice). `workbook.js` moves onto it.
  - `docx.js`: a `.docx` read into the prose model's leaves.
  - `pptx.js`: a `.pptx` read into slides of leaves and their speaker notes.
  - `prose-diff.js` gains `leafDiff`: two lists of leaves merged by the prose diff's rules, through a whole-file patch of one key line per leaf from `textPatch`.
  - `paired-sequence.js`: the notebook's pairing by order, shared by cells, slides and pages.
  - `slides-diff.js`: slides paired, each pair's content and notes merged by `leafDiff`.
  - `pdf-diff.js`: the `pdf` replies read, pages paired, folds, counts, and each page's drawing width.
- **Views:**
  - The Word view is the diff view's `word` body: its top lines, then `proseBlocks` of the merged leaves.
  - `slides-view.js` renders slide cards, each through `proseBlocks`.
  - `pdf-view.js` renders pages, each a comparison through `compareNode`, and draws them as they come into view.
  - The prose view gains list styles (a, A, i, I) and underline, which Markdown never sets.

**Reading a Word document.** This is a decision; `docx.js` implements it:

1. **Parts.**
   - `_rels/.rels` names the main document part, else `word/document.xml`.
   - The document part's relationships give its styles, numbering, pictures and links. Styles and numbering are optional.
   - Element and attribute names are read without their prefix, so strict and transitional files read alike.
2. **The body:** `w:body`'s paragraphs and tables, in order. The reader descends into content controls (`w:sdt`), custom XML and smart tags. In Alternate Content it reads `mc:Fallback` when present, else the first `mc:Choice`.
3. **A paragraph's type:**
   - **A heading** of level n, at most 6:
     - when its outline level, on the paragraph or its style chain (`w:basedOn`), is n − 1;
     - when its style's name is `heading n`, or `title` for level 1.
   - **A list item** when its numbering, on the paragraph or its style chain, has a `numId` other than 0 that the numbering part defines.
   - **Otherwise a paragraph.** A paragraph without text or pictures is skipped.
4. **Lists.**
   - The item's level in its abstract numbering gives its format: `bullet` is unordered; `lowerLetter` is a, `upperLetter` A, `lowerRoman` i, `upperRoman` I; any other format is numbered 1.
   - Each `numId` counts per level across the whole document. It starts at the level's `start` or the `num`'s `startOverride`. An item resets the deeper levels' counts.
   - Consecutive items form a list, and an item one level deeper nests in the item before it. Any other paragraph or a table ends the list. A list starts at its first item's count.
5. **Text:**
   - **Read:** `w:t`; `w:tab` as a space; `w:br` and `w:cr` as line breaks; `w:noBreakHyphen` as a hyphen; a field's result.
   - **Skipped:** page and column breaks, field codes, deleted text, footnote and endnote references, and bookmarks.
   - **Formatting** is the run's own: `w:b` bold, `w:i` italic, `w:u` underline unless `none`, `w:strike` or `w:dstrike` strikethrough. A toggle whose `w:val` is `0`, `false` or `off` is off.
   - **Links:** `w:hyperlink`'s external address from its relationship, or its `#anchor`.
   - **Math:** its `m:t` text.
6. **Pictures.**
   - A drawing whose graphic holds a picture (`a:blip` `r:embed`), or VML's `v:imagedata` `r:id`, is an image run: its part from the relationship, and its text the drawing's `descr`, else the part's file name. A picture whose name changed shows the old one struck through and the new one marked.
   - A drawing without a picture is a placeholder run.
7. **Tables.**
   - Each `w:tr` is a row leaf of the table, and its first row is a header when it has `w:tblHeader`.
   - Each `w:tc` is a cell, its paragraphs joined by line breaks. Nested tables' text joins their cell.
   - A merged cell's continuation (`w:vMerge` without `restart`) is empty.
8. **Tracked changes,** accepted:
   - `w:ins` and `w:moveTo` are read; `w:del` and `w:moveFrom` are skipped;
   - formatting changes (`w:rPrChange`, `w:pPrChange`) are ignored;
   - a document holding any of them is marked as tracked.
9. **Leaves** have the prose model's shape (`markdown-document.js`'s `Leaf`). The n-th has `lines` [n, n], and `paragraph`, the number from 1 of its first `w:p` in the body.
10. **Limits.**
    - Each side is at most 10 MiB, by `content`.
    - Its parts inflate to at most 100 MiB together, as a workbook's do.
    - Its leaves hold at most 1 MiB of text, as a rendered document's patch does.
    - A picture shows when its part inflates to at most 10 MiB.

**The leaf diff.** This is a decision; `prose-diff.js`'s `leafDiff` implements it:

1. **Keys.** A leaf's key is one line of JSON. It holds the leaf's type and level, its containers' types (lists with their style), its runs' text and formatting, a row's cells, and each picture's part with its CRC-32 from the zip's directory.
2. **The patch.** `textPatch` of the two sides' keys gives a whole-file patch, and the prose diff's rules 4 to 9 merge the leaves:
   - a leaf with the same key on both sides is unchanged;
   - removed and added leaves between them pair by type and words;
   - a pair whose words are equal shows "Formatting changed".
3. **Rows.** Each item's rows are the synthetic patch's rows, which folds keep open.

**Reading slides.** This is a decision; `pptx.js` implements it:

1. **Parts.**
   - `_rels/.rels` names the presentation part, else `ppt/presentation.xml`.
   - Its `p:sldIdLst` gives the slides, in order, through its relationships.
   - A slide's relationships give its pictures, links and notes slide.
2. **Shapes.**
   - A slide's `p:spTree`, in order, descending into groups (`p:grpSp`) and Alternate Content as the Word reader does.
   - The title placeholder's text (`p:ph` `type` `title` or `ctrTitle`) comes first, as a heading.
3. **Text,** from each shape's `a:p`:
   - **Read:** runs' `a:t`, `a:br` as a line break, and fields' (`a:fld`) text.
   - **Formatting:** `b="1"` bold, `i="1"` italic, `u` underline unless `none`, `strike` strikethrough unless `noStrike`.
   - **Links:** `a:hlinkClick`'s relationship.
   - **Lists.** A paragraph is a list item at its level (`a:pPr` `lvl`, 0–8) when it has `a:buChar` or `a:buAutoNum` (numbered 1), or sits in a body or content placeholder (`p:ph` with no type, or type `body` or `obj`) without `a:buNone`. Other paragraphs are paragraphs.
   - A paragraph without text is skipped.
4. **Tables:** a graphic frame's `a:tbl`, a row leaf per `a:tr`. The first row is a header when `a:tblPr` has `firstRow="1"`.
5. **Pictures:** a `p:pic`'s `a:blip`, as an image run in its own paragraph, as the Word reader makes them.
6. **Not shown:**
   - a graphic frame that isn't a table (a chart, a diagram or an embedded object), and a video or sound, each a placeholder naming its kind;
   - shapes without text or pictures, which are skipped.
7. **Speaker notes:** the text of the notes slide's body placeholder, as paragraphs.
8. **Hidden:** `p:sld` with `show="0"`.
9. **Leaves:**
   - a slide's content and its notes are two lists of leaves, each numbered as the Word reader numbers them;
   - a slide also carries its position, its `p:sldId` `id` and whether it's hidden.
10. **Limits:** as a Word document's.

**The slides diff.** This is a decision; `slides-diff.js` implements it:

1. **Keys.** A slide's key is its hidden state with its content's and notes' leaf keys.
2. **Pairing,** by `pairedSequence`:
   - the shortest edit script of the keys keeps equal slides;
   - between kept slides, removed and added slides pair in order when their texts are at least `MIN_SIMILARITY` alike, as the word diff measures, or both have no text;
   - the rest are removed or added.
3. **A changed pair's** content and notes each merge by `leafDiff`.
4. **Order,** as notebook cells: pairs in order, and between them pairs, then removed, then added slides.
5. **Folds,** by `foldItems`: two slides of context, at least four hidden.

**Reading a PDF.** This is a decision; `PDFPages` implements it:

1. **Bytes:** the file at the commit, or in the working tree, by `GitClient.fileContent`, at most 10 MiB.
2. **States.** PDFKit opens the bytes, else the file is unreadable. A locked document (`isLocked`) is locked, and no password is asked. One with more than 500 pages is too long.
3. **Each page:**
   - its size, from its crop box in points with its rotation applied;
   - its text (`PDFPage.string`), or an empty string;
   - its fingerprint: the SHA-256 of its drawing fitted in 512 × 512 pixels, 8-bit RGBA in sRGB on white.
4. **A page's drawing:** its crop box, rotated, annotations' appearances included, on white, `width` pixels wide. The width is 100 to 2400, and the drawing at most 8 million pixels; a taller page draws narrower. It's a PNG.
5. **Off the main actor.** Reading and drawing run `@concurrent`. Each call opens its own `PDFDocument`, and no PDFKit object leaves the call.
6. **Kept bytes.** Each worktree page's bridge keeps the bytes of the last four PDFs it read at a commit, by commit and path. A working file is read each time.

**The PDF diff.** This is a decision; `pdf-diff.js` implements it:

1. **Keys.** A page's key is its fingerprint, size and text.
2. **Pairing,** by `pairedSequence`:
   - the shortest edit script of the keys keeps equal pages;
   - between kept pages, removed and added pages pair in order when their texts are at least `MIN_SIMILARITY` alike, or both have no text;
   - the rest are removed or added.
3. **A changed pair's text:**
   - the word diff of the two texts, whitespace runs as one space, when they differ;
   - none when they don't, or when either is over 20,000 characters.
4. **Order,** as slides.
5. **Folds.** Every run of unchanged pages folds, however short.
6. **Drawing width:** the page's shown width times the screen's scale, rounded up to a multiple of 200 pixels, at most 2400.

## Dependencies

None added. Swift 6.4.4 (tools 6.0, Swift 6 language mode), Node 24.9, macOS 14 and git ≥ 2.36 at runtime, unchanged.

- **Apple frameworks** in `PDFPages`, all in macOS 14:
  - PDFKit: reading pages and their text, and drawing them;
  - Core Graphics and ImageIO: the bitmaps and the PNG;
  - CryptoKit: the fingerprint's SHA-256.
- **Checked in a scratchpad test** on this Mac, Swift 6 mode, with the documents opened inside a detached task:
  - a generated 40-page PDF's text and 256-pixel drawings took about 0.16 s, and a page drawn as a 1600-pixel PNG about 20 ms;
  - a hand-written PDF in Helvetica read back its text, and drawing the same page twice gave the same fingerprint;
  - a PDF PDFKit wrote with a user password opened `isLocked`, and bytes that aren't a PDF didn't open.
- **The fixture PDFs** are written by hand, in `RepoBuilder`:
  - text in Helvetica, rectangles, and a small raw RGB logo;
  - no dates or ids, so the same pages give the same bytes;
  - the logo's bytes come first, within git's first 8,000 bytes, so git reads the file as binary, as it reads most PDFs.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| How PDFs draw | The app draws pages with PDFKit, so pages pair, fold and compare, and 5.3 can comment on a page (chosen). WebKit's own viewer can't tell changed pages apart or report a selection | — |
| Size limits | 10 MiB a side, as workbooks and images, without a GitCore change (chosen). Larger files show their sizes | Decks over 10 MiB being common in Product repositories: ranged reads of `content` |
| Tracked changes in a Word document | Shown accepted, with a line saying so, so they don't read as the version's own changes | Users wanting Word's own marks |
| Word formatting | The run's own bold, italic, underline and strikethrough, and headings and lists from styles and numbering | Users missing fonts, colors or styled emphasis |
| Slides | Text, tables and pictures per slide, as the roadmap says, not drawn as they look | Quick Look (step 11) giving slide images |
| Folding pages | Every run of unchanged pages folds: a page is large, and its neighbours rarely explain a change | Users wanting the pages around a change |
| A PDF page's text | Its word changes under a changed page, when its text changed | PDFs whose extracted text reads too poorly to help |
| Fingerprint | A 512-pixel drawing's SHA-256, with the text and size in the key | Small visual changes going unnoticed: a larger drawing |
| Summary groups | Word documents and PDFs are documents. Slide decks are presentations | — |
| Engineering's defaults | All three off: Engineering mode stays as it is, and each file offers its view in place | — |

## Risk and rollback

- **Blast radius:**
  - the diff pane's header, which offers a chooser for five more extensions in either mode;
  - the diff view's bodies, in the diff pane and the one scroll;
  - the prose view, which gains list styles and underline;
  - `workbook.js`, which moves onto `ooxml.js`;
  - the notebook model, whose pairing moves to `paired-sequence.js`;
  - the catalog, Settings' rows and the `modes.json` defaults;
  - the summary line;
  - the bridge, with two requests, and a new Swift target;
  - the fixtures, with a new set.
- **Read-only guarantee:** unchanged. No git command is added. The PDF requests read a file as `content` does (`ls-tree` and `cat-file blob`, or the working file without following symlinks), within its limit.
- **What could break:**
  - **Engineering parity.** The chooser shows on Word, PDF and PowerPoint files, whose headers had none. Nothing else changes while the tools are off. The workbook's and notebook's tests guard the two refactors.
  - **The app's process.** PDFKit parses untrusted PDFs inside Heres, as Quick Look does in its own. A PDF that crashes PDFKit would crash Heres. The size and page limits bound the work, and no password or script runs.
  - **Safety in the page.**
    - No parsed text reaches `innerHTML`, and links carry no `href`.
    - Pictures load only as `data:` URLs in `<img>`, SVGs included.
    - The XML reader refuses a `DOCTYPE`, and the zip reader caps every part before it's read whole.
  - **Performance.**
    - Word documents and decks are read and merged on the page's main thread, within the limits, the folds and the one scroll's lazy sections. Each model step has a benchmark: a Word document with 1 MiB of text, and a deck of 500 slides.
    - The app reads PDFs off the main actor. Pages draw only near the visible area.
  - **Stored data.** `modes.json` gains the three tools' keys, which older versions keep and ignore, as `modes` specified. No preference is added; the PDF view reuses `imageLayout`.
  - **Fixture size.** The `office` set records PDF pages as PNGs, 600 pixels wide. It stays under 1 MB.
- **Rollback:**
  - Revert the steps' commits on `modes`, or don't merge `modes`.
  - Stored choices of the new tools are kept and ignored by a version without them, and Reset to Defaults clears them.

## Step index

Expected size: about 7,000 lines including tests, a large plan. It has:

- one step for the fixtures;
- one for the app's PDF reading;
- one for the kinds, tools and summaries;
- the Word model, then the Word view;
- the slides and PDF models, which share the notebook's pairing;
- the Slides view, then the PDF view.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | The `office` fixture set: the PDF writer, `OfficeRepo` with its Word documents and decks, `make-fixtures` recording their `content`, `office-notes.json`; `docs/development.md` | — | `swift run make-fixtures` (earlier sets unchanged, the same `office.json` twice); `swift test`; `node --test`; mock-mode review of `?mock=office` in the line diff |
| 2 | PDFs in the app: `PDFPages`, `GitClient.fileContent`, the `pdf` and `pdfPage` requests, the bridge's answers, `make-fixtures` recording them, mock mode's `pdfPage`; `CLAUDE.md` | 1 | `swift test` (reading, states, drawing, fingerprints, kept bytes, decoding and refusals, `fileContent`'s cases); `swift run make-fixtures` (`office.json` under 1 MB); `node --test` (mock `pdfPage` at any width); `scripts/build.sh debug` |
| 3 | Kinds, tools and summaries: the three tools off in both modes, their names and descriptions, the three kinds, the presentations group; `docs/settings.md` | 1 | `swift test` (ids, region, defaults unchanged); `node --test` (kinds, no chooser yet, summary phrases in both vocabularies); `swift run make-fixtures`; mock-mode review of `settings.html?mock` and `?mock=office&mode=product` |
| 4 | The Word model: `ooxml.js` with `workbook.js` on it and pictures' loading, `docx.js`, `leafDiff` | 1 | `node --test` (the shared helpers; workbook tests unchanged; each reading rule; the recorded wording's versions; each leaf-diff rule; the 1 MiB benchmark) |
| 5 | Word view: the diff view's `word` body, the prose view's list styles, underline and placeholders, loading, fallbacks, the chooser, the one scroll's `document` estimate; Product's default | 3, 4 | `node --test`; `swift test` (Product's default); `swift run make-fixtures`; `scripts/build.sh debug`; mock-mode review of `?mock=office&mode=product` with `?notes`, `?mock=office&on=wordView`, and `?mock=book` and `?mock=data` unchanged |
| 6 | The slides and PDF models: `paired-sequence.js` with the notebook on it, `pptx.js`, `slides-diff.js`, `pdf-diff.js` | 2, 4 | `node --test` (pairing; notebook tests unchanged; each reading rule; the recorded pitch's versions; each slides-diff and pdf-diff rule; the recorded `pdf` replies; drawing widths; the 500-slide benchmark) |
| 7 | Slides view: `slides-view.js`, its body, loading, fallbacks, the chooser; Product's default | 5, 6 | `node --test`; `swift test`; `swift run make-fixtures`; `scripts/build.sh debug`; mock-mode review of `?mock=office&mode=product` with `?notes`, and `?mock=office&on=slidesView` |
| 8 | PDF view: `pdf-view.js`, its body, drawing pages as they near the view, captions in `compareNode`, fallbacks, the chooser; Product's default; README, the roadmap's PDF row | 2, 5, 6 | `node --test`; `swift test`; `swift run make-fixtures`; `scripts/build.sh debug`; mock-mode review of `?mock=office&mode=product` in both image layouts, with `?notes`, and `?mock=office&on=pdfView`; a launch, asked first, of the debug build on a scratch repository holding two versions of a PDF and a password-protected one |
