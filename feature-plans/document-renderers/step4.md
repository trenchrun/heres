# Step 4: the Word model

## Goal

Pure modules read a `.docx` file's bytes into the prose model's leaves, and merge two sides' leaves into the items Rendered Markdown draws: unchanged, changed with inline segments or "Formatting changed", removed and added. A shared Office module holds what every Office reader needs, and the workbook reader moves onto it. Nothing is drawn yet.

## Files affected

| File | Change |
|---|---|
| `web/js/ooxml.js` | New: an Office file's parts, relationships, names, Alternate Content and pictures |
| `web/test/ooxml.test.js` | New |
| `web/js/workbook.js` | Reads its parts through `ooxml.js`; its results and errors unchanged |
| `web/js/markdown.js` | `Run` gains `underline`, `placeholder` and the image's `crc` (types only) |
| `web/js/markdown-document.js` | The list container gains `style`, and `Leaf` gains `paragraph` (types only) |
| `web/js/docx.js` | New: a Word document's leaves and the Word view's model |
| `web/test/docx.test.js` | New |
| `web/test/docx-bench.test.js` | New: the 1 MiB timing |
| `web/js/prose-diff.js` | `leafDiff` and `leafKey` |
| `web/test/prose-diff.test.js` | Each leaf-diff rule |

## Change surface

### `ooxml.js`

```js
/** @typedef {{ zip: Zip, budget: { left: number } }} Package */
/** @typedef {{ type: string, target: string, external: boolean }} Relationship   type: its Type's last segment; target: a part name, or the address when external */
/** An error reading an Office file: `reason` is a ZipError's or an XmlError's, or a reader's own; `part` and `line` where known. */
export class OfficeError extends Error {}
/** The most bytes an Office file's parts inflate to, together. */
export const MAX_INFLATED = 100 * 1024 * 1024;
/** Opens an Office file's zip; throws an OfficeError with the ZipError's reason for one Heres doesn't read. */
export function openPackage(bytes);
```

```js
/** A part's XML root, drawing its size from the budget; rejects with an OfficeError naming the part, with the line for malformed XML. */
export async function partXml(pkg, part);
/** A part's bytes within `limit`, without drawing on the budget; rejects with an OfficeError naming the part. */
export async function partBytes(pkg, part, limit);
/** A part's relationships by id, from its folder's `_rels/<name>.rels`, targets resolved against that folder; empty when it has none. */
export async function relationships(pkg, part);
/** The part `_rels/.rels` names for a relationship type, such as officeDocument, else `fallback`. */
export async function mainPart(pkg, type, fallback);
```

```js
/** An element's child elements by local name, its descendant elements by local name, and an attribute's value by local name or undefined. */
export function children(element, name);
export function descendants(element, name);
export function attribute(element, name);
/** The elements an `mc:AlternateContent` stands for: its `mc:Fallback`'s children when it has one, else its first `mc:Choice`'s. */
export function alternateContent(element);
/** A picture part as `{ url }`, a `data:` URL, or an image loader's placeholder: `{ reason: 'format', format }`, `tooLarge` or `notFound`. */
export async function pictureUrl(pkg, part);
```

- **Parts.** A part over the budget's remainder rejects with `tooLarge`. A missing part rejects with `missing` when it is read.
- **Relationships.** An external one (`TargetMode="External"`) keeps its address as written. An internal target resolves `..` and `.` against the source part's folder, or the package root for a target starting with `/`.
- **Pictures.**
  - `pictureUrl` reads a part of at most 10 MiB through `partBytes`.
  - Its type comes from the part's extension by `imageType`. Any other extension gives `format`, named in capitals, such as `EMF`.
  - The Word and Slides views load their pictures through it.

### `workbook.js`

`readWorkbook` reads through `openPackage`, `partXml`, `relationships` and `descendants`. It ignores external relationships, and an `OfficeError` becomes a `WorkbookError` with the same reason, part and line. `MAX_INFLATED`, `WorkbookError` and every result are unchanged, so `workbook.test.js` and `workbook-bench.test.js` pass as they are.

