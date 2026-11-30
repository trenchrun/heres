# Step 5 — Log view

## Goal

The window's main pane: the commit list with the graph, ref labels, the branch scope selector and search, loaded through the bridge and kept current on refresh.

## Files affected

- `web/index.html` — the page skeleton: toolbar (scope selector, search), log pane, and empty placeholders for the details, files and diff panes (filled in steps 6 and 7).
- `web/css/app.css` — theme variables for light and dark, the lane palette, the log pane.
- `web/js/main.js` — app state: loads repo info, refs and log; handles scope, search, selection and refresh.
- `web/js/log-view.js` — the virtualized list and canvas graph.
- `web/js/filter.js` — `filterCommits`, `scopeOptions`.
- `web/js/format.js` — `formatDate`, `shortHash`.
- `web/test/filter.test.js`, `web/test/format.test.js` — tests.

## Change surface

**Pure helpers**
```js
export function filterCommits(commits, query)  // → indices of matching commits
export function scopeOptions(refs)              // → [{ value, label, group }], in display order
export function formatDate(timeSeconds, nowMs, { locale, timeZone })  // → string
export function shortHash(hash)                 // → first 8 characters

const visible = filterCommits(commits, searchInput.value);
```
- `filterCommits`: case-insensitive substring match on subject, author name and email; a query of 4 or more hex characters also matches hash prefixes. A blank query matches everything.
- `scopeOptions`: "All branches" (`all`), "HEAD" (`head`), then local branches, then remote branches, each group sorted by name; tags are not scopes.
- `formatDate`: the same calendar day as now → `Today HH:mm`; the day before → `Yesterday HH:mm`; otherwise the locale's short date and time. Days are computed in `timeZone`.

**Log view**
```js
export function createLogView(root, { onSelect })
// → { setData({ commits, graph, refs, head, truncated }), setFilter(indices|null), select(hash), selected(), focus() }

const log = createLogView(document.querySelector('#log'), { onSelect: (hash) => showCommit(hash) });
```
States:
- **Loading:** a loading indicator until the first log arrives.
- **Error:** the error's message and a Retry button that reloads.
- **No commits:** "No commits yet" when `repoInfo.hasCommits` is false.
- **Loaded:** one row per commit: graph cell, ref labels, subject, author, date, short hash. Only rows in view (plus a margin) exist in the DOM; the graph for those rows is drawn on one canvas at the device pixel ratio, redrawn on scroll in the next animation frame. Ref labels distinguish the current branch, other local branches, remote branches and tags by shape as well as colour. When `truncated`, a banner says only the newest 50,000 commits are shown.
- **Filtered:** only matching rows, without graph lines (a node dot only). "No matching commits" when none match.

Behaviour:
- Click selects a row. ↑/↓, Page Up/Page Down, Home/End move the selection and keep it in view. Selection calls `onSelect` with the hash.
- On first load the HEAD commit is selected and scrolled into view.
- The scope selector reloads the log for the chosen scope and stores it in the repo prefs (`scope`); a stored scope whose ref no longer exists falls back to `all`.
- Search filters as you type. ⌘F (keydown, and the `focusSearch` command event) focuses it; Esc clears it and returns focus to the list.

**Refresh** (`refresh` event): reload refs and log for the current scope. When both raw outputs equal the previous ones, nothing changes. Otherwise re-layout, keep the selected commit when it still exists, and keep the scroll position anchored to it.

## Verification

- `node --test web/test/filter.test.js`: subject, author and email matches ignore case; a hex query matches a hash prefix; a 3-character hex query doesn't match hashes; a blank query matches all; `scopeOptions` orders All, HEAD, local, remote, and leaves out tags.
- `node --test web/test/format.test.js` (locale `en-US`, time zone `UTC`, fixed now): the same day gives "Today", the day before gives "Yesterday", two days before gives the date; a time just after midnight in the zone counts as that day.
- Mock-mode review (`scripts/dev.sh`, `?mock`): the scripted history shows the octopus and criss-cross merges, every ref kind, and filtering. A recording of ebbfall (`swift run make-fixtures --from ~/Projects/ebbfall`, then `?mock=ebbfall`) shows scrolling and selection on a real history.
