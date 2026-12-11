# Step 3: The Website view in the page

## Goal

With Website preview on, a Website toggle in the toolbar swaps the changes area for the Website view. The view holds:
- the picker of affected pages;
- the address;
- Back, Forward and Reload;
- the width and the layout;
- the folder menu;
- a box per side.

It follows the selection and reloads the working side when files change. It reports the boxes' rectangles in a `preview` request, which step 4's app answers with live pages. In mock mode the request succeeds, each box shows its side's address, and the mock sends the events that drive the chrome.

## Files affected

| File | Change |
|---|---|
| `web/js/site-view.js` | New: the view's states, chrome and boxes, and the frames it reports |
| `web/js/site-preview.js` | Widths, layouts, preferences, the picker's entries, the folder menu, the `preview` request's params |
| `web/test/site-preview.test.js` | Those |
| `web/js/main.js` | Opens and closes the view, follows the selection, reads the site, keeps the preferences, bumps the working tree's generation, handles `preview` events |
| `web/index.html` | The Website toggle; the `site` section |
| `web/css/app.css` | The view, its boxes and the toggle |
| `web/js/panes.js` | `setWebsite(shown)` |
| `web/js/words.js` | The `site` group in both vocabularies |
| `web/js/tools.js` | `shownControls`' `websiteToggle`; `COMMAND_TOOLS.toggleWebsite` |
| `web/test/tools.test.js` | Website preview off hides the toggle |
| `web/js/bridge.js` | Mock `preview`, `previewCommand` and `chooseSiteFolder`, and mock `preview` events |
| `docs/development.md` | Mock mode's boxes and its query parameters |

## Change surface

### Requests and event (interface with step 4)

| Request | Params | Reply |
|---|---|---|
| `preview` | `frames`: 0 to 2 of `{ side: 'before'\|'after', url, x, y, width, height, visible }`, with unique sides; `siteWidth`: the CSS px the pages lay out at | `{}` |
| `previewCommand` | `command`: `'back'`, `'forward'` or `'reload'` | `{}` |
| `chooseSiteFolder` | none | `{ path }`: the chosen folder relative to the worktree's top level, `''` for the top level, or null when cancelled |

- **`preview` frames:**
  - `url` is `previewURL`'s.
  - `x`, `y`, `width` and `height` are CSS px of the page's viewport, from the box's `getBoundingClientRect()`. Width and height are positive.
  - `visible: false` keeps a side loaded and following, but not shown.
  - `frames: []` closes both sides and clears their pages.
  - A side whose `url` is the one it was last asked to load isn't reloaded, so the page can repeat a request freely.
- **The `preview` event:** `{ type: 'preview', side, state: 'loading'|'loaded'|'failed'|'stopped', address, title, message }`.
  - `address` is the side's current address (path, query and fragment), or null.
  - `title` is the page's title, or null.
  - `message` is set when `failed`.

### Model additions (`site-preview.js`)

```js
/** The site widths in CSS px, by preference value. */
export const SITE_WIDTHS = { desktop: 1280, phone: 390 };
/** A stored width or layout, with unknown values as 'desktop' and 'sideBySide'. */
export function previewWidth(value);
export function previewLayout(value);
/** The repository's chosen folder from `prefs.window.siteRoot`: a folder path, '' for the top level, or null for automatic. */
export function chosenRoot(value);
/** The `preview` request's params: the sides' URLs at an address, the boxes' rectangles, which show, and the width. */
export function framesRequest({ sides, root, addresses, generation, layout, shownSide, boxes, covered, width });
/** The picker's entries: the affected pages, and the current address first when it isn't among them. */
export function pickerEntries(pages, current, root);
/** The folder menu: Automatic with the detected folder, each found folder, the chosen one, and Other Folder…. */
export function folderMenu(sizes, chosen);
```