### Model types

```js
/** @typedef {{ text: string, code?: true, strong?: true, em?: true, underline?: true, strike?: true, link?: string,
               image?: { src: string, title: string|null, crc?: number }, placeholder?: Placeholder, break?: true }} Run */
/** @typedef {'chart'|'diagram'|'shape'|'textBox'|'video'|'sound'|'object'} Placeholder */
```

- **The list container** gains `style?: 'a'|'A'|'i'|'I'`, for an ordered list numbered other than 1, 2, 3.
- **`Leaf`** gains `paragraph?: number`.
- **Placeholder runs.** A placeholder run's `text` is `''`, and the view writes its words.
- **Markdown** sets none of these, so its parsing and tests are unchanged.

### `docx.js`

```js
/** @typedef {{ leaves: Leaf[], tracked: boolean, pkg: Package }} WordDocument */
/** Reads a `.docx` file's bytes; rejects with an OfficeError: notWord, tooMuchText, or the zip's or XML's reason with its part and line. */
export async function readDocx(bytes);
/** The Word view's model of two sides, null for a side the file lacks: `leafDiff`'s merge, and whether either side holds tracked changes. */
export function wordDiff(old, updated);

const word = wordDiff(await readDocx(oldBytes), await readDocx(newBytes));
```

The reading rules are the summary's **Reading a Word document**. In addition:

- **Not a Word document.** A file that isn't a zip, or whose main part is missing, rejects with `notWord`.
- **Skipped paragraphs.** A paragraph without text, pictures or placeholders is skipped.
- **Placeholders.** A drawing without a picture takes its kind from its graphic:

  | Graphic | Placeholder |
  |---|---|
  | `a:graphicData` whose `uri` ends in `/chart` | `chart` |
  | `a:graphicData` whose `uri` ends in `/diagram` | `diagram` |
  | a `wps:wsp` with `wps:txbx`, or VML with `v:textbox` | `textBox` |
  | any other shape, group or VML shape | `shape` |
- **Picture runs.** A picture run carries its part's CRC-32 from the zip's directory as `image.crc`.
- **Text limit.** The leaves' text, counted in UTF-16 code units, is at most 1,048,576 a side. Past it, the reader rejects with `tooMuchText`.
- **`wordDiff`** returns `{ prose, tracked }`. `prose` is `leafDiff(old?.leaves ?? null, updated?.leaves ?? null)`.

### `prose-diff.js`

```js
/** Merges two sides' leaves by the prose diff's rules through `textPatch` of their keys, one line per leaf; null for a side the file lacks. */
export function leafDiff(oldLeaves, newLeaves);
/** A leaf's key: one line of JSON of what shows of it. */
export function leafKey(leaf);
```

- **The result** has `proseDiff`'s shape, `{ whole: true, status, items }`. `status` is `added` for a null old side, `removed` for a null new side, else `changed`.
- **Leaves.** Each leaf's `lines` is `[n, n]` by its position from 1, as the readers give them. The merge maps the synthetic patch's rows to leaves by those lines, as `proseDiff` maps source lines.
- **Rules.** They are the summary's **The leaf diff**:
  - Keys hold the type, level, header flag, containers (a list's `ordered` and `style`; an item's `task`), runs with their formatting, link, image `src` and `crc` and placeholder, and a row's cells.
  - `paragraph`, `lines` and a list's `start` are left out of keys. A leaf that only moved, or a list renumbered by an item removed before it, stays unchanged.
  - Equal keys are unchanged. A pair whose plain text is equal and whose keys differ is a "Formatting changed" pair.
- **`proseDiff`** keeps its behaviour. Both diffs share the grouping, pairing and merging code, with a parser that gives each side's leaves.

## Verification

