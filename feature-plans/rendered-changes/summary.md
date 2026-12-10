# Rendered changes — plan summary

## Goal

Each changed file can show its changes as its kind of file reads best. Markdown shows as a formatted document, plain text in a reading layout, both with their changes marked inline like tracked changes. Images and SVGs show side by side or blended with a slider. A file's header offers its view in place, and the choice sticks for that kind of file in the window's mode. Product mode's Changes become one scroll of every changed file, each shown by its view, under a summary of what changed. Engineering mode keeps the file list and the line diff, and can turn on any of it.

This is step 2.3, `rendered-changes`, of [the roadmap's Modes](../../docs/modes-roadmap.md#order). It extends [`modes`](../modes/summary.md) (the catalog, `modes.json`, `tools.js`) and [`timeline`](../timeline/summary.md) (the words vocabularies, the timeline card, Product's defaults).

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **Six new tools.** They join the catalog. Product's defaults become:

  | Region | Kind | Tools (new in bold) | Engineering | Product |
  |---|---|---|---|---|
  | Changes | choice | Files and line diff `lineDiff`, **What changed `whatChanged`** | Files and line diff | What changed |
  | **File views** `fileViews` | switches | **Rendered Markdown `renderedMarkdown`**, **Reading view `readingView`**, **Image compare `imageCompare`**, **SVG compare `svgCompare`** | all off | all on |

  - File views is a new region, listed after Changes in Settings.
  - Its switches apply wherever a file's changes show: the diff pane and the one scroll.
  - As in `timeline`, each step that brings a tool's view also switches Product's default to it. Values someone set stay theirs.
- **File kinds.** A file's kind comes from its path's extension, ignoring case: the new path, or the old path of a deleted file.

  | Kind | Extensions | Its view | The other option |
  |---|---|---|---|
  | Markdown | `md`, `markdown`, `mdown`, `mkd`, `mkdn` | Rendered Markdown | the line diff |
  | Text | `txt`, `text` | Reading view | the line diff |
  | Image | `png`, `jpg`, `jpeg`, `gif`, `webp`, `bmp`, `ico`, `tif`, `tiff`, `avif`, `heic`, `heif` | Image compare | the binary file's sizes, as today |
  | SVG | `svg` | SVG compare | the line diff |
  | Other | anything else | none | — |

- **Offered in place.** A file of a kind with a view shows a two-option chooser in its header, in the diff pane and in the one scroll, whichever mode the window is in.
  - Choosing sets that view's switch in the repository's mode, so every file of that kind shows that way in every window in that mode.
  - The chooser is hidden for submodules, Git LFS pointers, nested repositories, and a Markdown or text file git reads as binary.
- **Rendered Markdown and Reading view.** The whole document, with changes inline: deleted words struck through, inserted words marked, removed and added blocks marked as wholes.
  - **Folding.** Unchanged stretches more than two blocks from a change fold into "12 unchanged paragraphs", which opens with a click. A fold opens by itself when it holds a note, a comment or a target.
  - **Added and deleted files.** An added file shows as a plain document, and a deleted one is marked removed as a whole. The header already says which.
  - **Markdown subset.** Headings, paragraphs, emphasis, strong, strikethrough, code spans, links, images, block quotes, nested lists, task lists, fenced and indented code, thematic breaks, GitHub tables and front matter.
    - Inline HTML and HTML blocks show as text. Footnotes, math and diagrams show as their source.
    - Links show their address on hover and don't navigate.
    - Images at relative or root paths load from the same version: the old version for removed blocks, else the new one. Images from the web aren't loaded: a placeholder shows their alt text and host.
  - **Plain text.** Paragraphs are runs of non-blank lines, and they keep their line breaks.
  - A block whose words are the same but whose formatting changed carries a "Formatting changed" mark.
  - **Notes, comments and targets with lines** go under the block that holds their last line, as they go under rows in the line diff. A `--lines` target highlights the blocks holding its lines. File-level notes and comments stay at the top.
  - **New comments.** Comment in the header adds a comment on the file. Comments on rendered text come in `rendered-comments`; for line comments the user picks the line diff.
  - **Size.** A document renders when its whole-file patch is at most 1 MiB. A longer one shows its line diff, with a line saying it's too long to render.
