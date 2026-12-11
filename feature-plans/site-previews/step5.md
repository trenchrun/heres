# Step 5: Ways in, and Product's default

## Goal

The Website view opens from wherever a site's change shows:
- View ▸ Toggle Website Preview (⌥⌘P);
- Preview in an HTML file's header, in either mode, which opens that page;
- a line at the top of the one scroll naming the pages the selection affects.

Product mode turns Website preview on. Settings, the README and its Privacy section describe the preview.

## Files affected

| File | Change |
|---|---|
| `Sources/Heres/MainMenu.swift` | View ▸ Toggle Website Preview (⌥⌘P) after Toggle Uncommitted, owned by `sitePreview` |
| `Sources/Heres/RepoWindowController.swift` | `toggleWebsite(_:)` sends the event to the shown page |
| `Sources/Heres/Bridge.swift` | `Event.toggleWebsite`: `{ type: 'command', name: 'toggleWebsite' }` |
| `Tests/AppTests/ModeStoreTests.swift` | The item's tool |
| `Sources/GitCore/Modes.swift` | Product's switches include `sitePreview` |
| `Tests/GitCoreTests/ModesTests.swift` | Product's switches |
| `web/test/fixtures/modes.json` | Re-recorded |
| `web/js/site-preview.js` | `offersPreview`, `scrollLine` |
| `web/test/site-preview.test.js` | Both |
| `web/js/diff-view.js` | Preview in the header of a change `offersPreview` accepts, in the diff pane and in the one scroll's sections |
| `web/js/changes-scroll-view.js` | `setWebsite`: the line under the summary |
| `web/js/main.js` | The command; opening the view at a header's page; the scroll's line from the affected pages |
| `web/js/words.js` | The Preview button's and the line's texts |
| `README.md` | Product mode's website preview; Privacy |
| `docs/settings.md` | Website preview |

## Change surface

### Model additions (`site-preview.js`)

```js
/** Whether a change's header offers Preview: an .html or .htm file, ignoring case, at its new path, or its old one when deleted. */
export function offersPreview(change);
/** The one scroll's Website line for the affected pages in the window's words, or null for none. */
export function scrollLine(pages, words);
```

`scrollLine` names the first page by its picker label and counts the rest, such as "Website: plans.html and 2 other pages" or, in git terms, "Site: plans.html and 2 other pages".

### Preview in a header (`diff-view.js`)

- The diff view takes `previewOffer: (change) => boolean` and `onPreview: (change) => void`, as it takes the chooser.
- Preview shows beside the chooser in the diff pane and in the one scroll's sections.
- `main.js` handles `onPreview`:
  1. With `sitePreview` off, it turns it on with `setTool`, as choosers do. A failure shows as a notice and stops here.
  2. It opens the Website view.
  3. The view loads the file's page when `pageAddress` gives one in the site's folder, else the start page with a notice: "<file> isn't in the website's folder <folder>".

### The scroll's line (`changes-scroll-view.js`)

```js
/** Shows the Website line under the summary, with Preview, or none for null. */
setWebsite(line);   // line: { text, onPreview } | null
```

- `main.js` shows it while `sitePreview` is active and the selection affects pages.
- The affected pages come from step 3's reads, which run for each new place while the tool is active, whether or not the view shows.
- Preview opens the view at the first page.

### The menu command

- View ▸ Toggle Website Preview (⌥⌘P) sends `toggleWebsite` to the shown page.
- `MainMenu.tools` gives the item `["sitePreview"]`, so it's disabled while the tool is off.
- Step 3's `COMMAND_TOOLS.toggleWebsite` drops the command when the tool is off.

### Product's default

`productSwitches` takes every File views switch, `sitePreview` included. A stored value someone set stays theirs.

### Docs

- **`docs/settings.md`** gains a Website preview bullet after Image compare and SVG compare. It covers:
  - the folder detected and chosen;
  - the sides;
  - the pages opened;
  - the widths and layouts;
  - following;
  - the working tree's reloads;
  - external links;
  - where the view opens from;
  - that each side runs its version's scripts in its own web view, with no access to Heres, and loads what its pages reference from the web;
  - on in Product mode.

  The Modes paragraph's list of Product's tools gains "a website's pages before and after".
- **README:**
  - Product mode's feature line gains the website preview.
  - Privacy adds that the website preview's pages load what they reference from the web, as in a browser, with Website preview on.

## Verification

- `node --test web/test/site-preview.test.js`:
  - **`offersPreview`:** `.html`, `.HTM`, a deleted page, a renamed page, `.md`, and an extensionless file.
  - **`scrollLine`:** one page, three pages, and none, in both vocabularies.
- `node --test 'web/test/**/*.test.js'`.
- `swift test --filter ModesTests`: Product's switches include `sitePreview`; Engineering's don't.
- `swift test --filter ModeStoreTests`: the menu item belongs to `sitePreview`.
- `swift run make-fixtures`: only `modes.json` changes.
- **Mock-mode review** of `?mock=website&mode=product`:
  - Make the footer smaller on phones: the Website line under the summary; its Preview opens the view at Home;
  - plans.html's section header's Preview opens the view at `/plans.html`;
  - a version without page changes: no line.
- **Mock-mode review** of `?mock=website` (Engineering, tool off):
  - Preview in plans.html's header turns the tool on, shows the toggle and opens the view;
  - Settings shows Website preview Changed.
- **Launch, asked first:** the debug build on step 4's scratch repository, in Product mode:
  - the scroll's line and Preview;
  - View ▸ Toggle Website Preview (⌥⌘P) opening and closing the view;
  - the item disabled in Engineering mode while the tool is off.

## Tests changed

| Test | Change | Reason |
|---|---|---|
| `ModesTests.swift` `productHasItsDefaultSwitches` | Expects `sitePreview` on | Product's new default |
| `ModeStoreTests.swift` `eachToolsMenuItemsBelongToIt` | Adds Toggle Website Preview's item | A new tool's menu item |
