# Step 2: The model and the `nextsite` set

## Goal

The pure decisions of a site that runs from a server: files or server, which server, whether the shown place is what it runs, which pages changed, and when to reload. Also the `nextsite` mock set that the next steps show.

## Files affected

| File | Change |
|---|---|
| `web/js/site-source.js` | New |
| `web/js/site-routes.js` | New |
| `web/js/site-preview.js` | `entries` asks for `package.json`; a server's side, its URLs and frames; servers in the folder menu |
| `web/test/site-source.test.js` | New |
| `web/test/site-routes.test.js` | New |
| `web/test/site-preview.test.js` | The added cases |
| `Sources/RepoBuilder/NextSiteRepo.swift` | New: the set's repo |
| `Sources/make-fixtures/main.swift` | `recordNextSite()`, `package.json` in the site reads, the usage text |
| `web/test/fixtures/nextsite.json` | New, written by `make-fixtures` |
| `web/test/fixtures/website.json` | Rewritten: its `entries` requests list more paths |
| `web/js/bridge.js` | Knows the `nextsite` set |
| `docs/development.md` | The set |

## Change surface

### `site-source.js`

```js
/** @typedef {{ name: string|null, origin: string, state: 'running'|'notRunning'|'otherWorktree'|'elsewhere', place: string|null,
             html: boolean|null, instance: string|null }} Server */
/** @typedef {{ kind: 'automatic' } | { kind: 'folder', folder: string } | { kind: 'server', key: string }} Choice */
/** @typedef {'next'|'nuxt'|'astro'|'sveltekit'} Framework */

export function parseServers(reply)                          // { servers: Server[], problem: string|null }; throws naming what was expected
export function serverKey(server)                            // 'name:<name>', else 'port:<port>'
export function siteChoice({ siteRoot, siteServer })         // Choice; malformed values read as automatic
export function choicePrefs(choice)                          // { siteRoot, siteServer }, one or both null
export function packagePath(root)                            // where a site folder's package.json is; null root: the top level
export function parsePackage(text)                           // { built: boolean, framework: Framework|null }
export function siteSource({ choice, root, built, servers }) // 'files' | 'server' | 'none'; servers null while not looked up
export function pickServer(servers, choice)                  // Server | null
export function isLive(shown, { newest, unchanged })         // whether the working files are what's shown
export function reloadsPage({ updatesItself, changedAt, lastActivity, load })
```

Example call site:

```js
const source = siteSource({ choice, root, built: pack.built, servers: found?.servers ?? null });
```

- **`packagePath`:** the folder's own `package.json`; the top level's for `public`, whose `index.html` is a template there.
- **`parsePackage`:**
  - `built` is a non-empty `dev` or `build` in `scripts`.
  - The framework is the first of `next`, `nuxt`, `astro` and `@sveltejs/kit` in `dependencies` or `devDependencies`.
  - Text that isn't a JSON object, as while an agent edits it, reads as not built with no framework.
- **`siteSource`:** a folder choice gives files and a server choice gives the server. Automatic follows the summary's rule under Scope, Files or server. A known server is any in the reply, whatever its state.
- **`pickServer`:** the summary's [Picking the server](summary.md#picking-the-server).
- **`isLive`:** true for the uncommitted changes, for a range whose head is null, and for a commit equal to `newest` while `unchanged`.
- **`reloadsPage`:** rules 1 and 2 of [The reload rule](summary.md#the-reload-rule). `changedAt` and `load`'s `started` and `finished` are in milliseconds, `lastActivity` in whole seconds or null, so it's compared with `started` in whole seconds. A page still loading isn't reloaded.

### `site-routes.js`

```js
/** The changed pages whose address their file names give, in the picker's order; `folder` is the project's, '' for the top level. */
export function routePages(changes, folder, framework)       // Page[] of site-preview.js
```

| Framework | Page files | Left out |
|---|---|---|
| Next.js, app | `app/` or `src/app/`, `**/page.{js,jsx,ts,tsx,md,mdx}` | `@slot`, `_private` and `(.)` intercepting folders |
| Next.js, pages | `pages/` or `src/pages/`, `**/*.{js,jsx,ts,tsx,md,mdx}` | `api/`, `_app`, `_document`, `_error`, `404`, `500` |
| Nuxt | `pages/` or `app/pages/`, `**/*.vue` | — |
| Astro | `src/pages/**/*.{astro,md,mdx,html}` | names starting with `_` |
| SvelteKit | `src/routes/**/+page.{svelte,md,js,ts}` and `+page.server.{js,ts}` | — |

- `(group)` folders of Next.js, Nuxt and SvelteKit are dropped from the address. `index` is its folder's address.
- A path with a `[parameter]` is left out.
- Reasons are Changed, New and Removed, by the change's status. Several files of one page give one entry: New or Removed only when its main page file is.
- Home first, then by address. A null framework gives none.

### `site-preview.js`

- `entriesPaths` also asks for each folder's `package.json` and the top level's, once each.
- A side may be `{ origin: string }`, the server's. `previewURL` then joins the origin and the address, and `framesRequest` gives an After frame alone, whatever the layout.
- `folderMenu(sizes, choice, { servers, source })` adds an item of kind `server` for each `running` or `elsewhere` server, after the folders and before Other Folder…. Its automatic item carries which source Automatic gives.

### The `nextsite` set

```swift
/// The repo the `nextsite` web fixtures are recorded from: a pet insurance site built with Next.js, edited by its owner and by Claude.
/// Later tests find its commits by subject, so the subjects are part of its contract.
public enum NextSiteRepo {
    public static func make() throws -> RepoBuilder
}
```

Built as `AppRepo` is, with the same owner and trailer.

| Commit | Author | Changes |
|---|---|---|
| Start the site | you | `package.json` with `next` and a `dev` script, `.claude/launch.json` naming "web" on port 3000, `.gitignore`, `app/layout.tsx`, `app/page.tsx`, `app/pricing/page.tsx`, `app/globals.css` |
| Add an about page | Claude | `app/(info)/about/page.tsx`, and a link in the layout |
| Clearer prices | Claude | `app/pricing/page.tsx`, `app/claims/[id]/page.tsx` added |

Uncommitted after them: `app/page.tsx` edited, `app/contact/page.tsx` untracked.

`recordNextSite()` records what `recordData()` does, plus the site reads and `package.json`'s content at each version and in the working tree.

## Verification

- `node --test web/test/site-source.test.js web/test/site-routes.test.js web/test/site-preview.test.js`, then the whole web suite:
  - files or server: each row of the rule, a Vite project, a plain site with a server running, a `docs` site beside a top-level `package.json` with a `build` script, which stays files;
  - the pick: a choice in use, a choice that moved port, `elsewhere` only when chosen, `otherWorktree` never, each `html` rank;
  - reloading: an ignored file's change, a change during a load, within a second of it, and after; a page that updates itself;
  - each framework's addresses, groups, parameters and left-out files, and the `nextsite` set's changes at every version;
  - malformed replies throw naming what was expected.
- `swift run make-fixtures`: `nextsite.json` is new, and in `website.json` only the `entries` requests differ.

## Left to later steps

`?mock=nextsite` shows today's view until step 3.
