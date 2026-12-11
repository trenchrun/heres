# Step 2: The model and the tool

## Goal

A pure module computes everything the Website view decides without the DOM:
- each side's version;
- the preview's URLs and page addresses;
- where the site is;
- which pages a selection affects and which page opens first.

It's tested on the website set's recorded replies. Website preview joins the catalog's File views, off in both modes, and Settings lists it.

## Files affected

| File | Change |
|---|---|
| `web/js/site-preview.js` | New: sides, hosts and URLs, addresses, the replies' parsing, detection, the affected pages, the start page |
| `web/test/site-preview.test.js` | New |
| `Sources/GitCore/Modes.swift` | `sitePreview` in File views after `svgCompare`, off in both modes |
| `Tests/GitCoreTests/ModesTests.swift` | The catalog's order and both modes' switches |
| `web/test/fixtures/modes.json` | Re-recorded |
| `web/js/tools.js` | `TOOL_NAMES.sitePreview` |
| `web/js/modes-model.js` | Its description |
| `web/test/modes-model.test.js` | File views' rows |

## Change surface

### `site-preview.js`

```js
/** @typedef {{ hash: string|null }} Side   null hash: the working tree */
/** @typedef {{ before: Side|null, after: Side }} Sides */
/** @typedef {'changed'|'new'|'removed'|'uses'} Reason */
/** @typedef {{ path: string, address: string, reason: Reason }} Page   path: the repository path; address: as the preview loads it */

/** The folders Heres looks for a site in, in order, by their index.html; '' is the top level. */
export const SITE_FOLDERS = ['', 'docs', 'public', 'site'];

/** The sides of what's shown: a version against its parent, the uncommitted changes against their base, or a range. */
export function previewSides(shown);
/** The host of a side's site in a folder, at a working-tree generation; the format GitCore's SiteLocation parses. */
export function siteHost(side, root, generation);
/** The URL a side loads an address at. */
export function previewURL(side, root, address, generation);
/** The address of a repository path in a site's folder: its folder's `/` form for an index.html, segments percent-encoded; null outside the folder. */
export function pageAddress(path, root);
/** The repository path an address names in a folder, decoded, without query or fragment; null for one that can't be decoded. */
export function addressPath(address, root);
/** The `entries` request's paths: each folder's index.html, then the chosen folder's when it isn't among them. */
export function entriesPaths(chosen);
/** Reads an `entries` reply, at a commit or in the working tree, into sizes by path; throws naming what was expected. */
export function parseEntries(reply);
/** The first folder whose index.html is a file, or null. */
export function detectRoot(sizes);
/** The first `mentions` names: base names of the changed non-page files in the folder, sorted and deduplicated, at most 100. */
export function firstNames(changes, root);
/** Reads a `mentions` reply into repository paths, dropping a commit's `<hash>:` prefix; throws naming what was expected. */
export function parseMentions(reply, hash);
/** The second names: base names of the non-page files among the first call's, not searched yet, sorted. */
export function secondNames(files, first);
/** The pages a selection affects, in the picker's order. */
export function affectedPages(changes, root, { first, second });
/** The address a selection opens at. */
export function startAddress(pages, { current, lastViewed });
```

- **`previewSides(shown)`.** `shown` is `{ view: 'commit', commit, parent }`, `{ view: 'uncommitted', base }` or `{ view: 'range', base, head }`, as `main.js` holds them.
  - A parent of `empty`, or a `base` of null for the uncommitted changes, gives no Before side.
  - The uncommitted changes, and a range whose `head` is null, have the working tree as After.
- **`siteHost`.**
  - A commit's hash is used as it is. The working tree is `w` and the generation.
  - The folder is `r` and the lowercase hex of its UTF-8 bytes, with `''` for the top level.
  - The tests use step 1's examples and check the same strings.
- **`previewURL`** is `heres-site://<host><address>`, where `address` starts with `/`.
- **`pageAddress`:**

  | Repository path | Folder | Address |
  |---|---|---|
  | `index.html` | `''` | `/` |
  | `about/index.html` | `''` | `/about/` |
  | `plans.html` | `''` | `/plans.html` |
  | `docs/café menu.html` | `docs` | `/caf%C3%A9%20menu.html` |
  | `README.md` | `docs` | null |

- **`addressPath`** inverts it, after dropping `?…` and `#…`. `/` and a trailing `/` give that folder's `index.html`. An address with a malformed escape gives null. The picker compares addresses this way, so `/plans.html?x=1#top` is `plans.html`'s page.
- **`parseEntries`.**
  - It reads `entries` (`<mode> <type> <id> <size>\t<path>`, each ending in NUL) or `working` (`<size>\t<path>`, each ending in NUL).
  - Only regular files' sizes are kept: modes `100644` and `100755`, type `blob`.
  - Anything else malformed throws: `parseEntries: expected …, got …`.
