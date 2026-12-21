# Step 4 — Pictures in the window

## Goal

The user adds a picture to a comment by dropping it on the window, pasting it into the comment, or choosing it with Add Picture…. They mark an area on it in the marker, and see it on the comment's card. Saving writes the outlined copy. Every file a comment or an editor stops using is deleted. Copy as message names pictures in its footer.

## Files affected

| File | Change |
|---|---|
| `web/js/pictures-view.js` | New: the picture thumbnail with its mark, the marker, and the drop overlay |
| `web/js/review-view.js` | The editor's picture row and paste handling; the card's thumbnail |
| `web/js/notes-view.js` | `createImageViewer.open` draws a mark |
| `web/js/main.js` | The picture cache; adding, marking, removing and saving pictures; drops and the overlay; discards; the footer's words by noun |
| `web/js/words.js` | The pictures' words, in both vocabularies |
| `web/css/app.css` | The picture row, thumbnails, marks, the marker and the overlay |
| `README.md` | Pictures on comments |
| `docs/cli.md` | Adding a picture to a comment, and pictures in Copy as message |
| `docs/settings.md` | Pictures share the screenshots folder, whatever the Screenshots switch |

## Change surface

### `pictures-view.js`

```js
/** A picture's thumbnail at most `maxHeight` CSS px high, sized from its pixels before it loads, with its mark drawn over it. */
export function pictureThumbnail(picture, { url, alt, maxHeight })
/** The marker: a dialog over the page in which a drag marks an area of a picture. */
export function createPictureMarker(root)
/** The overlay that says what dropping files on the page does. */
export function createDropOverlay(root)
```

- **The thumbnail.** Its box takes its size from the picture's `width` and `height` when drawn: at most `maxHeight` high and its container's width. So it never changes size when the image loads, and the margins' stacking holds.
  - The mark is drawn at `markBox` over the image.
  - With no `url`, the box shows `alt` as text.
- **The marker,** `open({ url, picture, alt, onDone })` and `close()`, is a modal `dialog`. The page's shortcuts wait while it's open, as they do for the image viewer.
  - **Its states:**
    - **unmarked:** the picture fitted to the window, with "Drag across the picture to mark what your comment is about.";
    - **dragging:** a live rectangle from the pointer's start, with the pointer captured;
    - **marked:** the mark drawn, and Clear enabled.
  - **Its actions:**
    - a drag ends through `markFromDrag`. A mark replaces the one shown, and a click changes nothing.
    - Clear removes the mark.
    - Done, or Return, calls `onDone(rect | null)` and closes.
    - Cancel, Esc or a click outside the picture closes without calling it.
- **The drop overlay,** `show(text)` and `hide()`, covers the page with the text, without taking pointer events.

### `review-view.js`

- **`commentEditor`** gains:
  - the inputs `picture` (a `Picture` or null), `busy` and `pictureURL`;
  - the callbacks `onAddPicture`, `onMarkPicture`, `onRemovePicture` and `onPastePicture(file)`.
- **The picture row's states:**
  - **none:** Add Picture…;
  - **adding** (`busy` is `'adding'`): "Adding the picture…", with Save disabled;
  - **shown:** the thumbnail (`maxHeight` 160), Mark an Area…, or Change the Mark… with a mark, and Remove Picture. Clicking the thumbnail does what Mark an Area… does.
  - **saving** (`busy` is `'saving'`): "Saving the picture…", with Save and the row's controls disabled.
- **Paste.** A paste in the text area whose `clipboardData.files` holds a file calls `onPastePicture` with the first, and inserts no text. Any other paste is left to the text area.
- **Esc** cancels when `cancelsOnEscape` holds, in place of the text-only check.
- **`commentNode`** passes the editor's `picture` and `busy`.
- **`commentCard`** draws a comment's picture as a thumbnail (`maxHeight` 120) after its text and before the reply.
  - A click on the thumbnail calls `onOpenPicture(key)` and doesn't otherwise act on the card.
  - Its `alt` says whether the picture has a mark.
  - The header's Screenshot badge stays for Heres' own screenshot.
- Both read the picture's data URL through `pictureURL(source)` from the actions, so the views that place cards don't change.

### `notes-view.js`

```js
/** Shows the image at `url` with `alt` as its text, scaled down to fit the window, with `mark`, a markBox, drawn over it when given. */
open(url, alt, mark = null)
```

Kept notes' calls don't change.

### `main.js`

- **State:**
  - `pictureURLs`, a `Map` from a picture's `source` to its data URL. It is filled by the `importPicture` and `choosePicture` replies, kept while the review is open, and cleared when the review closes.
  - The editor's `picture`, `written` and `busy`, as step 3 shapes them. `openEditor` and `editComment` set them from the comment.
- **Adding a picture** from a drop, a paste or Add Picture…:
  1. Refused while the editor is `busy`: "A picture is still being added."
  2. A file over 20 MiB is refused before it is read, with the app's `pictureTooLarge` message.
  3. `importPicture` with the file's bytes, or `choosePicture`. A `cancelled` reply changes nothing.
  4. On success, the reply's path joins `written`, and the editor's picture becomes `addedPicture`, replacing any other.
  5. On failure, the notice shows the app's message for the picture codes. Otherwise it shows "The picture couldn't be added: {error}".
  6. An editor closed or replaced meanwhile discards the new file.
