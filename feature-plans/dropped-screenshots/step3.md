# Step 3 — The picture model

## Goal

The page's decisions about pictures, as pure modules tested under node:

- the mark a drag draws, and where to draw it over a shown picture;
- when an outlined copy must be written;
- which files go when an editor saves or cancels;
- a comment's picture in the bridge's review;
- an editor holding only a picture counting as unfinished work;
- pictures in Copy as message.

## Files affected

| File | Change |
|---|---|
| `web/js/pictures.js` | New: marks, their boxes, a picture's files and outline, and an editor's discards |
| `web/js/review.js` | `picture` on comments and drafts; `screenshotPaths` takes picture files; `reviewParams` sends `{path, rect}`; `holdsWork`, `pictureChanged`, `cancelsOnEscape`; the refusals and `unsentCount` count a changed picture |
| `web/js/review-message.js` | Pictures among the attachments; the noun; `messageComments` refuses on unfinished work |
| `web/js/main.js` | Uses `reviewMessage`'s `attachments`, the only call site that changes |
| `web/test/pictures.test.js` | New |
| `web/test/review.test.js` | The new and changed functions |
| `web/test/review-message.test.js` | Pictures in the message; the return value's new keys |

## Change surface

### Shapes

```js
/** @typedef {{ x: number, y: number, width: number, height: number }} Rect */
/** @typedef {{ source: string, width: number, height: number, rect: Rect | null, path: string | null }} Picture */
```

- **`Picture`** is a comment's or an editor's picture in the page:
  - `source`: the unmarked PNG;
  - `width`, `height`: its pixel size;
  - `rect`: the mark in its pixels;
  - `path`: the file agents read. That is `source` without a mark, the outlined copy once written, and null while a mark waits for its copy.
- **`Comment`** gains `picture?: Picture`.
- **`Editor`** gains:
  - `picture: Picture | null`, its comment's picture when it opens;
  - `written: string[]`, the files written while it is open;
  - `busy: 'adding' | 'saving' | null`.

### `pictures.js`

```js
export const MIN_DRAG = 8;
/** The mark a drag draws, in the picture's pixels; null for a click. Points are CSS px in the shown box, whose size is `shown`. */
export function markFromDrag(start, end, shown, size)
/** The mark's box over its picture, in percent of the picture's width and height: { left, top, width, height }. */
export function markBox(rect, size)
/** An added picture: the reply of `importPicture` or `choosePicture`, without a mark. */
export function addedPicture({ path, width, height })
/** The picture with `rect` as its mark, or none for null; a new mark waits for its outlined copy. */
export function withMark(picture, rect)
/** The picture once its outlined copy is written at `path`. */
export function withOutline(picture, path)
/** Whether saving must first write the outlined copy. */
export function needsOutline(picture)
/** Whether two pictures, either null, are the same file with the same mark. */
export function samePicture(a, b)
/** A picture's files: its source and its outlined copy; none for null. */
export function pictureFiles(picture)
/** The files to discard when an editor closes: those it wrote and its comment's old picture's, less the saved picture's. */
export function editorDiscards({ before, after, written })
```

**The mark from a drag.** This is a decision:

1. Clamp both points into the shown box.
2. When both the horizontal and the vertical distance are under `MIN_DRAG` CSS px, it's a click: null.
3. Scale each coordinate by the picture's pixels per shown CSS px, on its axis.
4. The mark runs from the floor of the smaller coordinates to the ceiling of the larger, within the picture. Its width and height are at least 1.

**Marks and outlines:**

- `withMark(picture, rect)`:
  - an equal mark leaves the picture as it is;
  - null removes the mark, and `path` becomes `source`;
  - another mark sets `path` to null.
- `needsOutline` is true when the picture has a mark and `path` is null.

**Discards:**

- On save, `after` is the saved picture: (`written` ∪ files of `before`) less files of `after`.
- On cancel, `after` is `before`, which leaves `written` less files of `before`.

Example call site:

