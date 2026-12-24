# Step 2: The tool and the model

## Goal

The Version pictures switch exists in Settings, and pure modules decide which pages to take and what each side shows. The `nextsite` set has pictures to test them on.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/Modes.swift` | `sitePictures`, after `sitePreview` in File views |
| `web/js/tools.js` | Its name |
| `web/js/modes-model.js` | Its description |
| `web/js/site-pictures.js` | New: the model |
| `web/js/site-routes.js` | All of a site's pages, and the folders they're in |
| `Sources/make-fixtures/main.swift` | Records the pictures and `siteFiles` of `nextsite` |
| `web/test/fixtures/nextsite.json`, `web/test/fixtures/modes.json` | Recorded again |
| `Tests/GitCoreTests/ModesTests.swift` | The tool's place and defaults |
| `web/test/tools.test.js`, `web/test/modes-model.test.js`, `web/test/bridge.test.js` | The tool in their lists |
| `web/test/site-pictures.test.js` | New |
| `web/test/site-routes.test.js` | All pages |
| `docs/development.md` | What the `nextsite` set records |

## Change surface

### The tool

- Id `sitePictures`, name "Version pictures", on in Product mode, off in Engineering mode.
- Description: "Pictures of up to 10 pages of a site that needs a server, taken from it after each version, so earlier versions show too. Works with Website preview on."

### Pages by file name

```js
/** The folders a framework's page files are in, for a project's folder; none for no known framework. */
export function pageFolders(folder, framework)

/** The addresses the file names of a site's pages give, sorted, '/' first. */
export function routeAddresses(paths, folder, framework)
```

Both use the routes `routePages` uses, with its exclusions. Data files without a page of their own don't make a page.

### The model

```js
/** @typedef {{ address: string, takenAt: number, cut: number[] }} Picture */

/** Reads a `sitePictures` reply; throws naming what was expected. */
export function parsePictures(reply)

/** Reads a `siteFiles` reply into paths; throws naming what was expected. */
export function parseFiles(reply)

/** The pages to take of a version, in order: at most 10 with those it has. */
export function wantedPages({ changed, viewed, all, pictures, tried })

/** The last 10 addresses viewed, with one added first, without its fragment. */
export function viewedPages(stored, address)

/** What a server site's sides show: 'live', 'pictures' or 'none', from whether it can show live and each version's pictures. */
export function pictureSides({ live, sides, before, after })

/** The picker's pages: the changed ones, then the others with a picture on either side. */
export function picturedPages(pages, before, after)
```

`wantedPages`, a decision:

1. Choose addresses in this order, without repeats: `/`, `changed`, `viewed`, `all`.
2. Leave out those in `pictures` and in `tried`.
3. Keep the first 10 less the number of `pictures`; none when that is 0 or less.
4. Order the result: changed pages, then the rest as chosen.

Addresses compare without fragments, and with their query. A stored `viewed` that isn't a list of addresses reads as empty.

`pictureSides`, by the first row that holds:

| When | After | Before |
|---|---|---|
| `live`: the files as they are now, and a server to show them | live | pictures when `before` has any, else null |
| `after` has pictures | pictures | pictures when `before` has any, else null |
| otherwise | `none` | — |

`live`'s side comes from `sides`, and a picture side is `{ pictures: hash }`.

### The fixture

`recordNextSite` keeps small generated pictures with GitCore's store, in a temporary folder, at fixed times, then records `sitePictures` for each version and `siteFiles` for the newest one.

- "Start the site": home and pricing.
- "Add an about page": home, pricing and about, about cut at 390.
- "Clearer prices": home and pricing, so about has no picture there.

## Verification

- `node --test`:
  - `wantedPages`: each group, repeats across groups, more than 10 changed pages keeping home, a version with 10 pictures, tried pages, a query and a fragment;
  - `viewedPages`: an address again, the 11th, malformed stored values;
  - `pictureSides`: each row, a first version, the working tree without a server;
  - `picturedPages`: order, and a page pictured on one side only;
  - `routeAddresses`: each framework, groups and parameters left out;
  - the parsers on the recorded fixture and on malformed replies.
- `swift test --filter ModesTests`, then `swift test`.
- `swift run make-fixtures`: only `nextsite.json` and `modes.json` change.
- Mock-mode review of the switch in both modes, in `settings.html?mock`.
