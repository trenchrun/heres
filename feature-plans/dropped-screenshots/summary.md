# Dropped screenshots — plan summary

## Goal

The user adds a picture to a review comment: a screenshot from their phone or the Simulator, or any image, to show what Heres can't render, such as an app's screen. They drop it on the window, paste it, or choose it. They can mark one area on it. The agent reads the picture with the marked area outlined in red, and gets that area's coordinates.

This is step 6.3, `dropped-screenshots`, of [the roadmap's Modes](../../docs/modes-roadmap.md#order). It builds on:

- [`review-comments`](../review-comments/summary.md): the review, its cards, editor, drafts, delivery and replies;
- [`rendered-comments`](../rendered-comments/summary.md): the screenshots folder, the window's ledger, `discardScreenshots`, and the comment fields agents read;
- [`agents-outside-cli`](../agents-outside-cli/summary.md): `read_screenshot`, Copy as message and Copy Screenshots;
- [`version-notes`](../version-notes/summary.md): the image viewer, and "picture" as the word for an image in the window.

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **What a comment holds.** A comment gains one optional field, `picture`. Comments without it are unchanged.

  | Field | Holds | Limit |
  |---|---|---|
  | `picture.path` | The absolute path of a PNG in Heres' screenshots folder: the user's picture, with the marked area outlined when there is one | as `screenshot`'s: absolute, ending in `.png`, at most 1,024 characters |
  | `picture.rect` | The marked area, `{x, y, width, height}`, in the PNG's pixels, absent without a mark | whole numbers; `x`, `y` from 0; `width`, `height` from 1; `x + width` and `y + height` at most 1,200 |

  - Any comment can have a picture: on a file, lines, rendered text, a page, cells or another place in a file. A comment has at most one.
  - A comment with a picture still needs its text, as every comment does.
  - Heres' own `screenshot` and the user's `picture` can both be on a comment.
- **Adding a picture.** In either mode, with the Reviews tool on. No new tool or setting.
  - **Drop.** Files dropped anywhere on the window's page go to the open editor. With no editor open, the drop first does what Comment (⇧⌘K) does, then adds the picture to the editor it opens. When Comment refuses, the notice says why and nothing is added.
    - While files are dragged over the page, an overlay says what a drop does.
    - A drop of several files adds the first, with a notice.
    - A file drop never navigates the page away.
    - In the Website view, a drop on a preview side reaches the site, as in a browser. The margin and the rest of the window take pictures.
  - **Paste.** A paste holding a file in the editor's text adds it as the picture, instead of inserting text.
  - **Add Picture…** in the editor opens the Open panel as a sheet, for one image file.
  - A new picture replaces the editor's picture and its mark.
  - **The rule for reading a picture.** This is a decision, implemented in the app:
    1. The file is at most 20 MB (20 MiB) and its first image at most 50 megapixels. Larger is refused.
    2. ImageIO reads its first image: PNG, JPEG, HEIC, TIFF, GIF, WebP, and the other formats macOS reads. Anything else is refused: "This file isn't a picture Heres can read."
    3. It is turned upright by its orientation.
    4. It is scaled down, never up, to fit 1,200 × 900 pixels in its own orientation: the long side at most 1,200, the short side at most 900. A 1,179 × 2,556 phone screenshot becomes 1,200 pixels high and about 554 wide.
    5. It is written as `<UUID>.png` in the screenshots folder, without the original's metadata, such as its location, and recorded in the window's ledger.
- **Marking an area.** Clicking the editor's picture, or Mark an Area…, opens the marker over the window: the picture fitted to the window, where a drag draws a rectangle. A new drag replaces it, Clear removes it, Done (Return) keeps it, and Cancel (Esc) leaves the mark as it was.
  - **The outline.** This is a decision, implemented in the app. When the comment is saved with a mark, Heres writes a copy of the picture with:
    1. a red (#FF3B30) band `w` pixels wide just outside the rectangle, where `w` is the larger of 2 and the picture's long side ÷ 300, rounded;
    2. a white band half as wide, at least 1 pixel, outside the red;
    3. both bands cut at the picture's edges, and nothing drawn inside the rectangle.

    `picture.path` names that copy. The unmarked picture stays as the page's own, for marking again, and agents never see it.
- **The editor.** It gains a picture row with Add Picture… and, once a picture is added, its thumbnail with the mark, Mark an Area… (or Change the Mark…) and Remove Picture.
  - Save waits while a picture is being added or its outline written. A failed outline keeps the editor open with a notice.
  - Esc cancels only while the text is blank or unchanged and the picture is unchanged.
  - An editor holding a new or changed picture counts as unfinished work, as one holding text does: another comment, Send and closing the review ask first.
- **Cards.** A card shows its picture as a thumbnail whose box is sized from the picture's pixels before it loads, so the margins' stacking doesn't move. The mark is drawn over it. A click opens the image viewer at full size, with the mark.
- **Files.** Pictures live with the screenshots, in `screenshots/` beside the state file, under the window's ledger. They go:
  - when a draft is deleted, an editor is cancelled, or a picture is replaced or removed and its comment saved;
  - when the review closes or the window closes;
  - with the folder, at quit.
- **Agents.**
  - `heres review`, the prompt hook and the MCP review tools print `picture`, in the full and the compact form.
  - `read_screenshot` gains `picture`: true returns the comment's picture, with its outline, instead of its screenshot, as a JPEG of at most 100,000 bytes.
  - `read_reviews`' description, `read_screenshot`'s, and the server's instructions name `picture`.
  - The `heres` skill's `rendered.md` covers `picture`, and `SKILL.md` points to it for comments with a picture.
- **Copy as message.** A comment's picture is attached after its screenshot, counted with the screenshots: "Picture 2, added by the user", with ", the area they mean outlined in red" when marked. The closing sentence and the footer's action name screenshots, pictures, or images when both kinds are attached: "Copy Screenshots", "Copy Pictures" or "Copy Images".
- **Mock mode.** The mock bridge answers `importPicture` and `choosePicture` with a phone screen that `make-fixtures` draws into `picture.json`, and `markPicture` with a new path. `?pictureError` refuses every picture.
- **Docs:**
  - `docs/cli.md`: `picture` in the review's fields, adding a picture, and pictures in Copy as message;
  - `docs/mcp.md`: `picture` and `read_screenshot`'s `picture`;
  - `docs/claude-code.md`: reading a picture may ask for permission, as a screenshot does;
  - `docs/settings.md`: pictures share the screenshots folder, whatever the Screenshots switch;
  - `docs/development.md`: the mock picture and `?pictureError`;
  - README: pictures on comments;
  - `CLAUDE.md`: Architecture's Heres, heres-cli and make-fixtures lines. Approving this plan approves those edits.

## Out of scope

- Comments on a whole version, without a file. A picture joins a comment made the existing ways.
- Commenting on, or marking, a kept note's picture.
- Rectangles on image files in the image renderer, the roadmap's "Image (later)". The marker built here is meant for reuse there.
- Several pictures on one comment, and marks other than one rectangle: arrows, text, blurring.
- Drops on the Website view's preview sides.
- Adding or changing a picture on a sent comment.
- Thumbnails of Heres' own screenshots on cards.
- Pictures in Send Selection (⌘↩) and `heres selection`.
- Carrying pictures off the Mac: 9 `mailbox-relay`.

## Approach

- **GitCore.** `ReviewComment` gains `picture`, a `ReviewPicture` with its rules and coded form. `BridgeRequest` gains `importPicture`, `choosePicture` and `markPicture`, and raises the screenshots' path limits.
- **The CLI.** `read_screenshot` reads either image of a comment, through the same folder check. The MCP texts and the skill name `picture`.
- **The app.** A new `Pictures.swift` reads, turns, scales, strips and writes a picture, and draws the outline, with ImageIO and Core Graphics, off the main actor. The bridge answers the three requests, records each file in the window's ledger, and runs the Open panel as a sheet.
- **Pure modules,** each tested under node:
  - `pictures.js`: the mark from a drag, the mark's box over a shown picture, whether a picture needs its outline written, and which files an editor's save or cancel discards;
  - `review.js`: a comment's files, `picture` in the bridge's review without the page-only fields, a draft's picture on save, and an editor's unfinished work;
  - `review-message.js`: pictures in the message, and the noun for the attachments.
- **Views.**
  - `review-view.js`: the editor's picture row and the card's thumbnail;
  - `pictures-view.js`: the thumbnail with its mark, the marker, and the drop overlay;
  - `notes-view.js`: the image viewer shows a mark;
  - `main.js`: drops, pastes, Add Picture…, the drop overlay, saving with the outline, and discarding files.

**Bridge contract:**

| Request | Params | Reply | Errors |
|---|---|---|---|
| `importPicture` | `{content}`: the dropped or pasted file's bytes, base64, at most 20 MiB decoded | `{path, width, height, content}`: the written PNG's path, pixel size and bytes, base64 | `pictureUnreadable`, `pictureTooLarge`, `pictureFailed`, `windowClosed` |
| `choosePicture` | `{}` | as `importPicture`, or `{cancelled: true}` | as `importPicture` |
| `markPicture` | `{path, rect: {x, y, width, height}}`: an unmarked picture in the window's ledger, and the mark in its pixels | `{path}`: the outlined copy | `pictureGone`, `pictureFailed` (the mark outside the picture, or the copy not written), `windowClosed` |

- `discardScreenshots` takes up to 400 paths, three files for each of 100 comments and the editor's. `copyScreenshots` takes up to 200, a screenshot and a picture for each comment.
- The page shows pictures from the PNG bytes the replies carry, kept for the review's life. The mark is drawn by the page over the unmarked picture, so the outlined copy is never read back.

## Dependencies

None added. Swift 6.4.4 (tools 6.0, Swift 6 language mode), Node 24.9, macOS 14 and git as today. No git command is added.

- **ImageIO:** `CGImageSourceCreateWithData`, `CGImageSourceCopyPropertiesAtIndex` for the pixel size and orientation before decoding, and `CGImageSourceCreateThumbnailAtIndex` with `kCGImageSourceCreateThumbnailFromImageAlways`, `kCGImageSourceCreateThumbnailWithTransform` (applies the orientation) and `kCGImageSourceThumbnailMaxPixelSize` (the long side). `CGImageDestinationAddImage` without properties writes no metadata.
- **AppKit:** `NSOpenPanel` with `allowedContentTypes: [.image]` (UniformTypeIdentifiers), as a sheet, as the bridge's `chooseSiteFolder` runs one.
- **WebKit:**
  - Files dropped on a page reach it as `DataTransfer.files` on `drop`, once `dragover` is cancelled.
  - Files promised by the drag source, such as Photos', are received by WKWebView since macOS 10.12, except in sandboxed apps; Heres isn't sandboxed ([WebKit bug 165204](https://bugs.webkit.org/show_bug.cgi?id=165204), [183489](https://bugs.webkit.org/show_bug.cgi?id=183489)).
  - A pasted image reaches the page as `ClipboardEvent.clipboardData.files` since Safari 11.1, with TIFF converted to PNG on macOS ([WebKit blog, Clipboard API Improvements](https://webkit.org/blog/8170/clipboard-api-improvements/)).

  Step 4's launch checks each source: a Finder file, a promised file, a screenshot pasted from the clipboard.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| How the mark reaches the agent | Outlined in red on the copy the agent reads, and `rect` in its pixels: an outline reads unambiguously in any chat, and the numbers allow a crop (chosen) | Agents locating areas reliably by coordinates alone: drop the copy |
| Pictures per comment | One; a second comment carries another (chosen) | Users wanting before-and-after pictures on one comment |
| Picture size | The screenshots' cap, 1,200 × 900, in the picture's own orientation, so a portrait phone screenshot keeps 1,200 pixels of height. At most 1,419 visual tokens, as a screenshot | Small text unreadable in phone screenshots |
| Input limits | 20 MB and 50 megapixels, which take a 48-megapixel iPhone photo and refuse decompression bombs | Users' pictures refused |
| Where marking happens | In a marker over the window, since the margins' editors are 280 px wide | — |
| A tool switch | None: a picture costs context only when the user adds one, and Settings' Screenshots cost line covers reading it | Engineering users wanting the editor without the picture row |
| Drops with no editor open | Do what Comment does, then add the picture | Users surprised by which file the comment lands on |
| Drops on preview sides | Left to the site | Users dropping there and expecting a page comment: the preview's script reports drops |

## Risk and rollback

- **Blast radius:**
  - the review's comment model, the state file, and every agent-facing review output;
  - the comment editor and cards in every view that shows them, and the margins' stacking;
  - the page's drag-and-drop and paste handling;
  - the bridge: three requests and two raised limits;
  - `read_screenshot`, the MCP texts and the skill.
- **Read-only guarantee:** unchanged. No git command is added, and nothing is written in a repository.
- **New reads and writes:**
  - Heres reads a file only when the user drops, pastes or chooses it.
  - It writes PNGs only in the screenshots folder, under new UUID names, each recorded in the window's ledger. `markPicture` reads, and `discardScreenshots` deletes, only ledger paths, so no page input reaches another file.
  - Pictures carry no metadata from their originals. Nothing leaves the Mac except through an agent's read or the user's copy.
- **Stored data:** no preference or file is added. The state file's comments carry `picture`.
- **What could break:**
  - **Engineering parity.** The editor gains the Add Picture… row in both modes. Nothing else changes until a picture is added.
  - **Losing work.** A picture without text must not vanish on Esc, another comment, Send or closing. `review.js`' unfinished-work rule covers each, with tests.
  - **The page navigating away** on a file drop, which an unhandled drop on a WKWebView can do. The page cancels every file drag over it.
  - **Memory.** A 20 MiB file is about 27 MB of base64 over the bridge. Decoding runs off the main actor, and the 50-megapixel cap bounds a decoded image to 200 MB.
  - **The margins.** A thumbnail's box is sized before its image loads, so a loading picture doesn't move cards.
  - **The agent's context.**
    - A picture adds about 170 characters to a comment. The hook's forms keep the review within its 9,000 characters.
    - The server's instructions are at 1,977 of their 2,000 characters; naming `picture` adds 16. If they don't fit, existing text gets shorter, not the cap.
    - `rendered.md` and `SKILL.md` stay under 4,000 bytes (`SkillTests`), and the reviews group under 7,000 characters (`MCPToolsTests`).
    - A picture costs up to 1,419 visual tokens when the agent reads it.
  - **Permission prompts.** In Claude Code's default mode, reading a picture asks the user, as a screenshot does.
  - **Version skew.** `Review` decoding rejects unknown keys, so an older `heres` reading a state file with `picture` fails. The CLI ships inside the app, so only an old command linked by hand is affected.
- **Rollback:** revert the steps' commits on `modes`, or don't merge `modes`. Pictures go with their windows and the folder at quit, as screenshots do.

## Step index

Expected size: about 2,500 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Pictures for agents: `ReviewPicture` on `ReviewComment` with its rules and coded form; `read_screenshot`'s `picture`; the MCP texts; the skill's `rendered.md` and `SKILL.md`; `docs/cli.md`, `docs/mcp.md`, `docs/claude-code.md`, `CLAUDE.md`'s heres-cli line | — | `swift test` (the field's rules and refusals, round trips, full and compact forms, the hook within its budget, `read_screenshot` on a picture and its refusals, the texts' caps) |
| 2 | Pictures in the app: `Pictures.swift` (reading, turning, scaling, stripping, writing, the outline); `importPicture`, `choosePicture`, `markPicture` and the raised limits; `make-fixtures`' `picture.json`; the mock bridge and `?pictureError`; `docs/development.md`, `CLAUDE.md`'s Heres and make-fixtures lines | 1 | `swift test` (decoding and refusals of the requests; each rule of reading a picture and of the outline on generated images, metadata gone); `swift run make-fixtures`; `node --test` (the mock's replies); `scripts/build.sh debug` |
| 3 | The picture model: `pictures.js` (the mark from a drag, its box, the outline's need, the files to discard); `review.js` (a comment's files, the bridge's review, a draft's picture, unfinished work); `review-message.js` (pictures, the noun) | 1 | `node --test` (each rule on small cases: drags past the edges and too short, replacing and removing pictures, saving and cancelling a draft's edit, Esc, the message with screenshots, pictures and both) |
| 4 | Pictures in the window: the editor's picture row, the marker, card thumbnails, the viewer's mark, drops with the overlay, pastes, Add Picture…, saving with the outline, discarding; the Copy footer's words; README, `docs/cli.md`, `docs/settings.md` | 2, 3 | `node --test`; mock-mode review of `?mock=app&mode=product`, `?mock=website&mode=product` and `?mock`, with `?pictureError`; launch, asked first: a Finder file, a promised file and a pasted screenshot added, marked and sent, then `heres review` and the outlined PNG |