- **Image compare and SVG compare.**
  - An added or deleted image shows alone, with its dimensions and size.
  - A changed image shows its two versions side by side, or blended, with a slider from the old to the new. A two-option control switches between them, and the choice is a global preference, `imageLayout`.
  - Transparent pixels show over a checkerboard, and images scale down to fit the width.
  - A side over 10 MiB, or one the web view can't decode, shows today's sizes with a line saying why.
  - SVGs draw as images, never inline in the page.
- **What changed** (`whatChanged`): one scroll of every changed file of what's selected: a version against its parent, the uncommitted changes, or a range.
  - **Layout.** The files pane leaves the layout. The one scroll takes the diff pane's place, and the details pane, when shown, takes the files pane's place. With Timeline card, the history and the one scroll sit side by side at full height.
  - **Sections.** One section per file, in the files pane's order, each with a sticky header: the path, the status, the chooser, Comment, and the layout toggle on a line diff. The body uses the file's view, or else the line diff.
    - The first 300 sections show, then "Show N more files".
    - A section loads when it comes within a screen of the visible area, at most four at once, and keeps its content until what's selected changes.
  - **Line diffs** in sections work as in the diff pane: line selection, comments on lines and files, notes, targets, the large-diff and other states, the unified and side-by-side layouts.
  - **The working tree.** In the uncommitted changes and in ranges ending at the working tree, sections reload when their file's patch changes, and sections come and go with files, keeping the scroll position.
  - **The reported file**, for Send Selection, `heres selection` and comments: the section last clicked, or the one a target, note or comment brought into view. There is none when a new version is shown.
  - **Errors.** A failed or not-yet-downloaded comparison shows the files pane's states in the scroll's place.
  - View ▸ Toggle Side-by-Side Diff works with either Changes tool.
- **Summaries.** One line, by kind of file, such as "chapter-4 and 2 other documents changed, cover replaced and 3 other files changed". It's built from the changes already loaded and shows in two places:
  - the top of the one scroll;
  - the selected timeline card.
- **Reads.**
  - **A file's content at a version or in the working tree**, for images, from GitCore: `ls-tree` for the entry, then `cat-file blob` for its bytes, or the working file read without following symlinks. Up to 10 MiB, sent to the page as base64.
  - **Whole-file patches**: the existing diff requests can ask for the whole file as context.
- **Mock mode.** A third scripted fixture set, `book`: a writer's short book like the roadmap's writer.
  - **Files:** Markdown chapters edited by Claude and by the user, notes in plain text, a cover image replaced at a new size, an SVG map that changes, a removed image, a renamed chapter, a code file and a font.
  - **Uncommitted:** changes, and a new image.
  - **Notes:** a note set on its lines, `book-notes.json`.
  - The scripted and website sets also record the new reads for their Markdown, text and image files, so they show by their views in Product mode.
- **Docs:**
  - `docs/settings.md`: the tools, as each step lands.
  - `docs/development.md`: the `book` fixture set.
  - README: Product mode's What changed and the file views.
  - `CLAUDE.md`: GitCore's Architecture line, which gains the content read. Approving this plan approves that edit.

## Out of scope

- Comments on rendered text, element pins and screenshots: `rendered-comments`.
- Website previews: `site-previews`.
- Tables, settings files and notebooks (`data-renderers`), and Word documents, PDFs and slides (`document-renderers`).
- Code's explanation and collapsed line diff: `software-views`.
- Summaries on every timeline card, and counts of changed paragraphs in summaries.
- Opening links, and loading images from the web.
- Keys to move between the one scroll's sections.
- Comparing Git LFS images: they keep the LFS state.
- Rendering HTML inside Markdown, footnotes, math and diagrams.
- Other prose formats, such as `.rst` and `.adoc`, and files without an extension.
- Plain words in Settings, as in `timeline`.

## Approach

- **GitCore** gains the six tools, Product's defaults as each view lands, the `content` request and whole-file context on the diff requests. Content goes to the page as bytes, without parsing beyond what picks the second command, as the `blobs` request already does.
- **The window page** sets a switch with a new request, `setTool { tool, on }`, which replaces `turnOnTool { tool }`. Offers send `on: true`.
- **Pure modules**, each tested under node:
  - `file-kinds.js`: kinds and the chooser's options;
  - `markdown-document.js`: Markdown documents with each block's source lines, sharing `markdown.js`'s inline parser, whose notes subset doesn't change;
  - `prose-diff.js`: the merged blocks, inline changes, folds and placements;
  - `image-compare.js`: the image's sides, its content reply and its states;
  - `changes-scroll.js`: sections, loading and the reported file;
  - `changes-summary.js`: the summary line.