- **`framesRequest`.** `addresses` holds each side's address to load. `boxes` holds each side's rectangle, or null. `covered` is true while a popover or dialog is open.

  | Situation | Frames |
  |---|---|
  | No Before side | After only |
  | Side by side | Both, each at its box, visible |
  | One at a time | Both at the shown box's rectangle; the side not shown has `visible: false` |
  | Covered | As above, every frame `visible: false` |
  | View closed | `frames: []` |

- **`pickerEntries`:**
  - Labels are the page's path in the folder, with `index.html` as its folder (`/` reads as Home).
  - Reasons are words' `changed`, `new`, `removed` and `uses`.
  - An address that isn't a listed page leads the list as the current page.

### The view (`site-view.js`)

```js
/** Draws the Website view in `root` and reports its frames; the callbacks run from its controls. */
export function createSiteView(root, { onFrames, onAddress, onCommand, onWidth, onLayout, onShownSide, onFolder, onClose });
```

| State | Shows |
|---|---|
| `none` | Nothing selected: "Pick a version to see its website" (plain) / "Select a commit to preview its site" (git terms) |
| `loading` | Reading where the site is, then which pages changed |
| `noSite` | "No website in this version" and where Heres looked: index.html at the top level and in docs, public and site, or in the chosen folder. The folder menu |
| `error` | The read's message, `contentsNotDownloaded`'s included |
| `shown` | The chrome and the boxes |

- **The chrome in `shown`:**
  - the picker, whose choice loads its address on both sides;
  - the After side's address, else Before's;
  - Back, Forward and Reload, which send `previewCommand`;
  - Desktop or Phone, kept in `prefs.global.previewWidth`;
  - Side by side or One at a time, kept in `prefs.global.previewLayout`. With One at a time, a Before/After control picks the side shown; it starts at After whenever the selection changes;
  - the folder menu. Automatic clears `prefs.window.siteRoot`, a folder sets it, and Other Folder… sends `chooseSiteFolder` and sets the path it gives;
  - Close.
- **Each box** is labelled Before or After. It always holds its address and the width as text, which the live page covers in the app, and its state from the last `preview` event:
  - loading: "Loading /plans.html";
  - failed: the message, with Reload;
  - stopped: "This page stopped working", with Reload.

  Without a Before side, Before reads "No earlier version" and reports no frame.
- **Reporting frames.** The view calls `onFrames(framesRequest(…))` when:
  - it shows or hides;
  - a box resizes (`ResizeObserver`);
  - the address, width, layout or shown side changes;
  - any `[popover]` toggles, or a `dialog` opens or closes.

### Behaviour (`main.js`)

- **The toggle.**
  - The Website toggle shows while `sitePreview` is active, with `aria-pressed` while the view shows.
  - The view takes the place of the files and diff panes, or of the one scroll; `panes.setWebsite(true)` lays it out. The history and the details stay.
  - Turning the tool off closes the view.
  - `toggleWebsite` commands toggle it; step 5 adds the menu item that sends them.
- **Following the selection.** Each new place, the place `scrollPlace()` keys, does this while the view shows:
  1. `previewSides`.
  2. `entries` at After of `entriesPaths(chosen)`, then the folder. With `chosenRoot(prefs.window.siteRoot)` set, it's that folder, and `noSite` shows when its `index.html` isn't a file. Otherwise `detectRoot` picks it.
  3. The `mentions` calls of `firstNames` and `secondNames` at After, each only when its list isn't empty.
  4. `affectedPages`, then `startAddress` with the current After address and `prefs.window.sitePage`.
  5. The frames.

  The reads are cached by place, except in the working tree, and a newer place supersedes an older one's reads.
- **Addresses.** Each `loaded` event stores its side's address and title. The picker and the address follow After. After's address is saved in `prefs.window.sitePage`.
- **The working tree.**
  - Each `workingTree` event while a side is the working tree raises the generation and sends the frames again, at the sides' current addresses.
  - When the uncommitted changes' list changes, the affected pages are read again, keeping the address.