```js
discardFiles(editorDiscards({ before: editor.place.picture ?? null, after: saved, written: editor.written }));
```

### `review.js`

- **`addDraft`** takes a `picture` among the fields, unchanged.
- **`updateDraft(review, key, text, picture)`:**
  - `picture` undefined keeps the draft's picture;
  - null removes it;
  - a `Picture` replaces it.

  Sent comments still throw.
- **`screenshotPaths(comments)`** returns every file a comment holds: its screenshot and its picture's files, without repeats. Its doc says so; its name stays, since all of them live in the screenshots folder.
- **`reviewParams`** sends a picture as `{path, rect}`, `rect` left out without a mark, and never sends `source`, `width` or `height`. A sent comment's `path` is never null, since saving writes the outline first.
- **`pictureChanged(editor)`** is true when `editor.picture` isn't `samePicture` as its comment's picture: `editor.place.picture`, or none for a new comment.
- **`holdsWork(editor)`** is true when an editor is open whose text isn't blank, or whose picture changed. `addRefusal`, `sendRefusal`, `editRefusal` and `unsentCount` use it where they used `holdsText`, with the same notices.
- **`cancelsOnEscape(editor)`** is true when the text is blank or unchanged and the picture is unchanged.
- `holdsText` stays for what concerns text alone.

### `review-message.js`

```js
/** The message for `comments`: { text, attachments, noun }, the attached files in the order the text names them, and what they are. */
export function reviewMessage(comments, { instructions, subjects })
```

- **`attachments`:** each comment's `screenshot`, then its `picture.path`, counted together from 1.
- **`noun`:**
  - `'screenshots'` when every attachment is a screenshot;
  - `'pictures'` when every one is a picture;
  - `'images'` with both;
  - null without attachments.
- **A comment's lines:**
  - the screenshot line, as now: "Screenshot 2";
  - after it, a picture's: "Picture 3, added by the user", ending ", the area they mean outlined in red" when it has a mark.
- **The closing sentence:**
  - one attachment: "Screenshot 1 follows as an attachment." or "Picture 1 follows as an attachment.";
  - several: "Screenshots 1 to N follow as attachments, in that order.", with "Pictures" or "Images" by the noun.
- **`messageComments`** refuses on `holdsWork`, as Send does.
- **`main.js`** reads `message.attachments` where it read `message.screenshots`. Step 4 words the footer's action by the noun.

## Verification

Tests first (`tdd` skill), then `node --test 'web/test/**/*.test.js'`.

- **`pictures.test.js`:**
  - `markFromDrag`:
    - a drag in each direction;
    - a drag past the box's edges, clamped;
    - a click, and a drag under 8 px on both axes;
    - a thin drag over 8 px on one axis only;
    - a picture shown at half its size;
    - rounding at the edges, and the size of 1 at least.
  - `markBox` at the corners.
  - `withMark`: an equal mark, a new mark, and none.
  - `needsOutline` before and after `withOutline`.
  - `samePicture` with nulls, another source, and another mark.
  - `pictureFiles` without a mark, with one waiting, and with one written.
  - `editorDiscards`:
    - a new comment saved with a picture, then marked;
    - a draft's picture kept, replaced, re-marked or removed;
    - a cancel after adding two pictures.
- **`review.test.js`:**
  - `updateDraft` keeps, replaces and removes a picture;
  - `screenshotPaths` with a screenshot, a picture and its outlined copy;
  - `reviewParams` without the page's own fields, with and without a mark;
  - `holdsWork` and `cancelsOnEscape` for blank text with an unchanged, added, re-marked and removed picture;
  - `addRefusal`, `sendRefusal`, `editRefusal` and `unsentCount` with an editor holding only a picture.
- **`review-message.test.js`:**
  - a picture alone, with and without a mark;
  - a comment with both a screenshot and a picture;
  - the closing sentence and the noun for each mix;
  - `messageComments` refusing an editor holding only a picture.

  The existing tests read `attachments` where they read `screenshots`, and their texts are unchanged.