- **Views:**
  - `prose-view.js` and `image-view.js` render a file's body.
  - The diff view gains the chooser and hosts a body from either view. It can also be embedded: sized to its content under a sticky header, so the one scroll, `changes-scroll-view.js`, hosts one per loaded section.
- **Placement reuses the line diff's.** A rendered file loads the whole-file patch, so `placeNotes`, `placeComments` and line targets place entries on its rows as they do today. The prose model maps each row to the block that shows it.
- **The prose diff.** This is the decision; `prose-diff.js` implements it:
  1. The whole-file patch has no hunk (both sides empty), or one hunk starting at line 1 of each non-empty side. Otherwise the file shows its line diff.
  2. The old side is the context and removed lines, the new side the context and added lines, each with its line numbers. A trailing `\r` is dropped.
  3. Each side parses into leaf blocks with their line ranges: Markdown's headings, paragraphs, list items, table rows, code blocks, rules and front matter, or plain text's paragraphs. Leaf blocks carry their containers: quotes, lists and tables.
  4. An old block and a new block are linked when they share a context line. Linked blocks form groups, ordered by their first line's place in the patch.
  5. A group of one old and one new block is unchanged when their lines are equal, else a changed pair. A larger group pairs its old and new blocks in order, and the rest are removed or added.
  6. Between two groups, the removed-only and the added-only blocks pair in order when their types match and their words are at least 40% alike, as the word diff measures. The rest are removed or added.
  7. A changed pair's inline changes come from the word diff of the two blocks' text. Markdown text has its soft breaks as spaces, and whitespace-only changes aren't marked. Table rows with the same cell count compare cell by cell, else show as removed and added. Blocks over 20,000 characters show as removed and added.
  8. The sequence keeps the patch's order: groups in order, pairs, then removed, then added blocks.
  9. Folds: in each run of unchanged blocks, the blocks more than two from a change fold, when that hides at least four.

## Dependencies

None added. Swift 6.4.2 (tools 6.0, Swift 6 language mode), Node 24, macOS 14 and git ≥ 2.36 at runtime, unchanged.

- `ls-tree --format` needs git 2.36, Heres' minimum. It prints nothing for a path the commit doesn't have (checked on git 2.54).
- `-U1000000` gives one hunk holding the whole file for a file under a million lines. At `-U2147483648` git's line numbers overflow (checked on git 2.54).
- Base64 is decoded with what WebKit on macOS 14 has, such as `atob` or a `data:` URL, not `Uint8Array.fromBase64`.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Engineering's defaults | All six off: Engineering mode stays today's Heres, and each file offers its view in place | — |
| Images from the web in Markdown | Not loaded; a placeholder shows the alt text and host. Viewing history shouldn't contact third parties | A per-repository choice to load them |
| Links in Markdown | Address on hover, no navigation. The window has no navigation policy, so a link would replace Heres' page | Opening them in the default browser through a bridge request |
| Which files are plain text | `.txt` and `.text` | Other prose formats or extensionless files such as `README` |
| Git LFS images | The LFS state, as today | Reading the object from `.git/lfs/objects` |
| Formatting-only changes | A "Formatting changed" mark on the block | Showing the old and new formatting |
| Many changed files | The first 300 sections, then "Show N more files" | — |
| Size limits | Images up to 10 MiB a side; documents whose whole-file patch is at most 1 MiB | — |
| Summaries | Only at the top of the one scroll and on the selected card, by kind of file | Summaries on every card, or paragraph counts |

## Risk and rollback

- **Blast radius:**
  - the diff pane's header and body;
  - the panes' layout while What changed is chosen;
  - the diff requests;
  - a new read;
  - Settings' tools;
  - the `modes.json` defaults;
  - a new global preference.
- **Read-only guarantee:**
  - Two read commands are added: `ls-tree` (a new allowed subcommand) and `cat-file blob`.
  - The working file is read without following symlinks, as the uncommitted diffs read it.
  - Nothing writes, takes a lock or contacts a remote.