- **Mark an Area…** opens the marker on the editor's picture. `onDone` sets the editor's picture to `withMark` of it.
- **Remove Picture** sets the editor's picture to null.
- **Saving:**
  1. When the editor's picture `needsOutline`, `busy` becomes `'saving'` and the page calls `markPicture` with its `source` and `rect`.
  2. On success, the path joins `written` and the picture becomes `withOutline` of it.
  3. On failure, the editor stays open with "The marked picture couldn't be saved, so the comment isn't saved yet: {error}".
  4. The draft is then added, or updated with `updateDraft(…, picture)`.
  5. The page discards `editorDiscards` with the saved picture as `after`.
- **Cancelling**, or an editor replaced by another, discards `editorDiscards` with `after` equal to `before`, beside a new comment's screenshot as today. Deleting a draft and closing the review discard through `screenshotPaths`, which now holds pictures.
- **Drops.** On the document, for drags whose `dataTransfer.types` include `Files`:
  - **`dragenter` and `dragover`** are always cancelled, so a file drop never navigates the page. They show the overlay:
    - "Drop to add the picture to your comment" with an editor open;
    - "Drop to comment with this picture" without one, while Reviews is on.
  - **`dragleave`** out of the page and **`drop`** hide it.
  - **A drop's rules:**
    1. With Reviews off: "Turn on Reviews in Settings to comment with a picture."
    2. Several files: the first, with "A comment holds one picture, so Heres added the first."
    3. With an editor open: the picture is added to it.
    4. Without one, Comment's flow runs first: the Website view's when it is open, else `addComment`. When it opens an editor, the picture is added to it. When it refuses, its notice shows and nothing is read.
  - Drags without files, such as selected text, are left alone.
- **Opening a card's picture** shows it in the image viewer with its mark.
- **The Copy as message footer:**
  - the action reads "Copy Screenshots", "Copy Pictures" or "Copy Images" by the message's noun;
  - the copied notice says "screenshot", "picture" or "image", one or many;
  - `copyScreenshots` takes the message's `attachments`.

### `words.js`

The `review` group gains, the same in both vocabularies:

- the row's controls and states: "Add Picture…", "Mark an Area…", "Change the Mark…", "Remove Picture", "Adding the picture…", "Saving the picture…";
- the thumbnails' alts: "Your picture", "Your picture, with the area you marked";
- the marker's hint and its Clear, Cancel and Done;
- the overlay's two texts, and the notices above;
- the footer's action and copied notice for each noun, with one and other forms where a count shows.

### Docs

- **README,** the Notes and reviews bullet: "Add a picture to any comment, such as a screenshot from your phone, by dropping, pasting or choosing it, and mark the area you mean; your agent sees it outlined."
- **`docs/cli.md`:**
  - **The Add Comment paragraph:** dropping a file on the window, pasting it into the comment, or Add Picture… adds a picture. A drop with no comment open starts one as Add Comment does. Mark an Area… outlines one area. A comment holds one picture.
  - **The Copy as message paragraph:** pictures are numbered with the screenshots, and the footer copies both.
- **`docs/settings.md`,** the Screenshots paragraph: the pictures you add to comments are kept in the same folder and deleted the same way, whether this switch is on or off.

## Verification

- `node --test 'web/test/**/*.test.js'`: the existing tests pass, and `words.test.js` keeps both vocabularies' keys equal.
- **Mock-mode review** (`scripts/dev.sh`):
  - **`?mock=app&mode=product`:**
    - Comment on a code file's section, then Add Picture… gives the mock's phone screen;
    - Mark an Area… with a drag, then Done, shows the mark on the editor's thumbnail;
    - Save gives a card with the thumbnail and its mark. A click opens the viewer with the mark;
    - edit the draft, Change the Mark…, Clear, and Save;
    - Remove Picture, then Esc with blank text, cancels; with a new picture and blank text, Esc doesn't;
    - with a picture and no text, closing the review asks first;
    - Copy as Message offers Copy Pictures, and Send Review sends;
    - dragging a file over the window shows the overlay, and dropping one with no comment open opens the editor on the shown file with the picture.
  - **`?mock=website&mode=product`:**
    - a pinned comment's editor in the 280 px margin with a picture;
    - its card's thumbnail keeps the margin's cards from overlapping;
    - Copy as Message with a screenshot and a picture offers Copy Images.
  - **`?mock`:** the editor's Add Picture… row in the line diff and the details pane, and a card's thumbnail beside its lines.
  - **`?mock=app&mode=product&pictureError`:** the refusal's notice, with the editor unchanged.
- **Launch, asked first:** `scripts/build.sh debug`, then the built app on a scratch repository with a changed file. The checks are recorded in the step's log:
  1. A PNG dropped from Finder with no comment open opens the editor on the shown file with the picture.
  2. A photo dragged from Photos, a promised file, replaces it. A HEIC is read upright.
  3. A screenshot copied with ⌃⇧⌘4, pasted into the comment's text, replaces it.
  4. Add Picture… opens the Open panel as a sheet.
  5. Mark an area, Save and Send. `heres review` in the repository prints `picture` with `rect`, and its PNG shows the red outline there.
  6. A text file dropped shows the refusal, and the page stays as it was.
  7. Closing the window leaves no picture of it in the screenshots folder.