`node --test web/test/ooxml.test.js web/test/workbook.test.js web/test/workbook-bench.test.js web/test/docx.test.js web/test/docx-bench.test.js web/test/prose-diff.test.js`:

- **`ooxml`:**
  - the main part from `_rels/.rels`, and the fallback;
  - relationships:
    - relative and absolute targets, and `..`;
    - an external one;
    - a part without a `.rels`;
  - names and attributes by local name, whatever the prefix;
  - `alternateContent` with a fallback and without one;
  - the budget:
    - a part past it rejects with `tooLarge`;
    - `partBytes` past its limit rejects;
  - a missing part;
  - malformed XML with its part and line;
  - a `DOCTYPE`;
  - `pictureUrl`: a PNG's `data:` URL, `format` `EMF`, `tooLarge`, `notFound`.
- **`workbook`** and its benchmark: unchanged and passing.
- **`docx`, on small documents built with `zipArchive`,** one test per reading rule:
  - parts from `_rels/.rels`, and the fallback;
  - strict and transitional names;
  - content controls, custom XML, smart tags;
  - Alternate Content's fallback and choice;
  - headings by outline level on the paragraph and through `w:basedOn`, by style name, by `title`, and capped at 6;
  - list items:
    - `numId` 0 and an undefined `numId`;
    - each format's style;
    - counting per `numId` and level, `start`, `startOverride`, and deeper levels reset;
    - nesting, and a paragraph ending a list;
  - text: tabs, breaks, hyphens, a field's result without its code, skipped deleted text, footnote references and bookmarks;
  - formatting toggles with `0`, `false` and `off`, and `w:u w:val="none"`;
  - links external and by anchor;
  - math text;
  - pictures:
    - by DrawingML and by VML;
    - `descr`, else the file name;
    - `crc`;
  - each placeholder kind;
  - tables:
    - the header row;
    - cells joined by line breaks;
    - a nested table's text;
    - `vMerge` continuation;
  - tracked changes:
    - `w:ins` and `w:moveTo` read, `w:del` and `w:moveFrom` skipped;
    - `rPrChange` ignored;
    - `tracked`;
  - each leaf's `lines` and `paragraph`;
  - `notWord` for a file that isn't a zip and for a zip without the main part;
  - `tooMuchText` just past the limit, and a document at it reading.
- **`docx`, on the `office` set's recorded `policy/wording.docx`:**
  - Start the office files: its headings, lists with their styles and starts, table, pictures with their CRC, the EMF picture, the chart and text box placeholders, the content control's paragraph, the field's result, and the equation's text;
  - Tighten the dental cover wording, through `wordDiff`:
    - the edited paragraph's segments;
    - the bold sentence as "Formatting changed";
    - the renamed heading;
    - the added bullet and the removed numbered item;
    - the changed cell;
    - the replaced picture;
    - the removed and the added paragraph;
  - Add the vet's suggested edits: `tracked`, the insertion read, the deletion left out, the moved sentence in its new place only;
  - `policy/wording-2019.docx`: `notWord`.
- **`prose-diff`'s `leafDiff`:**
  - equal sides unchanged;
  - a word change, a formatting-only change, a type change;
  - a list style change;
  - a picture whose CRC changed;
  - a removed and an added leaf between unchanged ones, paired and unpaired by similarity;
  - a moved leaf;
  - a null side: `added` and `removed`;
  - rows that `foldItems` keeps open;
  - `leafKey` the same for equal leaves at different positions.

  `proseDiff`'s tests pass unchanged.
- **`docx-bench`:** a generated Word document goes through `readDocx` of both sides, `wordDiff` and `foldItems` in under 1,000 ms, the fastest of three runs after a warm-up.
  - It has 1 MiB of text in 6,000 paragraphs, with lists and tables among them, and 20 paragraphs changed across it.
  - If it can't pass, step 5's text limit is lowered until a document at the limit passes, and the summary follows.

## Left to later steps

Drawing the document, its pictures, list styles and underline, the fallbacks and their words: step 5.
