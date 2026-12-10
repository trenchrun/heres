# Step 5: Image compare, SVG compare and images in rendered Markdown

## Goal

An image or SVG file shows in the diff pane as its versions, side by side or blended with a slider, when its view's switch is on. Its header's chooser offers Compare beside today's sizes or the line diff. Rendered Markdown shows the images it references from the same version, and a placeholder for images from the web. Product mode turns both comparisons on.

## Files affected

| File | Change |
|---|---|
| `web/js/image-compare.js` | New: an image change's sides, the `content` reply's parsing, the states |
| `web/test/image-compare.test.js` | New |
| `web/js/image-view.js` | New: draws an image change's states and the layout control |
| `web/js/diff-view.js` | The body draws an image view; `setImageLayout` |
| `web/js/prose-view.js` | Markdown images through a loader; placeholders |
| `web/js/file-kinds.js` | `chooserState`'s image and SVG rows |
| `web/test/file-kinds.test.js` | Those rows |
| `web/js/main.js` | Loads an image change's sides and Markdown images; keeps `imageLayout` |
| `web/js/words.js` | The image view's and placeholders' texts, the chooser's new labels |
| `web/css/app.css` | Side by side, blend, checkerboard, placeholders |
| `Sources/GitCore/Modes.swift` | Product turns on `imageCompare` and `svgCompare` |
| `Tests/GitCoreTests/ModesTests.swift` | Product's defaults |
| `web/test/fixtures/modes.json` | Re-recorded |
| `docs/settings.md` | Image compare and SVG compare, on in Product mode |

## Change surface

### `image-compare.js`

```js
/** @typedef {{ hash: string|null, path: string }} SideRequest   null hash: the working tree */
/** @typedef {{ state: 'shown', type: string, url: string, size: number } | { state: 'absent' } | { state: 'notRegular' }
             | { state: 'tooLarge', size: number }} Side */

/** The `content` requests of an image change's sides at what's shown, `{ old, new }`, each null when that side doesn't exist. */
export function imageSides(change, { hash, parent, uncommitted });
/** Reads a `content` reply into a side, with a `data:` URL of the image's type; throws naming what was expected for malformed output. */
export function parseContent(reply, path);
/** The image view's state from both sides: added, removed, changed, or info with the reason the sizes show instead. */
export function compareState(change, old, updated);
```

- **`imageSides`:**
  - An added file has no old side, and a deleted file no new side.
  - The old side uses `oldPath` for a rename.
  - A parent of `empty` has no old side.
- **`parseContent`** reads both reply shapes from step 1: `entry` with `content`, or `working` with `content`.
  - The `entry` is parsed as mode, type, id and size.
  - A non-empty `content` becomes a `data:` URL of `imageType(path)`.
  - An absent path gives `absent`.
  - Mode `120000`, a type other than `blob`, or a missing size gives `notRegular`.
  - An empty `content` with a size over 10 MiB gives `tooLarge`.
- **`compareState`** gives one of:
  - `{ state: 'added', side }` or `{ state: 'removed', side }`;
  - `{ state: 'changed', old, new }`;
  - `{ state: 'info', reason: 'tooLarge'|'notRegular' }`, which falls back to today's binary or line-diff state with the reason's line.

```js
const old = parseContent(await bridge.request('content', imageSides(change, at).old), change.oldPath ?? change.path);
```

### The image view (`image-view.js`)

```js
/** Draws an image change's state in `root`, in a layout, side by side or blend; reports a change of layout. */
export function createImageView(root, { onLayoutChange });
```

| State | Shows |
|---|---|
| Added or removed | The one image, labelled Added or Removed, with its pixel dimensions and size |
| Changed, side by side | Old and new beside each other, labelled Before and After, each with its dimensions and size, scaled down to the same width share |
| Changed, blend | Both stacked in the larger one's box, with a slider from Before to After, starting at 50% |
| Can't show | A side the web view fails to decode: "Heres can't show this image", with today's sizes |
| Cards | File-level notes and comments at the top; images have no lines |

- **The layout control** is two options, Side by side and Blend, shown only for a changed image.
- Transparent pixels show over a checkerboard.
- Images never scale above their pixel size.
- SVGs load only as `<img>` sources.

### The `imageLayout` preference (persisted data)

- `prefs.global.imageLayout` is `'sideBySide'` or `'blend'`, saved with `setPrefs` when the control changes, as `diffLayout` is.
- A missing or unknown value reads as `'sideBySide'`. Older Heres versions ignore the key.

### Markdown images

```js
/** Loads an image a document references, at the document's version: a URL, or a placeholder's reason. */
loadImage({ src, side });
```

The prose view calls it for each image run, and `main.js` provides it to the view.

- **Resolving the source:**
  - A relative `src` resolves against the document's folder, and a `src` starting with `/` against the repository's root.
  - The version is the old one for removed blocks and the old segments of changed pairs, else the new one: the commit, the head or the working tree.
  - It loads through `content`, and only paths whose `imageType` isn't null.
- **Placeholders:**
  - An `http:` or `https:` source isn't loaded: "Image from the web isn't loaded", with the alt text and the host.
  - A path that's absent: "Image not found: <path>".
  - Another type, `..` above the root, or a reason from `compareState`'s info states: the alt text with that reason.
- Loaded images are kept by version and path while the same file shows.

### `chooserState`'s new rows

| Kind | Option off (git terms / plain words) | Option on |
|---|---|---|
| Image | Info / Details | Compare / Compare |
| SVG | Diff / Code | Compare / Compare |

### Loading

- With `imageCompare` or `svgCompare` on for the change's kind, the page loads the patch and blobs as today. While `classify`'s state is `binary` (images) or `text`/`large` (SVG), it also loads the sides' `content` and shows the image view.
- A failure of either `content` request shows in the body as the diff's other errors do. `contentsNotDownloaded` shows its message.
- The live reload's key includes the working side's `working` output.

### Product's defaults

`productSwitches` adds `imageCompare` and `svgCompare`.

## Verification

- `node --test web/test/image-compare.test.js`:
  - the sides of an added, deleted, modified and renamed change at a commit, in the uncommitted changes, and in a range;
  - `parseContent` on the `book` set's recorded replies at a commit and in the working tree;
  - an absent path, a symlink entry, a tree, and an over-limit reply;
  - malformed entries refused;
  - each `compareState`;
  - the image types in the URLs.
- `node --test web/test/file-kinds.test.js`: the image and SVG rows.
- `node --test web/test/words.test.js`: the new entries.
- `swift test --filter ToolCatalogTests`: Product's switches include both comparisons.
- `swift run make-fixtures` changes only `modes.json`.
- **Mock-mode review** of `?mock=book&on=imageCompare,svgCompare` (Engineering):
  - New cover and map: `images/cover.png` side by side and blended, with its transparent corner on the checkerboard;
  - `images/map.svg` compared;
  - `images/sketch.jpg` removed;
  - Start the book's images added;
  - the layout choice kept after a reload;
  - the chooser switching to Info and Diff and back;
  - the uncommitted `images/harbour.png` added.
- **Mock-mode review** of `?mock=book&mode=product`: Add chapter two's map image drawn in the document, the gull's placeholder, and the same images compared in plain words.
- **Mock-mode review** of `?mock=book&mode=product&notes`: the cover's file-level note above its images.

## Tests changed

| Test | Change | Reason |
|---|---|---|
| `ModesTests.swift` `productHasItsDefaultSwitches` | Also expects `imageCompare` and `svgCompare` on | Product's new defaults |

## Left to later steps

The image view inside the one scroll's sections: step 6.
