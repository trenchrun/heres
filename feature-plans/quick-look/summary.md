# Quick Look: plan summary

## Goal

Files that Heres has no view for, such as Pages documents, Photoshop artwork, videos and fonts, show what changed instead of only their sizes.

- **Pictures in the scroll.** macOS draws a picture of each version, and the two compare side by side or blended, as images do.
- **Both versions in full.** A Quick Look button in the file's header opens a window with the two versions side by side in macOS's own Quick Look views. There, documents page, and video and sound play. Word documents, PowerPoint decks and Excel workbooks get the button too, since their views don't show how a page or slide looks.

This is step 11, `quick-look`, the last of [the roadmap's Modes](../../docs/modes-roadmap.md#order). It settles the roadmap's open question: native views can't scroll or clip with the web page, or sit under its menus, so the scroll takes pictures and the native views get their own window.

It builds on:

- [`rendered-changes`](../rendered-changes/summary.md): file kinds, the chooser, Image compare, the one scroll and summaries;
- [`document-renderers`](../document-renderers/summary.md): a macOS-only target that answers bridge requests for the app and for `make-fixtures`;
- [`modes`](../modes/summary.md): the tool catalog and `modes.json`.

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **The tool.** Quick Look (`quickLook`), a switch in File views after Translations view. It's off in Engineering mode and on in Product mode.
- **The files,** by extension, ignoring case:

  | Kind | Extensions | Summary group |
  |---|---|---|
  | `richText` | `rtf` | documents |
  | `document` | `doc`, `odt`, `pages` | documents |
  | `deck` | `ppt`, `pps`, `odp`, `key` | presentations |
  | `sheet` | `xls`, `ods`, `numbers` | tables |
  | `artwork` | `psd`, `psb`, `ai`, `sketch`, `afdesign`, `afphoto`, `afpub`, `exr`, `hdr`, `tga`, `jp2`, `icns`, `dng`, `cr2`, `cr3`, `nef`, `arw`, `raf`, `orf`, `rw2` | images |
  | `video` | `mov`, `mp4`, `m4v` | videos, new |
  | `sound` | `mp3`, `m4a`, `aac`, `wav`, `aif`, `aiff`, `caf`, `flac` | sounds, new |
  | `model` | `usdz`, `usdc`, `usd`, `obj`, `stl`, `ply`, `blend` | other files |
  | `font` | `ttf`, `otf`, `ttc` | other files |

  - `richText` and `model` files offer the view whether git reads them as text or binary. The others offer it only when git reads them as binary, so a `.key` holding a private key as text keeps its line diff.
  - Submodules, Git LFS pointers and nested repositories don't offer it.
- **The chooser:** Info or Details, and Preview. For a file git reads as text, Diff or Lines, and Preview.
- **The Preview view:**
  - A changed file shows Before and After as Image compare does, in the window's image layout. An added or removed file shows alone. Each caption is the file's size.
  - For documents, decks and sheets, a line says the picture shows only the first page.
  - When both pictures are identical, a line says so, and that the change doesn't show in them.
  - Sound has no picture: its sizes show, with a line pointing to the Quick Look button.
- **Fallbacks** show the file's sizes, or the line diff of a file git reads as text, with a line saying why:
  - macOS has no picture of a version, such as a Sketch file without Sketch installed;
  - drawing one took over 20 seconds;
  - a version is over 100 MiB, or isn't a regular file.
- **The Quick Look button** shows in the file's header while the tool is on, in the diff pane and in the one scroll:
  - for every kind above, and for Word documents, PowerPoint decks and Excel workbooks;
  - whichever view the chooser has on.
- **The window:**
  - Before and After side by side, each with its label and size, with a divider that moves. An added or removed file has one pane.
  - It's named after the file. Esc and ⌘W close it, and it closes with its worktree's page.
  - Video and sound wait for Play.
  - It shows the versions as they were when it opened. Pressing the button again for the same file replaces what its window shows.
- **Comments** on these files take the whole file, from the header's Comment, as today.
- **Mock mode:** a new fixture set, `media`, shown with `?mock=media`. The button only records what it would open.
- **Docs:** `docs/settings.md`, `docs/development.md`, `docs/modes-roadmap.md`, README and `CLAUDE.md`. Approving this plan approves these `CLAUDE.md` edits:
  - Architecture: the GitCore and Heres lines, and a new line for the `FilePreviews` target;
  - "Parsing lives in JS" gains the pictures macOS draws as an exception.

## Out of scope

- Types outside the list. Adding one is a line in `file-kinds.js`.
- Link files and saved web pages (`webloc`, `url`, `webarchive`, `html`), which name content on the web.
- Pictures for sound: macOS draws the same music note for every file.
- Pictures of pages after the first, and marking what differs between two pictures.
- Word-level changes in RTF, old Word and OpenDocument files.
- Git LFS files' contents, and iWork documents saved as folders.
- Comments on part of a preview, and screenshots of the window.
- Opening a version in another app, and keyboard shortcuts for the button.
- The Quick Look button on images, PDFs, notebooks and other files whose views already show them as they look.

## Approach

- **GitCore** writes a file's bytes at a commit, or a copy of the working file, to a path outside the repository. The bytes don't pass through memory or the page, so the limit is 100 MiB instead of `content`'s 10 MiB.
- **`FilePreviews`,** a new macOS-only target like `PDFPages`:
  - keeps the temporary copies;
  - draws a copy's picture with QuickLookThumbnailing;
  - answers the `filePreview` request for the app and `make-fixtures`.
- **The app** answers `openQuickLook` with a window of one or two `QLPreviewView`s.
- **The page:**
  - `file-kinds.js`: the kinds, the chooser, and which files get the button;
  - `quick-look.js`, new and pure: reads the replies and decides what the view shows;
  - the drawing is Image compare's, with its captions.

### Drawing a picture

A decision, implemented in `FilePreviews`:

1. Copy the version to a new folder of its own, under the file's own name, since macOS goes by the extension.
2. Ask for a thumbnail within 1600 × 1600 pixels, and never accept an icon in its place.
3. After 20 seconds, cancel and reply that it took too long.
4. Encode it as a PNG. The same bytes give the same picture on one Mac, so equal PNGs mean the versions look the same.
5. Delete the copy, whatever the outcome.

### Temporary copies

- They go in `heres-previews-<process id>` in the user's temporary folder, each in its own subfolder.
- A picture's copy is deleted once drawn, and a window's copies when it closes. Quitting deletes the whole folder.
- After a crash, they stay until macOS clears its temporary folder.

### Bridge contract

| Request | Params | Reply |
|---|---|---|
| `filePreview` | `{hash?, path}`, without `hash` for the working file | `{state, …}`, with `working` for the working file, as `pdf` gives it |
| `openQuickLook` | `{old, new}`, each `{hash?, path}` or null | `{}` once the window shows |

- `state` is `drawn` with `png`, `width`, `height` and `size`; `noPicture`, `tookTooLong` or `tooLarge` with `size`; or `absent` or `notRegular`.
- `openQuickLook` fails with `previewUnavailable` and a message when a side is absent, too large or not a regular file.

## Dependencies

None added. Swift 6.4.4 (tools 6.0, Swift 6 language mode), Node 24.9, macOS 14 at runtime, and git ≥ 2.36, unchanged. No new git command: `cat-file blob` writes to a file, as Save a copy's does.

- **Apple frameworks,** all in macOS 14: QuickLookThumbnailing (pictures), Quartz's QuickLookUI (`QLPreviewView`), and ImageIO (PNGs).
- **Checked on macOS 27.2,** in scratch programs:
  - **Pictures** took 0.03 to 2.3 seconds from a command-line program, and drew the same bytes when repeated. They worked for `rtf`, `doc`, `odt`, `xls`, `psd`, `ai`, `exr`, `tga`, `jp2`, `icns`, `mp4`, `usdz`, `obj`, `stl`, `ply`, `ttf` and `ttc`.
  - **iWork files** gave a picture only when they held a stored preview image. Apple's own templates, which have none, gave none.
  - **Unsupported files,** such as a zip or a damaged Photoshop file, failed within 0.1 seconds.
  - **Native views** showed a Pages newsletter with page buttons and a Keynote slide without a stored preview. A Numbers template showed only its icon.
  - **The network.** An HTML page, a web archive, an SVG and a link file naming a local server made no request to it, from pictures or native views.
  - **Swift 6.** Both frameworks compile for macOS 14 without warnings or unsafe annotations, and the time limit cancels a drawing.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| How Quick Look fits the scroll | Pictures in the scroll, and a window with both versions (chosen) | — |
| Which files | A fixed list (chosen) | Users naming types it lacks |
| Office files | They get the button and keep their views (chosen) | — |
| Size limit | 100 MiB a version, the largest file GitHub takes | Repositories with longer videos |
| Types that need an app | Listed, such as `sketch` and `blend`. Without the app, a line says macOS has no picture | Those lines annoying more people than the pictures help |
| Several files at once | One window per file | — |
| Picture size | 1600 pixels: sharp at half a window's width on a Retina screen | Blend looking soft on large screens |

## Risk and rollback

- **Blast radius:**
  - headers of files with the listed extensions, which gain a chooser in both modes;
  - Word, PowerPoint and Excel headers, which gain a button while the tool is on;
  - Product mode's one scroll, where these files show pictures instead of sizes;
  - the summary line, which now names these files by group;
  - the catalog, Settings and `modes.json`;
  - the bridge, with two requests, and the package, with a new target.
- **Read-only guarantee:** unchanged. Reads use `ls-tree` and `cat-file blob` with transports disallowed, and the working file is copied, never opened in place. Copies are written only to the temporary folder.
- **What could break:**
  - **Results vary by Mac.** They depend on the macOS version and installed apps. macOS 14 wasn't tested, only compiled for.
  - **Untrusted files.** macOS draws pictures in its own processes. The native views load some content, such as RTF text, inside Heres, only when the user presses the button.
  - **RTF and text 3D models** show as pictures instead of lines in Product mode. The chooser brings the lines back.
  - **Disk use.** Each picture copies up to 100 MiB for as long as it draws. On APFS, a working file's copy on the same volume takes no space.
  - **Re-recorded fixtures.** Pictures recorded on another macOS version differ, so `media.json` changes with them. No test depends on their bytes.
- **Not covered by tests:** the drawing itself and the window, which depend on macOS services. The launch in step 5 checks both.
- **Stored data.** `modes.json` can hold `quickLook`, which older versions keep and ignore. No preference is added; the view follows `imageLayout`.
- **Rollback:** revert the steps' commits on `modes`. A stored `quickLook` choice then has no effect.

## Step index

Expected size: about 2,500 lines including tests and without fixtures, a medium plan.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Pictures in the app: `GitClient.copyFile`, the `FilePreviews` target, the `filePreview` request, the temporary folder; `CLAUDE.md` | — | `swift test` (copies at a commit and of the working file, limits, refusals, decoding, every reply state with a stand-in for macOS, copies deleted); `scripts/build.sh debug` |
| 2 | The `media` fixture set, recorded with its pictures; `docs/development.md` | 1 | `swift run make-fixtures` (earlier sets unchanged, the same `media.json` twice, under 500 KB); `node --test`; mock-mode review of `?mock=media` |
| 3 | The tool, kinds and summaries, with the tool off in both modes; `docs/settings.md` | 2 | `swift test` (catalog); `node --test` (kinds, no chooser yet, summary phrases in both vocabularies); mock-mode review of `settings.html?mock` and `?mock=media&mode=product` |
| 4 | The Preview view: `quick-look.js`, its lines and fallbacks, the chooser; Product's default; README | 2, 3 | `node --test` (reply reading, each state, the chooser); `swift test` (defaults); mock-mode review of `?mock=media&mode=product` in both image layouts, and `?mock=media&on=quickLook` |
| 5 | The Quick Look button and window, with sound and Office files; the roadmap, `CLAUDE.md` | 1, 4 | `swift test` (decoding); `node --test` (which files get the button); `scripts/build.sh debug`; mock-mode review of `?mock=media&mode=product` and `?mock=office&mode=product`; a launch, asked first, on a scratch repository |