- **Other events.**
  - A `shown` event sends the frames again.
  - Navigation targets, and notes and comments that show a file, close the view first.
  - Esc closes it while the page has focus.
- **Failures.**
  - A failed `preview` or `previewCommand` request shows as a notice, and so does a failed `chooseSiteFolder`. Until step 4, the app has no `preview` request, so the view shows its failure.
  - A failed save of a preference shows as a notice, as `imageLayout`'s does.

### Persisted data

| Key | Value | Unknown or absent |
|---|---|---|
| `prefs.global.previewWidth` | `'desktop'` or `'phone'` | `'desktop'` |
| `prefs.global.previewLayout` | `'sideBySide'` or `'single'` | `'sideBySide'` |
| `prefs.window.siteRoot` | a folder path, `''` for the top level, or null | automatic |
| `prefs.window.sitePage` | an address starting with `/` | ignored |

Older versions of Heres ignore them.

### Mock mode (`bridge.js`)

- **`preview`** replies `{}`. For each frame whose `url` differs from that side's last, one tick later it sends `{ type: 'preview', side, state: 'loaded', address: <the URL's path, query and fragment>, title: null, message: null }`.
- **`?previewState=<side>:<state>`** sends that state for the side instead: `failed` with the message "The page couldn't load", or `stopped`.
- **`previewCommand`** replies `{}`.
- **`chooseSiteFolder`** replies with `?siteFolder=<path>`, else null.

`docs/development.md` describes the boxes and these parameters.

### Words (`site` group)

Both vocabularies hold the same keys:
- the toggle's label: Website in both;
- the states' texts;
- the reasons: Changed, New, Removed, Uses a changed file;
- Home, Before, After, No earlier version;
- the controls' labels: Desktop, Phone, Side by side, One at a time, Back, Forward, Reload, Close;
- the folder menu: Automatic, Top level, Other Folder…;
- the box states;
- the notices.

Git terms say "site" and "commit" where plain words say "website" and "version".

## Verification

- `node --test web/test/site-preview.test.js`:
  - **`framesRequest`:** each row of its table, a covered view, and no Before side.
  - **Preferences:** both widths and layouts, and unknown values; `chosenRoot` of a folder, `''`, null and a number.
  - **`pickerEntries`:** with the current address listed, not listed, and with a query.
  - **`folderMenu`:** none found, two found, and a chosen folder that wasn't found.
- `node --test web/test/tools.test.js`: Website preview off hides exactly the Website toggle.
- `node --test 'web/test/**/*.test.js'`: every suite passes, `words.test.js`' same-keys check among them.
- **Mock-mode review** of `?mock=website&on=sitePreview` (Engineering, git terms):
  - the toggle hidden with `?mock=website`, and shown with `on=sitePreview`;
  - Make the footer smaller on phones: Home and plans.html, Uses a changed file; the boxes labelled with `/` at the commit's and its parent's hosts;
  - Redesign the footer: footer.html, Changed;
  - Add the plans page: New;
  - Start the pet insurance site: No earlier version;
  - the uncommitted changes from the Uncommitted toggle: plans.html, Changed, with the After box at a `w0` host;
  - Desktop and Phone, and both kept after a reload;
  - Side by side and One at a time with Before/After;
  - the folder menu, and `?siteFolder=docs` giving "No website in this version";
  - `?previewState=after:stopped` and `?previewState=before:failed`;
  - the files and diff panes back on Close and on Esc;
  - a `?navigate=…&file=…` target closing the view.
- **Mock-mode review** of `?mock=website&on=sitePreview,whatChanged`: the view in the one scroll's place, and the scroll back on Close.

## Left to later steps

- The live pages and the app's side of the requests: step 4.
- View ▸ Toggle Website Preview, Preview in HTML files' headers, the one scroll's Website line and Product's default: step 5.
