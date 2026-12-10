# Step 6: the one scroll

## Goal

With What changed chosen, the files pane and the diff pane give way to one scroll of every changed file of what's selected: a version against its parent, the uncommitted changes, or a range. Each file is a section with a sticky header, drawn by its view or its line diff, loaded as it nears the visible area, with its notes and comments. A `--file` target scrolls to its section, and the working tree's changes reload in place. View ▸ Toggle Side-by-Side Diff works with either Changes tool. Selecting lines and commenting in sections come in step 7, and Product's default stays the line diff until then.

## Files affected

| File | Change |
|---|---|
| `web/js/changes-scroll.js` | New: the sections, their order, cap and keys, the loading window, the stale sections after a working-tree change |
| `web/test/changes-scroll.test.js` | New |
| `web/js/changes-scroll-view.js` | New: the scroll, its sections and states, hosting an embedded diff view per loaded section |
| `web/js/diff-view.js` | The `embedded` option |
| `web/js/main.js` | What changed in the panes; a loader per section; each section's notes and comments; `--file` targets; working-tree reloads; the changes' error and Download states in the scroll; the side-by-side command for both Changes tools |
| `web/js/panes.js` | The layouts with What changed |
| `web/index.html` | The scroll's pane |
| `web/css/app.css` | The scroll, sections, sticky headers |
| `web/js/tools.js` | `shownControls`' `whatChanged`; `commandTools` |
| `web/test/tools.test.js` | Both |
| `Sources/Heres/MainMenu.swift` | A menu item belongs to a set of tools, any of which shows it; Toggle Side-by-Side Diff to both Changes tools |
| `Sources/Heres/RepoWindowController.swift` | Menu validation reads the set |
| `Tests/AppTests/ModeStoreTests.swift` | The item's tools |

## Change surface

### Layout (a view's states)

| Changes tool | Details | Layout |
|---|---|---|
| Files and line diff | either | as today |
| What changed | Commit pane | The details pane takes the files pane's place, beside the history. The scroll takes the diff pane's place, the full width below |
| What changed | Timeline card | The history and the scroll side by side at full height, split by the vertical splitter |

- `createPanes` gains `setChanges(tool)`.
- The stored splits keep their meaning. The horizontal split is unused in the side-by-side layout.

### `changes-scroll.js`

```js
/** @typedef {{ key: string, change: Change }} Section   key: path and old path */

/** The sections of a list of changes, in the files pane's order (`buildTree`, folders first), the first 300 shown and the count of the rest. */
export function sections(changes, { showAll = false } = {});
/** The sections to load next: those within one screen of the visible area, not loaded or loading, nearest first, up to four loading at once. */
export function toLoad(boxes, viewport, { loaded, loading });
/** A section's estimated height before it loads, from its line counts and view, at most one screen. */
export function estimatedHeight(change, view, screen);
/** After a working-tree change: the loaded sections to reload now (in the loading window) and those marked stale, by key; removed keys and added sections. */
export function reloadPlan(before, after, inWindow);
```

- **`boxes`** are the sections' top and bottom offsets in the scroll, and `viewport` its scroll top and height. Both are plain numbers, so the module stays free of the DOM.
- **`view`** is the section's view, `lines`, `prose` or `image`, from `fileKind` and the tools.

### The scroll view (`changes-scroll-view.js`)

```js
/** Creates the one scroll in `root`; it asks `loadSection(change)` for each section's content as it nears the visible area. */
export function createChangesScroll(root, { loadSection, onChooseView, onLayoutChange, onSelectNote, commentActions });
```

| State | Shows |
|---|---|
| Nothing selected | "Select a version" in the window's words |
| Loading | The changes' loading indicator |
| Error | The message, as the files pane shows it |
| Not downloaded | The files pane's Download state, with its button |
| No changes | "No changes", in the window's words |
| Sections | Each section in order. Its header shows the path (folders dimmed, as in the files pane), the status, the chooser, and the layout toggle for a line diff, and stays at the top of the scroll while the section is in view. Its body shows a reserved height until loaded, then the embedded diff view's body: rows, prose, image or a state, with the file's notes and comments. A failed load shows its message in the body |
| More files | After the 300th section, "Show N more files", which shows the rest |

