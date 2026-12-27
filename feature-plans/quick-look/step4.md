# Step 4: the Preview view

## Goal

The listed files, except sound, show macOS's pictures of their versions, compared as images are, in the diff pane and in the one scroll. Lines say when a picture shows only the first page, when both look the same, and why there is none. Product mode turns the view on by default.

## Files affected

| File | Change |
|---|---|
| `web/js/quick-look.js` | New, pure: reads `filePreview` replies and decides what the view shows |
| `web/js/file-kinds.js` | The kinds' switch, chooser and when they offer it |
| `web/js/main.js` | Loads both sides' pictures; the one scroll's height estimate |
| `web/js/diff-view.js` | The view's lines over the comparison, and the fallback lines |
| `web/js/words.js` | The chooser and the lines, in both vocabularies |
| `web/css/app.css` | The line over a comparison, if the fallback line's style doesn't fit |
| `Sources/GitCore/Modes.swift` | Product's defaults gain `quickLook`, so they hold every File views tool again |
| `Tests/GitCoreTests/ModesTests.swift` | Product's defaults |
| `web/test/quick-look.test.js` | New |
| `web/test/file-kinds.test.js`, `tools.test.js`, `bridge.test.js` | The chooser, and Product's tools |
| `web/test/fixtures/modes.json` | Regenerated |
| `docs/settings.md`, `README.md` | The view, its files and its limits |

## Change surface

### `file-kinds.js`

- `viewTool` gives `quickLook` for every new kind but `sound`.
- **When a header offers it,** by `offersView`:
  - `richText` and `model`: binary or text, as images do;
  - the other kinds: only when git reads the file as binary.
- **The chooser:**

  | The file | Off | On |
  |---|---|---|
  | binary | `info` | `preview`: "Preview" |
  | text | `lines` | `preview` |

  Its title is `previewTitle`: "Files macOS can preview show this way in {mode} mode."

### `quick-look.js`

```js
/** @typedef {{ state: 'shown', url: string, size: number, caption: string } | { state: 'noPicture'|'tookTooLong'|'tooLarge', size: number }
             | { state: 'absent' } | { state: 'notRegular' }} PreviewSide */

/** Reads a `filePreview` reply into a side, with the picture's `data:` URL and the file's size as its caption; throws naming what was expected. */
export function readPreview(reply);

/** The view of a change's sides, null for one it lacks: the comparison with its line, or the reason there's none. */
export function previewView(change, old, updated);

const view = previewView(shown.change, ...sides);
```

`previewView` returns one of:

| Result | When |
|---|---|
| `{ kind: 'lines', quickLook: reason }` | a side is `tooLarge`, `notRegular`, `tookTooLong` or `noPicture`, the first of these that either side has |
| `{ kind: 'image', compare, quickLook: line }` | otherwise; `compare` is `compareState`'s |

`line` is a key, or null:

| Files | Pictures differ, or one side | Pictures are equal |
|---|---|---|
| `richText`, `document`, `deck`, `sheet` | `firstPage` | `sameFirstPage` |
| the others | null | `samePicture` |

Two pictures are equal when their PNGs are.

### Loading, in `main.js`

- `viewedDiff` loads the new kinds' views when git reads the file as binary, or as text for `richText` and `model`. Other states show as today.
- It requests `filePreview` for both sides, by `imageSides`. The working side's `working` joins the reload key, as a PDF's does.
- The one scroll estimates these sections as images.

### `diff-view.js`

- An `image` view with a `quickLook` line shows it above the comparison, before notes and comments.
- A `lines` view with a `quickLook` reason shows the fallback line: over the sizes for a binary file, over the line diff for a text one.
- Comments and notes are file-level while pictures show, as for images.

### Words

The same in both vocabularies:

| Key | Text |
|---|---|
| `firstPage` | The picture shows the first page only. |
| `sameFirstPage` | Both first pages look the same. The change is further in, or doesn't show in a picture. |
| `samePicture` | Both pictures look the same. The change doesn't show in them. |
| `noPicture` | macOS has no picture of this file. |
| `tookTooLong` | macOS took too long to draw this file. |
| `tooLarge` | A version of this file is over 100 MiB, too large for {view}. |
| `notRegular` | as Image compare's |

### Docs

- `docs/settings.md`: the switch is on in Product mode; the file types; that pictures depend on the Mac's macOS and apps; the 100 MiB limit; the view chooser's paragraph.
- README: Product mode's list of file views gains documents, artwork, video and fonts as pictures.

## Left to step 5

Sound's view, the Quick Look button, and the lines that point to it.

## Verification

- `node --test web/test/quick-look.test.js`:
  - each reply state, and malformed replies;
  - each row of both tables above, for changed, added and removed files;
  - the order of reasons when the sides have different ones;
  - `media.json`'s replies: "Pay claims within 5 days" gives `sameFirstPage`, "Credit the badge's artist" `samePicture`, and "Bigger badge" a comparison for the badge and `noPicture` for the logo.
- `node --test web/test/file-kinds.test.js`: each kind's chooser as text and binary, a text `.key` without one, and none for submodules, LFS pointers and nested repositories.
- `swift test --filter ModesTests`, and `swift run make-fixtures`, which changes only `modes.json`.
- Mock-mode review:
  - `?mock=media&mode=product`, side by side and blended, and with `&notes`: every row of step 2's history, and the uncommitted changes;
  - `?mock=media&on=quickLook`: the same in the diff pane;
  - `?mock=media`: choosers offered, nothing else changed;
  - `?mock=book&mode=product` and `?mock=office&mode=product`: unchanged.
