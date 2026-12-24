# Site screenshots: plan summary

## Goal

A site that needs a server gets a visual history. After each version is saved while the site's server runs, Heres takes pictures of up to 10 of its pages. The Website view then shows an earlier version's pages as they looked, beside the live page or beside another version's pictures. Heres builds and runs no past version.

This is step 7.2, `site-screenshots`, of [the roadmap's Modes](../../docs/modes-roadmap.md#order). It builds on:

- [`server-previews`](../server-previews/summary.md): finding servers, the live page, and pages listed by file name;
- [`site-previews`](../site-previews/summary.md): the Website view, its two sides and their rules;
- [`version-notes`](../version-notes/summary.md): a store in Application Support by repository, with a cap;
- [`rendered-comments`](../rendered-comments/summary.md): comments on pages, with screenshots.

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **The tool.** A new switch, Version pictures (`sitePictures`), after Website preview in File views. It's on in Product mode and off in Engineering mode, and works only while Website preview is on. Off, Heres takes no pictures and shows none.
- **When pictures are taken.** For the newest version of the worktree a window shows, while its files are exactly that version's and its site shows from a server. The newest version is HEAD, or the newest Heres version where Heres keeps them. The Website view may be closed, and the window may be behind others. Opening a window or switching to a worktree takes what its newest version still lacks.
- **Which pages,** at most 10 per version, chosen in this order:
  1. home, `/`;
  2. the version's changed pages whose address their file name gives;
  3. pages viewed in the live preview, most recent first;
  4. the site's other pages whose address their file name gives, so a page's first edit already has a Before.

  Changed pages are taken first, since a new edit ends the run. Heres follows no links.
- **Each page at both widths:** Desktop (1280 px) and Phone (390 px), whole pages up to 16,000 px long. A longer one is cut, and its picture says so.
- **What the Website view shows** of a site that needs a server:

  | Shown | After | Before |
  |---|---|---|
  | The files as they are now, with a server running | the live page | the pictures of the version compared with; none without pictures |
  | Any other version with pictures, or the newest one with no server running | its pictures | the same |
  | Anything else | today's message, which also says when Heres takes pictures | — |

- **With pictures on a side:**
  - The layout, width and One at a time controls work as for a static site, and both sides scroll together.
  - A side with a picture says so, with when it was taken.
  - A picture follows the page the live side goes to. The live side never follows a picture.
  - The picker lists the changed pages, then the other pages with pictures.
  - A page without a picture says "Heres has no picture of this page in this version", with the reason when taking it failed in this window.
- **Comments.** Comment works on a picture as on a whole page, and carries its address, version, side and a screenshot of the visible part. Pin and text selection stay for live and static pages.
- **Keeping pictures.** In Heres' Application Support folder, on this Mac only, up to 500 MB per repository; the oldest go first. Deleting a folder's history deletes its pictures, and Start Tracking This Folder… keeps them with the new repository.
- **Preferences:** per repository, `prefs.window.sitePages`: the last 10 addresses viewed in the live preview, without fragments.
- **Mock mode:** the `nextsite` set gains pictures. `?pictures=<state>` shows a set without any, and one whose pictures failed.
- **Docs:** `docs/settings.md`, `docs/development.md`, `docs/modes-roadmap.md`, README (Product mode and Privacy) and `CLAUDE.md`. Approving this plan approves these `CLAUDE.md` edits:
  - Architecture: the GitCore line gains the pictures' store, and the Heres line gains taking and showing them;
  - the rule on what Heres contacts: site servers on this Mac are also asked for `/` and up to 10 pages after a version is saved, with Version pictures on and the Website view open or not.

## Out of scope

- Building or running past versions, and taking pictures of versions saved before this feature or while no server ran.
- Pictures of worktrees no window shows.
- Pictures while some changes aren't in the version, since the server would show those too.
- Pages behind a login, and pages with a parameter in their file name, unless viewed at a full address.
- Marking what differs between two pictures, blending them, and pictures on timeline cards.
- Pins and text selection on pictures.
- Retaking a picture, and a control to delete pictures.
- Pictures for agents to read, over the CLI or MCP.
- Starting the server: 10 `start-preview`.

## Approach

- **GitCore** gains `SitePictures.swift`, the store, and one read-only listing of the page folders' files at a version. The app alone writes the store.
- **The app:**
  - `SitePictureTaker` takes one page at a time, for all windows, in a web view that is in no window.
  - A handler for a new scheme, `heres-picture`, serves a kept picture as a small HTML page, so the preview's web views, zoom, scrolling and screenshots work on it unchanged.
  - `SitePreview` shows that site on a side, and follows the live side's address to it.
- **The page** decides, since routes, the site's source and the newest version live there:
  - `site-pictures.js`, pure: which pages to take, what each side shows, the picker's pictured pages.
  - `picture-run.js`: the run, with its requests passed in, so its order and its stops are tested under node.
  - `site-source.js`, `site-view.js`, `site-comments.js` and `main.js`: the new states and wiring.

### The run

A decision, implemented in `picture-run.js`:

1. The page checks for a run when its uncommitted changes load, its history changes, or the site's choice changes. A run needs both tools on, no changes since the newest version, and a server picked by the live page's rule.
2. It lists the wanted pages, without those the version has pictures of, and without those already tried for that version in this window.
3. For each page, the app takes the picture and holds it. The page then reads the uncommitted changes again. If the version is still the newest and nothing changed, the app keeps the picture; otherwise it drops it and the run ends.
4. Before taking a page, the app waits until the worktree's files have been still for 2 seconds, for at most 10, so the server has the new files.
5. No timer runs in the page, because macOS suspends a hidden page's timers. After each reply to a page whose window can't be seen, the app calls into the page, which keeps the run going.

### Taking a page

A decision, implemented in `SitePictureTaker`:

1. Load the address in a new web view with nothing stored, under the live page's rules for navigation and certificates. A load over 30 seconds fails. Status 404 or 410 gives no picture; a redirect's picture is kept under the address it ends at.
2. Before the page's scripts run, replace `requestAnimationFrame` and `IntersectionObserver`, which don't run outside a window, and report the page as visible.
3. Load lazy images, then wait for fonts, images and half a second without changes to the page, for at most 10 seconds. Finish running animations; cancel endless ones and those tied to scrolling.
4. Let sticky elements scroll with the page. Take the page in tiles at a fixed window size, and hide fixed elements after the first tile, those in open shadow roots included.
5. Resize to the phone's width, and repeat 3 and 4 without loading again.
6. Draw each at a fixed pixel size, 1280 px and 780 px wide, so the display doesn't matter, and write it as JPEG at quality 0.8.

### Bridge contract

| Request | Params | Reply |
|---|---|---|
| `sitePictures` | `{hash}` | `{pictures: [{address, takenAt, cut}]}` |
| `siteFiles` | `{hash, folders}`, up to 4 folders | `{files}`: raw `ls-tree -r -z --name-only` output |
| `takeSitePicture` | `{hash, origin, address}` | `{id, address}`; `id` is null when the server has no such page |
| `keepSitePicture` | `{id}` | `{}` |
| `preview` | as today; a frame's `url` may also be `heres-picture://<hash><address>` | as today |

### Stored pictures

`site-pictures/<repository id>/<tree id>/`, beside `settings.json`, holds per page `<page id>.json` (`version`, `address`, `takenAt`, `cut`), `<page id>-1280.jpg` and `<page id>-390.jpg`.

- **By tree,** the id git gives a version's files. An amended message, or a merge that ends with the same files, keeps the pictures.
- `<page id>` is a hash of the address, checked against the JSON's `address` when read.
- The images are written before the JSON, so a page without its JSON has no picture.

## Dependencies

None added. Swift 6.4.4 (tools 6.0, Swift 6 language mode), Node 24, macOS 14 at runtime.

- **git:** `ls-tree -r -z --name-only` for the listing and `rev-parse --verify <hash>^{tree}` for the tree. Both only read. `ls-tree` leaves out folders a version lacks, without failing.
- **WebKit:** `takeSnapshot`, `callAsyncJavaScript` and `WKURLSchemeHandler`, all available before macOS 14. Checked on macOS 27.2 with a scratch page:
  - The steps above gave complete pages at both widths, with reveals, animations, sticky and fixed elements, and the same bytes in two runs.
  - Loading and taking both widths took 3.5 seconds. The pictures were 123 KB and 180 KB.
  - A hidden page stopped handling replies within seconds. With a call into it after each reply, chains of requests and replies 10 seconds apart kept going.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| The pictures' size limit, open in the roadmap | 500 MB per repository, as for version notes. At the size measured, a version of 10 pages is about 3 MB, so about 160 versions; pages full of photos take more | Users missing old pictures, or minding the disk |
| An agent that edits again right after a commit | The run ends, and the version keeps what it has, changed pages first | Versions often left without pictures |
| Partly committed work | No pictures until the files match the version | — |
| A server the user picked from another folder, such as Docker's | Pictures are taken from it, as its live page shows | Pictures filed under the wrong project's version |
| Pages that differ on every load, such as a clock or random content | Shown as they were | Requests to mark differences |
| A picture that can't be taken or kept | Said in the Website view on that page; no notice while the view is closed | Users wondering why pictures are missing |
| macOS 14 and a window behind others | Expected to work. Checked only on 27.2, in a web view in no window; step 3's launch checks a covered window | A failure there |

## Risk and rollback

- **Read-only guarantee:** unchanged. The two git commands only read, and pictures are written only to Application Support.
- **New contact:** with Version pictures on, Heres loads up to 10 pages from the site's server after each version, with the view closed. The project's own code runs, with these effects:
  - its API, database or analytics sees the visits;
  - a page that changes data when it's opened does so again;
  - the machine works for about 4 seconds per page, longer while the server builds one.

  The web view stores nothing, so it has no login. The switch turns it off.
- **Privacy:** pictures may show what the site's test data shows. They stay on this Mac. Those of versions Heres later deletes stay until the size limit removes them.
- **What could break:**
  - **Pictures under the wrong version.** The check after each page prevents it, except when files change and change back within one page's load.
  - **The live and static previews.** Following, the layout controls and the states gain a third kind of side. Their existing tests stay as they are.
  - **The bridge.** The call after each reply goes to every hidden window's page. It runs an empty script.
- **Stored data:** `site-pictures/`, `prefs.window.sitePages` and the `sitePictures` switch in `modes.json` are new. Older versions ignore all three.
- **Rollback:** revert the steps' commits on `modes`, or don't merge `modes`. The `site-pictures` folder can then be deleted by hand.

## Step index

Expected size: about 2,400 lines including tests, without the recorded fixture.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Keeping pictures: `SitePictures.swift`, the tree lookup, the `sitePictures` and `siteFiles` requests, a folder history's pictures deleted or moved with it | — | `swift test` (write and read back, a page without its JSON, a wrong address, the cap, the same tree under two commits, the listing on a real repository, the requests' limits, a deleted and a tracked history); `scripts/build.sh debug` |
| 2 | The tool and the model: the Version pictures switch, `site-pictures.js`, all pages by file name in `site-routes.js`, `nextsite` pictures recorded | 1 | `swift test`; `node --test` (which pages and their order, the cap, each side's state, the picker); `swift run make-fixtures`; mock-mode review of the switch in `settings.html?mock` |
| 3 | Taking pictures: `SitePictureTaker`, `takeSitePicture` and `keepSitePicture`, `picture-run.js`, viewed pages remembered, the call into hidden pages; `CLAUDE.md`, README's Privacy | 2 | `swift test` (the requests, a picture held, kept and dropped); `node --test` (the run's order, its stops, a page tried once); `scripts/build.sh debug`; launch, asked first: a Next.js and a Vite site in scratch folders, with the window in front and covered, checked by the files kept |
| 4 | Showing pictures in the page: the states, the sides' labels, the layout controls, the picker, the messages; mock replies; `docs/development.md` | 2 | `node --test`; mock-mode review of `?mock=nextsite&mode=product` with each `?pictures=` state, with and without a server, and of `?mock=website&mode=product` unchanged |
| 5 | Showing pictures in the app, and comments on them: the `heres-picture` handler, a picture's side in `SitePreview`, following; `docs/settings.md`, README, `docs/modes-roadmap.md` | 3, 4 | `swift test` (the served page, a missing one, addresses accepted, who follows whom); `node --test` (a comment on a picture, where it shows); `scripts/build.sh debug`; launch, asked first: two versions of a scratch Next.js site, live beside pictures and pictures beside pictures, and a comment that reaches `heres review` |