- **Showing changes** (`show(changes, place)`) replaces the sections and scrolls to the top. The same changes shown again, by their keys, keep the sections, their loaded content and the scroll position.
- **`setCards(byFile, count, editor)`** gives each loaded section its file's notes and comments.
- **`revealFile(path)`** scrolls the section's header to the top, showing all sections first when it's past the cap.
- **Scroll anchoring.** When a section above the visible area changes height, the view keeps the section at the top of the visible area in place, since WebKit has no `overflow-anchor`.

### The embedded diff view

```js
createDiffView(root, { embedded: true, … });
```

- The view sizes to its content, with no vertical scroller of its own.
- Its header is sticky in the nearest scrolling ancestor.
- Long lines still scroll sideways within the body.
- Without `embedded`, the diff pane is exactly today's.

### Loading a section (`main.js`)

- Each section loads as the diff pane loads a file, by its view: the patch and blobs, the whole-file patch, or the image's sides. Each load returns `{ change, file, result, view, key }`.
- Section loads aren't superseded by one another. A new selection discards the replies of the last one's loads.
- **Working-tree reloads:** in the uncommitted changes and in ranges ending at the working tree, a change of the working tree follows `reloadPlan`.
  - Sections in the loading window reload and redraw only when their key changed.
  - Stale ones reload when they come back into the window.
  - Files that leave or arrive remove or add their sections.
- **Tools:** when the tools change a kind's view, the loaded sections of that kind reload in their new view.

### Targets

- A target with `file` reveals its section, or shows a notice when the changes don't list the file, as the files pane does.
- Its lines are honoured in step 7.

### Menu items and commands

```swift
/// The tools any of which shows a menu item, or nil for an item every mode keeps.
static func tools(for action: Selector) -> Set<String>?
```

```js
/** The tools any of which lets a menu command act, or null for one every mode keeps. */
export function commandTools(name);
```

- Toggle Side-by-Side Diff belongs to `lineDiff` and `whatChanged`. Every other item keeps its one tool.
- `COMMAND_TOOLS` moves from `main.js` into `tools.js` behind `commandTools`.

## Verification

- `node --test web/test/changes-scroll.test.js`:
  - the order on the `book` set's Start the book and the scripted set's changes, matching the files pane's tree;
  - the cap at 300, with `showAll`;
  - `toLoad`'s window, order and limit of four;
  - `estimatedHeight`'s bounds;
  - `reloadPlan` for a changed, an added and a removed file, in and out of the window.
- `node --test web/test/tools.test.js`: `whatChanged`'s controls; `commandTools('toggleDiffLayout')` holding both Changes tools.
- `swift test --filter ModeStoreTests`: `tools(for:)` for each item, Toggle Side-by-Side Diff with both tools, and the item shown with either chosen.
- **Mock-mode review** of `?mock` and `?mock&mode=engineering`: the diff pane exactly as step 5 left it, in both layouts, with notes (`?notes`) and a comment.
- **Mock-mode review** of `?mock=book&on=whatChanged`:
  - the details beside the log and the scroll below;
  - each version's sections with their views;
  - sticky headers;
  - the layout toggle redrawing every line-diff section;
  - the chooser in a section;
  - `?notes` cards in their sections.
- **Mock-mode review** of `?mock=book&mode=product&on=whatChanged`:
  - the timeline and the scroll side by side;
  - the unsaved card's sections;
  - `&navigate=<Add the appendix's hash>&file=appendix.md` scrolling to its section.
- **Mock-mode review** of `?mock&on=whatChanged&notDownloaded`: the Download state in the scroll.
- `scripts/build.sh debug`.

## Tests changed

| Test | Change | Reason |
|---|---|---|
| `ModeStoreTests.swift` `eachToolsMenuItemsBelongToIt` | Compares `tools(for:)` with sets; Toggle Side-by-Side Diff holds both Changes tools | An item can belong to several tools |
| `ModeStoreTests.swift` `refreshBelongsToNoTool` | Uses `tools(for:)` | Same |

## Left to later steps

Selecting lines, the reported file, comments and their editor, line targets, notes stepping, and context menus in sections, with Product's What changed default: step 7. The summary at the top: step 8.