- **`entriesPaths(chosen)`** gives `index.html`, `docs/index.html`, `public/index.html` and `site/index.html`, then `<chosen>/index.html` when `chosen` is a folder outside that list. With `chosen` null it gives the four, as step 1 records them.
- **`detectRoot`** follows `SITE_FOLDERS`' order.
- **`firstNames`:**
  - A change counts when its path or old path is in the folder.
  - Its base names, new and old, count when they aren't `.html` or `.htm`, ignoring case.
  - They're sorted by UTF-16 code units, as `Array.prototype.sort` does, which is the order step 1's recorder uses.
- **`parseMentions`** reads NUL-ended entries. It throws when one at a commit lacks the `<hash>:` prefix.
- **`affectedPages`.** It follows the summary's numbered rule.
  - `first` and `second` are the parsed `mentions` paths, or null when that call wasn't made.
  - Reasons: an added page is `new`, a deleted one `removed`, another changed one `changed`, and a page found by `mentions` `uses`.
  - Renames list the new path. A page both changed and found is listed once, as changed.
  - Order: the changed group, then the `uses` group. Within each, the folder's `index.html` comes first, then the files pane's order (`buildTree`'s walk, as `changes-scroll.js`'s `sections` uses).
- **`startAddress`:** the first page's address; else `current` when it isn't null; else `lastViewed` when it starts with `/`; else `/`.

```js
const sizes = parseEntries(await bridge.request('entries', { hash: sides.after.hash, paths: entriesPaths(chosen) }));
const root = chosen ?? detectRoot(sizes);
```

### The catalog

- `ToolCatalog.tools` gains `Tool(id: "sitePreview", region: .fileViews)` after `svgCompare`.
- Engineering already leaves every File views switch off.
- Product's switches take the File views except `sitePreview` until step 5 turns it on.

| Where | Text |
|---|---|
| `TOOL_NAMES.sitePreview` | Website preview |
| Its description | A site's pages before and after what's selected, from the folder holding its index.html, in place of the changes. |

Settings' rows come from the `modes` reply, so the switch shows in File views with no change to the Settings page.

## Verification

- `node --test web/test/site-preview.test.js`:
  - **`previewSides`:** each `shown` shape, a first version, an unborn HEAD, and ranges to a commit and to the working tree.
  - **Hosts and URLs:** step 1's examples, generation 0 and 12, a SHA-256 hash.
  - **Addresses:** each row of the table. `addressPath` of `/`, `/about/`, `/plans.html?x=1#top`, `/caf%C3%A9%20menu.html`, and a malformed escape.
  - **Parsing:** the website set's recorded `entries` replies at a commit and in the working tree; a symlink entry and a tree dropped; malformed outputs refused with their messages; `mentions` replies with and without the prefix, and an empty one.
  - **`entriesPaths`:** with no chosen folder, `docs`, `''` and `website`.
  - **Detection:** the top level, `docs` only, `public` and `site` both present, and none.
  - **Names:** a stylesheet and an image changed, a renamed script giving both names, pages left out, files outside the folder left out, uppercase `.HTML`, deduplication, and the cap at 100.
  - **Affected pages:** on the website set's recorded changes and `mentions` replies:
    - Make the footer smaller on phones: `/` and `/plans.html`, both `uses`;
    - Redesign the footer: `/footer.html`, changed;
    - Add the plans page: `/plans.html`, new;
    - the merge of `new-footer` against its first parent;
    - the uncommitted changes: `/plans.html`, changed.

    Also a page both changed and found, listed once, and a removed page.
  - **`startAddress`:** each fallback.
- `node --test web/test/modes-model.test.js`: File views' rows include Website preview with its description.
- `swift test --filter ModesTests`: the catalog's order. Engineering's and Product's switches both leave `sitePreview` off.
- `swift run make-fixtures`: only `modes.json` changes.
- **Mock-mode review** of `settings.html?mock`: Website preview under File views, off in both modes, with its description; turning it on marks it Changed.

## Tests changed

| Test | Change | Reason |
|---|---|---|
| `ModesTests.swift` `theToolsAreTheCatalogsInDisplayOrder` | Expects `sitePreview` after `svgCompare` | The catalog is extended |
| `ModesTests.swift` `productHasItsDefaultSwitches` | Expects `sitePreview` off | It starts off; step 5 turns it on |
| `modes-model.test.js` "modeRows heads File views after Changes and describes its switches" | Adds Website preview's row | Same |

## Left to later steps

The view that uses the model: step 3. Product's default: step 5.
