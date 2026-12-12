# Step 5 — The website comments model

## Goal

The pure decisions behind comments on website pages, tested under node:

- the HTML file's start tags, and an element's lines in it;
- a comment's fields from what the preview reports;
- which comments a side shows, and their order in the margin;
- what the page sends the preview to draw pins.

The website fixture set records its pages' contents, so the tests and mock mode can find lines.

## Files affected

| File | Change |
|---|---|
| `web/js/site-comments.js` | New: HTML tags, an element's lines, comment fields from preview events, a side's comments, the margin's order, the pins' params |
| `web/js/image-compare.js` | The `content` reply's checks move into an exported `contentOf`, which `parseContent` uses |
| `web/js/words.js` | `site.notInVersion`, `site.linesUnread`, in both vocabularies |
| `Sources/make-fixtures/main.swift` | `FileKind.page` for `.html` and `.htm`, whose `content` is recorded on both sides as images' is |
| `web/test/fixtures/website.json` | Regenerated with the pages' contents |
| `web/test/site-comments.test.js` | New |
| `web/test/image-compare.test.js` | `contentOf`'s states |
| `docs/development.md` | The website set records its pages' contents |

## Change surface

### The `content` reply

```js
/** A `content` reply's state: the file's bytes, or why there are none; throws naming what was expected for malformed output. */
export function contentOf(reply)
// → { state: 'present', bytes: Uint8Array } | { state: 'absent' | 'notRegular' } | { state: 'tooLarge', size }
```

`parseContent` keeps its behavior and its tests.

### HTML tags

```js
/** The tags of an HTML source in order, each with its lowercase name, attributes, and first and last line. */
export function htmlTags(source)
// → [{ type: 'start' | 'end', name, attributes: { [name]: value }, line, lastLine, selfClosing }]
```

Tokenizing is a decision:

- **Skipped:**
  - `<!-- … -->` comments, `<!doctype …>`, `<![CDATA[ … ]]>` and `<?…>`;
  - the contents of `script`, `style`, `textarea` and `title`, up to their end tag, ignoring case.
- **A start tag** is `<` followed by a letter.
  - Its name runs to whitespace, `/` or `>`, lowercased.
  - Its attributes are double-quoted, single-quoted, unquoted or bare (empty value). A `>` inside quotes doesn't end the tag.
  - Attribute names are lowercased, and the first of a repeated name wins, as the HTML parser does.
  - Values decode `&amp;`, `&lt;`, `&gt;`, `&quot;`, `&#39;`, and decimal and hex references.
- **An end tag** is `</` followed by a letter.
- **Lines** count `\n`, with `\r\n` and a lone `\r` as one line break. `line` is the line of `<`, and `lastLine` the line of `>`.
- An unterminated tag at the end of the source is dropped.

### An element's lines

The preview reports an element as `{ tag, index, id, classes, path, html }`:

- `index`: its position among the document's elements with that tag, from 0;
- `id` and `classes`: its `id` and `class` attributes, or null.

```js
/** The lines of an element's tag in an HTML source, or null when no start tag is the element's. */
export function elementLines(source, element) // → { start, end } | null
```

The rule is the summary's "An element's lines":

1. Take the start tags named `tag`.
2. The one at `index` is the element's when its `id` and `class` attributes equal `id` and `classes`, absent matching null.
3. Else, exactly one start tag with those attributes is the element's. Else, null.
4. `start` is its `line`.
   - A void element (`area`, `base`, `br`, `col`, `embed`, `hr`, `img`, `input`, `link`, `meta`, `source`, `track`, `wbr`) or a self-closing tag: `end` is its `lastLine`.
   - Otherwise `end` is the line of the end tag that closes it, counting later start and end tags of the same name.
   - With no closing end tag, `end` is its `lastLine`.

### Comment fields

```js
/** A website comment's fields from a side's page and what the user marked, with the file's source when it was read. */
export function pageCommentFields({ previewSide, page, file, mark, source, words })
// → { fields: { page, file, side, quote?, element?, lines? } } | { refused }

const result = pageCommentFields({ previewSide: 'after', page: view.current.after, file: view.files.after, mark: event, source, words: state.words });
```

- **`side`** is `old` for the `before` side and `new` for `after`.
- **`file` null** (the address isn't in the version, and no `404.html` served it) refuses with `words.site.notInVersion`: "This address isn't in this version, so it can't take comments."
- **`mark`:**
  - null for a comment on the page;
  - a selection or a pin, `{ quote, element }`. `quote` goes through `quoteText`, and is left out when blank.
  - `element` keeps `path` and `html` cut by `cutText` to 500.
  - `lines` is `{ side, ...elementLines(source, element) }` when `source` isn't null and the element is found.
- **`source` null** (the read failed, or the file is too large) leaves out `lines`. The caller shows `words.site.linesUnread`: "The comment can't name its lines: {error}."
- **Decoding:** `source` is `contentOf`'s bytes decoded as UTF-8, with replacement characters for invalid bytes.

### A side's comments and the margin

```js
/** The comments a preview side shows: on what's shown, on the side's file, on its side. */
export function commentsOnSide(comments, { shown, previewSide, file })
/** A side's margin order: page comments first, then found ones by their pin's top, then those not found; ties keep step order. */
export function marginOrder(comments, pins) // pins: Map(key → { found, top }) → [{ comment, located }]
/** The `previewPins` params for a side's comments, the current one marked, and a pending pin for an editor's mark. */
export function pinsParams(previewSide, comments, { current, editor })
// → { side, pins: [{ key, number, quote?, element?: { path, html }, current }] }
```

- **Which comments a side shows.** A comment is on what's shown by `notesOn`, its `page` is present, its `file` equals the side's file, and its `side` matches the preview side.
- **`located`** is `{ state: 'found' }`, `{ state: 'changedSince' }`, or `{ state: 'page' }` for one without quote or element.
- **The pin list** leaves out page comments.
- **An open editor** is a pin with key `null` and number `null`, whose mark is the editor's.

### Fixtures

- `FileKind` gains `page`, for paths ending in `.html` or `.htm`, ignoring case.
- `recordChanges` and `recordUncommitted` record `content` for pages on the sides they have, as they do for images. Untracked pages get theirs too.
- Only `website.json` changes.

## Verification

- `node --test`:
  - **`site-comments.test.js`:**
    - tags: comments and the doctype skipped; `script`, `style`, `textarea` and `title` contents skipped, even when they hold `<div>`; quoted `>`; unquoted and bare attributes; repeated attributes; uppercase names; entities; multi-line start tags; CRLF and lone CR; a self-closing tag; an unterminated tag;
    - lines: found at its index; found by attributes when a script-made element shifts the index; null when two tags share the attributes; nested same-name elements; void elements; a `p` without an end tag;
    - lines on the website set's `plans.html` and `index.html` at recorded commits, read from their `content` replies;
    - fields: each side; a cut quote and element; a blank quote left out; refused without a file; no lines without source;
    - a side's comments: other files, other sides and other places left out;
    - the margin's order, and the pins' params with an editor.
  - **`image-compare.test.js`:** `contentOf`'s states, and `parseContent` unchanged.
- `swift run make-fixtures`: only `website.json` changes. The other sets' files are byte-identical.

## Left for later

- What the preview reports, and drawing the pins: step 6.
- Calling these from the Website view: step 7.
