# Website previews: plan summary

## Goal

A static website's pages show as they looked before and after what's selected: a version, the uncommitted changes or a range. Heres serves each version's files itself, without a server, port or Node. A Website view takes the changes area's place and shows Before and After side by side or one at a time, at a desktop or a phone width. The two sides follow each other's navigation and scrolling. The view opens the pages that changed and the pages that use a changed file. Each side is its own web view with no bridge, its own process and non-persistent storage, so a site's scripts can't reach Heres or slow its window.

This is step 2.4, `site-previews`, of [the roadmap's Modes](../../docs/modes-roadmap.md#order). It builds on [`modes`](../modes/summary.md) (the catalog, `modes.json`, `tools.js`), [`timeline`](../timeline/summary.md) (the words vocabularies) and [`rendered-changes`](../rendered-changes/summary.md) (the File views region, the one scroll, `ls-tree --format`).

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **The tool.** Website preview, `sitePreview`, joins the File views switches after SVG compare. It's off in Engineering mode and on in Product mode once the live preview works (step 5).
- **The site's folder.**
  - The site is the folder holding `index.html` in the version shown on the After side. Heres checks the top level, then `docs`, `public` and `site`.
  - Each repository can choose its folder: one of those found, or any folder through Other Folder…. Automatic brings back detection.
  - With no `index.html` found, the view says so and offers the folder menu.
- **Serving** (GitCore, read-only). Each version is served at its own origin, `heres-site://<version>.r<folder>`:
  - `<version>` is a commit's full hash, or `w<generation>` for the working tree;
  - `<folder>` is the site folder's path as lowercase hex of its UTF-8 bytes, empty for the top level.

  Addresses resolve as on GitHub Pages:
  1. The URL's path is percent-decoded, and its query and fragment are ignored. A path holding a `.` or `..` segment, NUL, or an empty segment other than a trailing slash isn't found.
  2. `/`, or a path ending in `/`, serves that folder's `index.html`.
  3. Otherwise Heres serves the path as a file, else `<path>.html`. Else, when `<path>/index.html` exists, it answers with a page that redirects to `<path>/`.
  4. Only regular files are served: modes 100644 and 100755 at a commit, and regular files reached without symlinks in the working tree.
  5. A path that isn't found serves the folder's `404.html` with status 404, else Heres' own page saying the address isn't in this version.
  6. Files over 16 MiB answer 413. Methods other than GET and HEAD answer 405.
- **Sides.**

  | What's shown | Before | After |
  |---|---|---|
  | A version | its parent, as compared | the version |
  | The uncommitted changes | HEAD, or the base they're compared with | the working tree |
  | A range | its base | its head, or the working tree |

  With no Before side (a first version, or an unborn HEAD), After shows alone with "No earlier version". Both sides load the same address.
- **Pages opened.** A picker lists the pages the selection affects:
  - pages that changed: Changed, New or Removed;
  - pages that use a changed file: they name a changed stylesheet, script, image, font or other non-page file, directly or through a stylesheet or script that names it.

  The view opens the first page listed. With none, it keeps the address shown, else the repository's last page viewed, else `/`. A new selection opens its first listed page.
- **The Website view.**
  - **Opening it:**
    - a Website toggle in the toolbar while the tool is on;
    - View ▸ Toggle Website Preview (⌥⌘P);
    - a line at the top of the one scroll naming the affected pages, with Preview;
    - Preview in an HTML file's header, in either mode, which opens that page. It turns the tool on when it's off, as choosers do.
  - **Where it shows:** in place of the files and diff panes, or of the one scroll. The history and the details stay.
  - **What it holds:**
    - the picker;
    - the address shown;
    - Back, Forward and Reload;
    - Desktop (1280 CSS px) or Phone (390);
    - Side by side, or One at a time with a Before/After control;
    - the folder menu;
    - Close.
  - **Following:** it follows the selection. In the working tree, each change reloads the working side at the same address and scroll position.
  - **What closes it:** targets, notes and comments that show a file.
- **The live pages** (the app).
  - Two `WKWebView`s per worktree page, created when the view first shows. They sit over the page at the rectangles it reports and are scaled with `pageZoom` to the chosen width. They hide while the page has a popover or dialog open.
  - Each has no bridge. Both share a non-persistent data store and the site's scheme handler.
  - A script in its own content world reports each side's address and scroll. Heres makes the other side follow.
  - External links (`http`, `https`, `mailto`) open in the default browser when clicked. Navigation to another version or scheme, scripted pop-ups and downloads are refused.
  - A side whose process stops says so, with Reload.
- **Reads** (GitCore):
  - `entries`: the existence and size of a few paths at a version, for the folder's detection;
  - `mentions`: the files under the site's folder that name any of a list of file names, through `git grep`.
- **Preferences:**
  - `prefs.global.previewWidth` and `prefs.global.previewLayout`;
  - per repository, `prefs.window.siteRoot` (the chosen folder) and `prefs.window.sitePage` (the last page viewed).
- **Mock mode.**
  - The view's chrome and states show on the website set's recorded `entries` and `mentions` replies.
  - Each side shows a placeholder box naming its address. The live pages are checked in the app.
- **Docs:**
  - `docs/settings.md`: the tool;
  - `docs/development.md`: the website set's site reads, and mock mode's placeholders;
  - README: Product mode's Website preview, and Privacy, which gains the preview pages' loads from the web;
  - `CLAUDE.md`: Architecture's GitCore and Heres lines. Approving this plan approves those edits.

## Out of scope

- Comments on pages, element pins, screenshots and selections sent from the preview: `rendered-comments`.
- Sites that need a build or a server, Jekyll and other generators among them: `server-previews` and `start-preview`. Their files are served as they are.
- Screenshots of versions.
- Opening the preview in a browser or on a phone.
- Range requests for media: video and audio are served whole, so seeking may not work.
- `http://` resources: App Transport Security's default blocks them in web views.
- Cookies through `document.cookie`, which WebKit doesn't give a custom scheme.
- Git LFS files at commits, which are served as their pointers.
- Downloading a partial clone's unchanged files.
- Pages in summaries and timeline cards.
- Following JavaScript imports and fetched fragments when finding the pages that use a file.

## Approach

- **GitCore** gains:
  - `SiteLocation`: the origin's format, parsed and built;
  - `GitClient.siteFile`: resolution and bytes. At a commit it runs one `ls-tree` of the candidate paths, then `cat-file blob`. In the working tree it checks the candidates on disk without following symlinks;
  - the content types;
  - the `entries` and `mentions` requests, with `grep` as a new allowed subcommand.
- **The page:**
  - the pure module `site-preview.js`: the sides, URLs, addresses, the folder's detection, the affected pages and the start page;
  - `site-view.js`, the view: it draws the chrome and a box per side, and reports the boxes' rectangles in a `preview` request.
- **The app:**
  - `SiteSchemeHandler` serves `heres-site://` from `GitClient.siteFile`. It answers each task once and never after WebKit stops it, since WebKit raises an exception for that.
  - `SitePreview` owns the two web views. It places and scales them, applies the navigation rules, relays location and scroll between the sides, and sends `preview` events to the page.
  - Its rules are pure types tested in `AppTests`: geometry, navigation policy and following.
- **Finding the pages that use a file.** This is a decision, implemented in `site-preview.js`:
  1. The changed files under the site's folder, by path or old path, are the site's changes.
  2. Pages are `.html` and `.htm` files. A changed page is New when added, Removed when deleted, else Changed.
  3. The other changed files give the first names: their base names, old and new for renames, sorted and deduplicated, at most 100.
  4. `mentions` at the After side finds the files naming any of them. Pages among those use a changed file. The other files' base names, sorted and not yet searched, give the second names.
  5. A second `mentions` finds the pages naming any second name. They use a changed file too.
  6. The list orders changed pages first, then the pages that use a changed file. In each group the folder's `index.html` comes first, then the files pane's order. A page that changed isn't listed twice.

  Matching base names as text is a heuristic: a page naming `print-styles.css` matches `styles.css`.
- **Following.** This is a decision, implemented in `SitePreview`'s sync type:
  1. Each side keeps its current address (the last it reported) and its pending one (the last it was asked to load).
  2. A side reports address X. The other side loads X at its own origin unless X is its current or pending address.
  3. A side reports a scroll position in CSS px. The other side scrolls to the same position once loaded. The script in each page ignores the scrolls it applied for Heres.
  4. A side loading its current address at a new origin, as a working-tree reload does, scrolls back to its last position once loaded.
  5. Back and Forward go back and forward in both sides.

## Dependencies

None added. Swift 6.4.2 (tools 6.0, Swift 6 language mode), Node 24, macOS 14 and git ≥ 2.36 at runtime, unchanged.

- WebKit on macOS 14 has what the preview uses: `pageZoom`, `WKContentWorld`, `WKUserScript(source:injectionTime:forMainFrameOnly:in:)` and `addScriptMessageHandler(_:contentWorld:name:)` (all macOS 11), and `WKWebsiteDataStore.nonPersistent()`.
- `pageZoom` lays a page out at the view's width divided by the zoom, with no clamp. Checked on macOS 27.2: at 0.3125 a 400 pt view's page is 1280 CSS px wide, and at 0.05 it's 8000.
- WebKit gives a scheme with a handler a tuple origin (scheme, host, port), treats it as a secure context, applies no mixed-content blocking to it, and accepts a 64-character opaque host.
- WebKit raises `NSInternalInconsistencyException` when a `WKURLSchemeTask` is answered after `webView(_:stop:)`. Its memory cache keeps non-HTTP subresources without expiry, so the working tree's origin changes with each reload.
- `ls-tree` with several paths prints the entries that exist. Given `about` and `about/index.html`, it prints only the latter (checked on git 2.54).
- `git grep -l -z -I -F --no-color --no-line-number --no-column` prints `<rev>:<path>` followed by NUL for each matching file at a commit, and `<path>` with `--untracked` in the working tree. It exits 1 when nothing matches. The flags override `grep.lineNumber` and `grep.column` (checked on git 2.54).

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Remote resources | Loaded as in a browser, over https. A site's analytics count the pages viewed in Heres | A per-repository switch that blocks them, or allowing `http` in web content |
| Engineering's default | Off: Engineering mode stays today's Heres. HTML files' headers offer Preview | — |
| Running a version's scripts | Each version's scripts run when its page shows, as opening its file in a browser would | A per-repository switch to turn scripts off |
| Folders checked | Top level, `docs`, `public`, `site`; Other Folder… for the rest | Detecting other folders |
| Widths | Desktop 1280 CSS px, Phone 390 | More presets or a free width |
| Scroll following | The same offset in CSS px | Following by headings or elements |
| Working-tree reloads | Each working-tree change reloads the working side at a new origin, so its `localStorage` starts empty | Reloading in place once WebKit's memory cache is shown to refetch |
| Served file size | Up to 16 MiB, under the runner's 20 MiB output cap | Streaming large files |
| The shortcut | ⌥⌘P | — |

## Risk and rollback

- **Blast radius:**
  - every worktree page's view hierarchy, which gains a container for the preview over the page's web view;
  - the bridge: three requests (`preview`, `previewCommand`, `chooseSiteFolder`) and one event (`preview`);
  - GitCore: two requests and the serving reads;
  - the catalog, `modes.json`'s defaults, and new preferences;
  - the toolbar, the diff header, the one scroll's top and the View menu.
- **Read-only guarantee:**
  - The reads are `ls-tree` and `cat-file blob`, both already allowed, and `grep`, new.
  - `grep --untracked` reads the index and working files without writing either. The runner keeps `GIT_OPTIONAL_LOCKS=0` and disallows transports, so a partial clone answers `contentsNotDownloaded` instead of fetching.
  - Working files are read without following symlinks.
  - The preview sends no request that writes, and Heres opens no port.
- **What could break:**
  - **Engineering parity.**
    - With the tool off, the only visible change is Preview in HTML files' headers.
    - The page container must leave the page's web view sized and focused as today.
  - **Crashes.** Answering a stopped scheme task raises an exception. Step 4 tests the ledger that prevents it.
  - **Safety.**
    - A site's scripts run in their own processes, with no bridge and no persistent storage.
    - They can't load another version or Heres' scheme, open other apps' URL schemes, pop up windows or download.
    - The handler in the preview's content world accepts only location and scroll messages of the expected shape.
  - **Performance.** Each served file takes two git processes, and a page's files load in parallel. The `mentions` reads run once per selection while the tool is on.
  - **Privacy.** With the tool on, preview pages contact the hosts their files reference. Heres itself still contacts remotes only through git, and the README's Privacy section says both.
  - **Stored data.**
    - `modes.json` gains a key for the tool, which older versions keep and ignore.
    - The new preferences are ignored by older versions. Unknown values read as Desktop and Side by side.
- **Rollback:**
  - Revert the steps' commits on `modes`, or don't merge `modes`.
  - A stored choice of the tool is kept and ignored by a version without it, and Reset to Defaults clears it.

## Step index

Expected size: about 3,500 lines including tests. A large plan: the reads, then the model and the tool, the view in mock mode, the live pages in the app, and the ways in with Product's default.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Site files in GitCore: `SiteLocation`, `GitClient.siteFile` with resolution and content types, the `entries` and `mentions` requests; the website set's recorded replies; `docs/development.md`, `CLAUDE.md`'s GitCore line | — | `swift test` (resolution at a commit and in the working tree: index, `.html`, redirect, 404 pages, symlinks, modes, sizes, refused paths; the origin's format; the commands; the requests' decoding and refusals); `swift run make-fixtures` (only `website.json` changes); `node --test` |
| 2 | The model and the tool: `site-preview.js`; Website preview in the catalog, off in both modes; Settings' row | 1 | `node --test` (sides, URLs and addresses checked against step 1's examples, the replies' parsing, detection, the affected pages on the website set's replies, the start page); `swift test` (the catalog); `swift run make-fixtures`; mock-mode review of `settings.html?mock` |
| 3 | The Website view in the page: `site-view.js`, the toolbar toggle, the layout, the picker, widths and layouts, the folder menu, the frames and what hides them, working-tree reloads, mock replies with placeholders; `docs/development.md` | 2 | `node --test` (the frames request, preferences, picker and folder menu, the toggle, words); mock-mode review of `?mock=website&on=sitePreview` with commits, the uncommitted changes, the side states, the folder menu and closing; and with `whatChanged` |
| 4 | The live pages in the app: `SiteSchemeHandler`, `SitePreview`, the preview's script, the bridge's requests and event, the page container; `CLAUDE.md`'s Heres line | 1, 3 | `swift test` (responses, the task ledger, geometry, navigation policy, following, the requests' decoding); `scripts/build.sh debug`; launch, asked first, on a scratch copy of the website repo |
| 5 | Ways in and Product's default: View ▸ Toggle Website Preview, Preview in HTML files' headers, the one scroll's Website line, Product's switch; `docs/settings.md`, README | 4 | `node --test` (the offer, the line); `swift test` (the menu item's tool, Product's switches); `swift run make-fixtures`; mock-mode review of `?mock=website&mode=product` and of the offer in `?mock=website`; launch, asked first, in Product mode |