- **What could break:**
  - **Engineering parity.** The chooser now appears in the header of Markdown, text, image and SVG files. Nothing else changes while the new tools are off. The diff view's embedding must leave the diff pane as step 5 left it, which step 6 reviews in `?mock`.
  - **Safety in the page.**
    - Markdown never reaches `innerHTML`.
    - Links carry no `href`.
    - SVGs only ever load in `<img>`, where scripts don't run.
    - The page makes no network requests.
  - **Performance.** These are bounded by the size limits, folding, lazy sections and the section cap. Step 3 times the prose model on a 1 MiB document.
  - **Stored data.** `modes.json` gains keys for the new tools, which older versions keep and ignore, as `modes` specified. `prefs.global.imageLayout` is new, and an unknown value reads as side by side.
  - **The parallel `agent-commits` plan** also adds tools to the catalog. Whichever lands second resolves the catalog, `tools.js`, `modes-model.js` and their tests, then reruns `swift run make-fixtures`.
- **Rollback:**
  - Revert the steps' commits on `modes`, or don't merge `modes`.
  - Stored choices of the new tools are kept and ignored by a version without them, and Reset to Defaults clears them.

## Step index

Expected size: about 5,500 lines including tests. A large plan: one step for the reads and the fixture set, one for the catalog, three for the views, two for the one scroll and one for summaries.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | GitCore's reads: `content`, whole-file patches, recorded in every fixture set; the `book` fixture set and its note set; `docs/development.md`, `CLAUDE.md` | — | `swift test` (the commands among the reads; bytes read exactly, a missing path, a tree, a symlink, over the limit, the working file through a symlink; one hunk holding the whole file; the requests' decoding and refusals); `swift run make-fixtures` (earlier entries unchanged); `node --test`; mock-mode review of `?mock=book` |
| 2 | The catalog: What changed and File views, off in both modes; `setTool` in place of `turnOnTool`; Settings' rows; mock mode's `setTool` | — | `swift test` (ids, kinds, defaults unchanged, the new region's switches, `setTool`'s decoding, refusals and writes); `node --test` (the rows and names; offers sending `setTool`); `swift run make-fixtures`; mock-mode review of `settings.html?mock` |
| 3 | The prose model: `file-kinds.js`, `markdown-document.js`, `prose-diff.js` | 1 | `node --test` (each kind and option; each Markdown block and its lines; each prose-diff rule on small cases and on the `book` set's patches; placements; folds; the 1 MiB timing; notes' Markdown unchanged) |
| 4 | Rendered Markdown and Reading view in the diff pane: `prose-view.js`, the chooser, loading the whole-file patch, placements and targets; Product's two defaults | 2, 3 | `node --test`; `swift test` (Product's defaults); `swift run make-fixtures`; mock-mode review of `?mock=book&on=renderedMarkdown,readingView`, `?mock=book&mode=product`, `?mock=book&mode=product&notes`, a `--lines` target, and the scripted set in both modes |
| 5 | Image compare and SVG compare in the diff pane, and images in rendered Markdown: `image-compare.js`, `image-view.js`, `imageLayout`; Product's two defaults | 1, 4 | `node --test` (sides, the content reply, states, MIME types, the preference); `swift test`; `swift run make-fixtures`; mock-mode review of the `book` set's images in both modes |
| 6 | The one scroll: `changes-scroll.js`, `changes-scroll-view.js`, the embedded diff view, the layouts, lazy sections with notes and comments shown, the working tree's reloads, file targets, the menu item for both Changes tools | 4, 5 | `node --test` (sections, order, cap, loading window, reload keys; the tools' controls); `swift test` (the menu item's tools); `scripts/build.sh debug`; mock-mode review of `?mock` against step 5's diff pane, `?mock=book&on=whatChanged`, `?mock=book&mode=product&on=whatChanged` and `?notDownloaded` |
| 7 | The one scroll's interactions: line selection and the reported file, comments, line targets, context menus; Product's What changed default; README | 6 | `node --test` (the reported file's rule; comment and target routing); `swift test` (Product's default); `swift run make-fixtures`; mock-mode review of `?mock=book&mode=product` with `?on=selection`, `?notes` and `?navigate=…&file=…&lines=…` |
| 8 | Summaries: `changes-summary.js`, the one scroll's top line and the selected card's | 6 | `node --test` (each group's phrasing in both vocabularies); mock-mode review of `?mock=book&mode=product` and `?mock=website&mode=product` |
