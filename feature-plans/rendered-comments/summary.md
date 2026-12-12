# Rendered comments — plan summary

## Goal

The user comments on what they see, not only on lines. They select text in rendered Markdown or a Reading view, select text on a website page, or pin an element on it. Each comment carries what the user saw: the quote, the element, and a screenshot. It also carries the most precise source location Heres can compute, so the agent finds the passage by searching its text, even after edits. Cards sit in a margin beside rendered prose and website pages, with numbered pins on the pages. One click asks the agent to undo or keep a change. On the agent's later versions, a comment shows again where its passage still is, or says the passage changed since.

This is step 2.5, `rendered-comments`, of [the roadmap's Modes](../../docs/modes-roadmap.md#order). It builds on:

- [`review-comments`](../review-comments/summary.md): the review, its cards, bar, delivery and replies;
- [`rendered-changes`](../rendered-changes/summary.md): the prose model and view, and the one scroll;
- [`site-previews`](../site-previews/summary.md): the Website view, the preview's web views and their script;
- [`agent-commits`](../agent-commits/summary.md): the review instructions;
- [`modes`](../modes/summary.md): the catalog and `modes.json`.

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **What a comment holds.** A comment gains five optional fields. Comments without them are unchanged.

  | Field | Holds | Limit |
  |---|---|---|
  | `quote` | The text the user selected, or a pinned element's text, as it reads: whitespace runs as one space, trimmed. A longer text is cut at the last space before the limit and ends with "…" | 1 to 1,000 UTF-16 code units, not blank |
  | `side` | The version the user saw: `old` (deleted text, or the Before page) or `new` | `old` or `new` |
  | `page` | The website address the comment was made on: path and query | starts with `/`, at most 4,096 |
  | `element` | `{path, html}`: a CSS selector of the pinned element, or of the element holding the selected text; and the start of its HTML, whitespace runs as one space, cut with "…" | each 1 to 500 |
  | `screenshot` | The absolute path of a PNG in Heres' screenshots folder | at most 1,024, ending in `.png` |

  - `side` comes with `quote`, `element` or `page`, and equals `lines.side` when both are present.
  - `element` needs `page`.
  - A page comment may have `lines` without `diffLines`: the lines of the element's tag in `file` on `side`. Every other comment with `lines` has `diffLines`, as now.
- **Where comments are made.** In either mode, with the Reviews tool on.

  | View | The user marks | The comment holds |
  |---|---|---|
  | Rendered Markdown, Reading view | text | `quote`, `side`, and the `lines` and `diffLines` of the blocks holding it |
  | Rendered Markdown, Reading view | a change's Undo this or Keep this | the text "Undo this change." or "Keep this change.", and the change's `quote`, `side`, `lines` and `diffLines` |
  | Website view | text on a side | `page`, `file`, `quote`, `side`, `element` (the element holding it), and `lines` when found |
  | Website view | an element, pinned | `page`, `file`, `quote` (its text, when it has any), `side`, `element`, and `lines` when found |
  | Website view | nothing | `page`, `file` and `side`: a comment on the page |

  - **Rendered prose.**
    - ⇧⌘K and the file header's Comment use the prose view's selection when it holds text, else they comment on the file, as now.
    - The selection rule is under [Approach](#approach).
  - **Undo this and Keep this.**
    - Hovering a change in a rendered document of a changed or renamed file shows both.
    - A change is either a run of adjacent deleted and inserted words in a changed block, or a removed or added block.
    - A click adds a draft at once, without the editor. It can be edited or deleted like any draft.
    - The change's quote is its inserted text on `new` when it inserts any, else its deleted text on `old`.
    - The texts are the same in both vocabularies.
  - **The Website view.**
    - Its chrome gains Pin and Comment.
    - Pin turns on pin mode in both sides. The pointer outlines the element under it, and a click pins that element instead of reaching the site. The click ends pin mode, and so does Esc.
    - Comment, or ⇧⌘K while the view shows, comments on the latest text selected on a side. With none, it comments on the page of the side shown: the After side, or the Before side alone in One at a time.
    - A page whose address isn't in the version, and isn't served by the site's `404.html`, refuses comments with a notice.
- **Screenshots.**
  - **The tool.** A new switch, Screenshots (`screenshots`), in the Agent region after Reviews: off in Engineering, on in Product.
  - **When.** While it's on, starting a comment in a rendered view saves a crop of what the user saw, before the editor opens. Undo this and Keep this save one too.
  - **What it shows.**
    - Prose: the selected blocks, or the change.
    - A website side: the element or the selection, with its pin drawn; for a page comment, the side's visible area.
  - **The crop:**
    1. Take the target's rectangle in the view.
    2. Add 100 CSS px on each side.
    3. Clamp it to the view's visible area.
    4. Scale the image down to fit 1,200 × 900 px.
  - **The cost.** At most ⌈1,200 / 28⌉ × ⌈900 / 28⌉ = 1,419 visual tokens, by the vision docs' formula. Settings' row says: "Costs up to about 1,400 tokens for each screenshot an agent reads."
  - **Storage.** `screenshots/<UUID>.png` beside the state file, in Heres' Application Support folder. A screenshot is removed when:
    - its draft is deleted, or its editor cancelled;
    - its review is closed;
    - its window closes.

    The folder is removed at quit.
  - **Failure.** A screenshot that fails shows a notice, and the comment goes on without one.
- **Cards in a margin.**
  - **Rendered prose.**
    - When the prose view is at least 760 CSS px wide, comment cards and the editor sit in a 280 px margin beside the document. When it's narrower, they sit under their blocks, as now.
    - In the margin, cards stack by the rule under [Approach](#approach).
    - Notes stay under their blocks.
    - Cards that show at the top today stay there: file comments, notes, and Outdated or Changed since comments.
    - This works in the diff pane and in each section of the one scroll.
  - **Highlights.** A comment's quote is highlighted in its blocks, more strongly for the current comment. Clicking a highlight makes its card current.
  - **The Website view.**
    - The sides leave room for a 280 px margin while the window has a review, an editor is open, or pin mode is on.
    - The margin lists the comments on each side's page, in the side's order: page comments first, then by where their pin sits on the page, then the Changed since ones.
    - Each side's page shows a numbered pin for each comment found: on its element, or at the start of its quote. A draft's pin has no number.
    - Clicking a pin makes its card current. Making a card current scrolls its side to the pin.
  - **Cards.** A card shows its quote, its page for a page comment, and "Screenshot" when it has one.
- **Finding a comment again.** The prose and page rules are under [Approach](#approach).
  - A comment whose quote or element isn't found shows at the top with Changed since in plain words, or Outdated in git words.
  - A page comment shows in other views at the top of its file's diff or section, labelled with its page, and in the details pane when its file isn't listed.
  - Stepping to a page comment opens the Website view at its page and side.
- **Newer versions.**
  - A comment with a quote or an element also shows on later versions of its file: commits that descend from its own, and the working tree.
  - There it's found by its quote on the new side, or on the After page.
  - Its card says "From your review of …", naming its version, and Changed since when its passage isn't found.
  - The rule is under [Approach](#approach).
- **Agents.**
  - `heres review`, the prompt hook and the MCP review tools print the new fields.
  - The compact form, used when a review doesn't fit and when quoted lines are off, leaves out `diffLines` and `element.html`.
  - The `heres` skill gains a reference file, `rendered.md`, since `reviews.md` is at its 4,000-byte cap. It covers:
    - the fields;
    - finding the passage by the quote's words, with Markdown or HTML possibly between them;
    - `side`;
    - Undo this and Keep this;
    - reading the screenshot before fixing the comment.
  - The MCP review tools' descriptions and the server's instructions name the new fields.
- **Mock mode.**
  - `?mock=book` shows prose comments.
  - `?mock=website` shows the Website view's margin and comments, with the mock preview simulating pin mode, selections, pins and the served file.
  - The mock bridge answers `screenshot` with a fake path.
  - The website set records its changed pages' contents.
- **Docs:**
  - `docs/settings.md`: the Screenshots tool;
  - `docs/cli.md` and `docs/mcp.md`: the new fields;
  - `docs/claude-code.md`: a screenshot read may ask for permission;
  - `docs/development.md`: the website set's contents, and the mock preview's parameters;
  - README: comments on rendered text and pages;
  - `CLAUDE.md`: Architecture's Heres line, which gains screenshots and the preview's selections and pins. Approving this plan approves that edit.

## Out of scope

- The user replying on a card, and threads of several replies. A follow-up is a new comment.
- Comments on images (rectangles), tables, settings files, notebooks, Word documents, PDFs and slides. They come with their renderers.
- Text the software shows, and screenshots the user drops onto a comment: `software-views`.
- Copy as message, and a screenshot on the clipboard: `agents-outside-cli`.
- Screenshots as MCP image content, and thumbnails on cards.
- Sending a rendered selection with Send Selection (⌘↩), and `heres selection` reporting one.
- Agent notes on rendered text or pages. Notes stay under blocks in prose.
- Comments without a file, such as on a whole version.
- Pins on sites that need a server: `server-previews`.
- Line comments, those without a quote, on newer versions.
- Keys to step between pins.

## Approach

- **GitCore** gains the fields and their rules on `ReviewComment`, two screenshot requests and two preview requests.
- **The CLI.** Its compact form also leaves out `element.html`. No new command.
- **Pure modules**, each tested under node:
  - `prose-comments.js`: the selection rule, changes for Undo and Keep, side texts, finding a quote, placement in prose, and the margin's stacking;
  - `site-comments.js`: HTML start tags, the element's lines, comments from preview events, and the margin's order;
  - `comment-versions.js`: which comments from other places show on what's shown.

  `review.js` places page comments at the top and labels quotes.
- **Views.**
  - `prose-view.js` lays out the margin, the highlights and Undo/Keep.
  - `site-view.js` holds the margin and the Pin and Comment controls.
  - `review-view.js` shows the quote, the page, Screenshot, and "From your review of …".
- **The app.**
  - **Bridge.** It takes screenshots of the page's web view or a preview side, writes PNGs, and keeps a ledger of each window's files, so it deletes only what it wrote.
  - **SiteSchemeHandler** remembers the file it served for each main page. The `loaded` event names it.
  - **SitePreview** relays the script's new messages and sends it pin mode and pins.
- **The preview's script** reports selections, runs pin mode, draws pins in a closed shadow root on the document element, finds comments again, and reports pin clicks and Esc.
- **The page's `head`.** For each uncommitted comment, the page keeps `head`, the HEAD it was written on. `reviewParams` leaves it out, so agents and the state file never see it.

**Bridge contract:**

- `screenshot {view: "page" | "before" | "after", rect: {x, y, width, height}}` → `{path}`. The rectangle is the target's, in that view's viewport, in CSS px. The app adds the margin and clamps it. Errors: `screenshotFailed`, `windowClosed`.
- `discardScreenshots {paths: [string]}` → `{}`. It deletes only files this window wrote. Others are ignored.
- `previewPinMode {on}` → `{}`.
- `previewPins {side, pins: [{key, number | null, quote?, element?: {path, html}, current}], reveal?}` → `{}`. `reveal` is a key whose pin the side scrolls into view.
- The `preview` event gains `file` on `loaded`: the served file's repository path, or null.
- A new event, `previewMark`, carries `side` and one `kind`:
  - `selection {quote, rect, element}`, or `{quote: null}` once the selection is gone;
  - `pin {quote, rect, element}`;
  - `pins {pins: [{key, found, top}]}`;
  - `pinClicked {key}`;
  - `pinModeEnded {}`.

  Its `element` is `{tag, index, id, classes, path, html}`.
- The script's messages to the app take the same shapes, without `side`. The app adds it and checks each field's type and limit.

**The selection rule in prose.** This is a decision, implemented in `prose-comments.js`:

1. The view collects the selected characters of leaf blocks in document order. Folds, cards, marks and controls don't count. Each run records its item, and whether it's deleted text: a deletion in a changed block, or a removed block.
2. The side is `old` when every character is deleted text, else `new`.
3. The quote is that side's characters: `new` leaves out deleted text, and `old` keeps only deleted text. Whitespace runs become one space, and the quote is trimmed and cut as the field's limit says. An empty quote refuses: "Select text to comment on it."
4. The items holding the quote give `diffLines`: their rows of the whole-file hunk. `lines` runs from the first to the last of those rows' numbers on the side.
5. Over 400 lines refuses, as a line selection does.

**Finding a quote in prose.** This is a decision, implemented in `prose-comments.js`:

1. **A side's text.** The side's items in order, each item's text joined to the next by one space, whitespace runs as one space:
   - a changed item: its equal words, plus its inserted words on `new` or its deleted words on `old`;
   - an unchanged item: on both sides;
   - a removed item: on `old` only;
   - an added item: on `new` only.
2. **Near its lines.** A comment with `diffLines` has its lines located as now, in place or moved. Its quote is searched in the items holding those lines.
3. **Anywhere.** Otherwise, or when it isn't found there, the quote is searched in the whole side's text. The match whose first item is nearest the comment's first line wins, the earlier one on a tie.
4. **On another version**, the search covers the new side only, and the first match wins.
5. **Matching** is exact after the normalization. A quote cut with "…" matches by its text before the "…".
6. **Found:** the result is the ranges `{item, start, end}` to highlight. **Not found:** Changed since.

**The margin's stacking.** This is a decision, implemented in `prose-comments.js`:

1. **Each card's anchor:** the top of the first item holding its quote. A line comment's anchor is the top of the item it would sit under today.
2. **Order:** by anchor, then sent comments by number, then drafts in the order written, then the editor.
3. **Position:** each card's top is its anchor, or 8 px below the card above when they'd overlap.
4. **When it runs:** on every draw, resize and fold toggle.

**An element's lines.** This is a decision, implemented in `site-comments.js`:

1. **What the preview reports:** the element's tag name, its index among the document's elements with that tag, and its `id` and `class` attributes.
2. **The file's start tags.** The page reads `file` at the side's version with `content`, and lists its start tags in source order, each with its name (lowercase), attributes and line. It skips comments, the doctype, CDATA, and the contents of `script`, `style`, `textarea` and `title`.
3. **At its index.** The start tag at the element's index among tags of its name is the element's when its `id` and `class` equal the element's.
4. **Else, by attributes.** The element's tag is the one start tag of its name whose `id` and `class` equal the element's, when exactly one does. Else it has none, and the comment has no `lines`.
5. **The lines** run from the start tag's line to its end tag's line. The end tag is found by counting the name's start and end tags after it, else the start tag's last line is used. Void elements end with their start tag.
6. **A selected text's element** is the closest element holding the whole selection.

Elements a script created or moved usually find no tag. Their comments carry the quote and the element.

**Finding a comment on a page.** This is a decision, implemented in the preview's script:

1. **A page's text:** its text nodes in document order, without `script`, `style` and Heres' own overlay, whitespace runs as one space.
2. **A pin:**
   1. the element at `path` whose HTML, made as when it was pinned, equals `html`;
   2. else the first element with the same tag whose text equals the quote;
   3. else, not found.
3. **A selected text:** the quote's first occurrence in the text of the element at `path`, else in the whole page's text. Else, not found.
4. **When it runs:** after each load, after DOM changes (at most once each 500 ms), and on each `previewPins`.
5. **The report:** each comment, found or not, with its top in CSS px.

**Newer versions.** This is a decision, implemented in `comment-versions.js`:

1. **A comment's version:**
   - its commit;
   - for a range comment, its head commit, or the working tree;
   - for an uncommitted comment, the working tree on top of `head`.
2. **A shown place's version:** a commit compared with its first parent, a range's head, or the working tree.
3. **When it shows.** A comment on another place shows on the shown place when it has a quote or an element and its version is older:
   - a commit is older than a commit that descends from it, as the loaded history's parents tell;
   - a commit is older than the working tree when it is HEAD or one of HEAD's ancestors;
   - an uncommitted comment's working tree is older than a commit that descends from its `head`.
4. **Where.** It shows on the shown file whose path or old path is its file:
   - in prose, found on the new side;
   - in the Website view, on the After side, by its page's file.
5. **Its own place** shows it as now, and stepping goes there.

## Dependencies

None added. Swift 6.4.2 (tools 6.0, Swift 6 language mode), Node 24.9, macOS 14, and git ≥ 2.36 at runtime, unchanged. No new git command.

- **Snapshots.** `WKWebView.takeSnapshot(with:completionHandler:)` and `WKSnapshotConfiguration.rect` (macOS 10.13), and `afterScreenUpdates` (macOS 10.15). `rect` is in view coordinates. `snapshotWidth` is in points, so the PNG's pixel size is set when it's encoded.
- **Content worlds.** They share the DOM but not JavaScript globals. A listener the script adds on `window` in the capture phase at document start runs before the site's own `window` listeners, so pin mode can stop a click from reaching the site.
- **Claude Code** (code.claude.com/docs `tools-reference`, `permissions`, `hooks`, `mcp`):
  - Read shows PNGs to the model as images, resized to the model's limits.
  - In the default permission mode, a Read outside the working and added directories asks the user; auto mode doesn't.
  - Hook context is text only.
- **Image cost.** ⌈width / 28⌉ × ⌈height / 28⌉ visual tokens (platform.claude.com/docs `vision`).

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Where screenshots live | Application Support, removed at quit; Heres writes nothing in repositories (chosen) | Agents' reads asking too often: MCP image content in `agents-outside-cli` |
| Replies on cards | None; a follow-up is a new comment (chosen) | Users wanting conversations on one passage |
| Cards beside prose | A margin at 760 CSS px or wider, under blocks when narrower (chosen); notes stay under blocks | Notes in the margin too |
| Newer versions | Comments with a quote or an element, on descendants and the working tree (chosen) | Line comments following too |
| When agents read screenshots | Always, before fixing the comment: Product's comments are often about looks, and Settings shows the cost | A cheaper rule, such as only when the quote is missing |
| Undo this, Keep this | Fixed texts, one draft each, in both modes | Users wanting to add a note: open the editor prefilled |
| Quote and element limits | 1,000 for a quote, 500 for an element's path and HTML: under the hook's 9,000 characters with several comments | Agents missing passages because of cut quotes |
| Matching | Exact after normalizing whitespace; the nearest match in prose, the first on a page | Fuzzy matching after small edits |
| Pin mode | One pin per press of Pin, so the site works again right after | A pin mode that stays on |
| Margin width and threshold | 280 px margin, 760 CSS px threshold | Narrow windows hiding the margin too often |

## Risk and rollback

- **Blast radius:**
  - the review's comment model, the state file, and every agent-facing review output;
  - the prose view's layout, in the diff pane and the one scroll;
  - the Website view's layout, and the preview's script in every site page;
  - the bridge: four requests, `file` on `preview` events, and the `previewMark` event;
  - the catalog, `modes.json`'s defaults and Settings' costs.
- **Read-only guarantee:** unchanged. No git command is added. Element lines come from the existing `content` read.
- **New writes,** all in Heres' Application Support folder:
  - PNGs in `screenshots/`, deleted by the window that wrote them, and the folder at quit;
  - the state file's comments, carrying the new fields.

  `discardScreenshots` deletes only paths in the window's ledger, so no page input deletes another file.
- **What could break:**
  - **Engineering parity.** With the rendered views off, nothing changes. With them on, the margin replaces cards under blocks only at 760 CSS px or wider. Undo this and Keep this show only on hover.
  - **Sites in pin mode.** A capturing listener stops clicks. A site that listens on `document` in the capture phase still gets nothing, since `window` comes first. The overlay is one element on `<html>` in a closed shadow root. A site script that walks `<html>`'s children could see it. Step 6 tests that the overlay comes back when a site replaces the body.
  - **The agent's context.**
    - The new fields add up to about 2,100 characters a comment at their limits. The hook's forms keep the review within its 9,000 characters.
    - The skill's new reference and the MCP texts stay under their caps (`SkillTests`, `MCPToolsTests`).
    - A screenshot costs up to 1,419 tokens when the agent reads it.
  - **Permission prompts.** In Claude Code's default mode, reading a screenshot asks the user. `docs/claude-code.md` says so.
  - **Version skew.** `Review` decoding rejects unknown keys. An older `heres` reading a state file written by a newer app fails on the new fields. The CLI ships inside the app, so only an old command linked by hand is affected.
  - **Performance.**
    - Finding quotes runs per drawn prose file.
    - The page's script searches after DOM changes, at most once each 500 ms.
    - Newer versions check ancestry in the loaded history only.
- **Stored data.**
  - `modes.json` gains `screenshots`, which older versions keep and ignore.
  - No preferences are added.
- **Rollback:**
  - Revert the steps' commits on `modes`, or don't merge `modes`.
  - A reverted app leaves no screenshots after its next quit.
  - A stored choice of the tool is ignored by a version without it.

## Step index

Expected size: about 6,500 lines including tests. A large plan:

- the model for agents;
- the screenshot request;
- prose comments, as a model then its view;
- website comments, as a model, then the live pages, then the view;
- newer versions.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Rendered comments for agents: the fields on `ReviewComment` with their rules and coded form; the compact form without `element.html`; the MCP texts; the skill's `rendered.md`; `docs/cli.md`, `docs/mcp.md` | — | `swift test` (validation and rejections, round trips and older files, printed and compact forms, the hook within its budget, the skill's and MCP texts' caps) |
| 2 | Screenshots in the app: the Screenshots tool, off in both modes, with its cost; `screenshot` and `discardScreenshots`; the crop, the PNG at the size cap, the window's ledger, removal at close and quit; the mock bridge's replies; Settings' row; `docs/settings.md` | — | `swift test` (the catalog, decoding and refusals, the crop and pixel size, the ledger); `swift run make-fixtures`; `node --test`; mock-mode review of `settings.html?mock` |
| 3 | The prose comments model: `prose-comments.js` (selection rule, changes, side texts, finding quotes, placement, stacking); `review.js`' page comments and labels | 1 | `node --test` (each rule on small cases and on the `book` set's patches) |
| 4 | Comments on rendered prose: the margin, highlights, selection to comment, Undo this and Keep this, screenshots of the page, cards' quote and Screenshot, the one scroll's sections; Product's Screenshots default; README | 2, 3 | `node --test`; `swift test` (Product's default); `swift run make-fixtures`; mock-mode review of `?mock=book&mode=product` and `?mock=book&on=renderedMarkdown,readingView` at both widths; launch, asked first: a screenshot written and discarded |
| 5 | The website comments model: `site-comments.js` (start tags, an element's lines, comments from preview events, the margin's order); the website set's page contents; `docs/development.md` | 1 | `node --test` (the matcher on the website set's pages, script-made elements, void and nested tags, comments' fields); `swift run make-fixtures` (only `website.json` changes) |
| 6 | Pins and selections in the live pages: the script's selections, pin mode, pins overlay, finding again and pin clicks; `PreviewMessage`'s kinds and limits; `SitePreview`'s commands and relays; the served file in `loaded`; `previewPinMode` and `previewPins` | 2 | `swift test` (messages' parsing and refusals, the served file, the requests' decoding); `node --test` (the script in its stub: selection reports, pin mode's capture and Esc, finding again, the overlay restored); `scripts/build.sh debug` |
| 7 | The Website view's comments: the margin, Pin and Comment, the editor, side screenshots, page comments in other views, stepping to a page comment; the mock preview's pin mode, selection and pins; README, `docs/development.md`, `docs/claude-code.md`, `CLAUDE.md` | 4, 5, 6 | `node --test`; mock-mode review of `?mock=website&mode=product` with a pin, a selection, a page comment and Changed since; launch, asked first, on a scratch copy of the website repo |
| 8 | Newer versions: `comment-versions.js`, `head` on uncommitted comments, "From your review of …" in prose and on the After page | 4, 7 | `node --test` (the ancestry rule, the working tree, renames, unloaded history); mock-mode review of `?mock=book&mode=product` with a comment on an older version, and of `?mock=website&mode=product` |
