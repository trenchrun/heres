# Step 1: Navigation and Follow HEAD in the web UI

## Goal

The page can be told to show a commit, and optionally a file in it, and gets a Follow HEAD toggle. Both work in mock mode, before Swift sends anything.

## Files affected

- `web/js/navigate.js` (new): pure decisions for a navigation target and for Follow HEAD.
- `web/test/navigate.test.js` (new): their tests.
- `web/js/file-tree.js`: `findChange`, matching a path against a change's new or old path.
- `web/test/file-tree.test.js`: `findChange` cases.
- `web/js/files-view.js`: `setChanges` takes a preferred path.
- `web/js/main.js`: takes pending navigations at start-up and on `navigate` events, runs them, and runs Follow HEAD on each load.
- `web/js/bridge.js`: the mock transport answers `takeNavigation` from the page URL.
- `web/test/bridge.test.js`: mock `takeNavigation` cases.
- `web/index.html`, `web/css/app.css`: the Follow HEAD toggle in the toolbar.

## Change surface

### Bridge contract (Swift implements it in step 2)

- Request `takeNavigation`, no params. Reply data: `{ commit: string, file?: string }` (a full hash and a repo-relative path), or `{}` when nothing is pending. Taking it clears it.
- Event `{ type: 'navigate' }`: a navigation is pending. The page answers by calling `takeNavigation`.

### `navigate.js`

```js
/** Decides the next move to show a commit: select it (clearing a filter that hides it), widen the scope to all branches, or report it missing. */
export function navigationStep(hash, { isLoaded, scope, isFilteredOut }) // → { kind: 'select', clearFilter: boolean } | { kind: 'widen' } | { kind: 'missing' }

/** Returns the commit Follow HEAD selects after a load, or null. */
export function followTarget({ enabled, previousHead, head, isLoaded }) // → string | null
```

`navigationStep` rules:
1. Loaded → `select`. `clearFilter` is true when the active filter hides it.
2. Not loaded and the scope isn't `all` → `widen`.
3. Not loaded with scope `all` → `missing`.

`followTarget` returns `head` only when all of these hold: enabled, `previousHead` isn't null (no jump when the window first loads), `head` differs from `previousHead`, and `head` is loaded.

Call site: `const step = navigationStep(target.commit, { isLoaded: (h) => state.byHash.has(h), scope: state.scope, isFilteredOut });`

### `file-tree.js`

`export function findChange(changes, path)`: returns the change whose `path` or `oldPath` equals `path`, else null. A new path wins over another change's old path.

### `files-view.js`

`setChanges(changes, index, preferred = null)`. With `preferred`, it selects `findChange(changes, preferred)`, and returns false when that is null (it then falls back to the previous path, then to the first file). Without it, behaviour is unchanged. `select(path)` also uses `findChange`.

### `main.js` behaviour

- **Navigation.** After the first load, and on each `navigate` event once ready, call `takeNavigation`. When it returns a commit:
  1. Run `navigationStep`.
  2. `widen`: switch the scope to `all` and save it as the scope menu does, reload, then decide again.
  3. `select`: clear the search if asked, select the commit with `log.select`, and focus the log.
  4. `missing`: show a notice: "Commit <short hash> isn't in the loaded history: no branch or tag reaches it, or it's past the commit limit."
  5. With a file, the commit's changes load with the file as `preferred`. When it isn't found, show a notice: "<path> isn't changed in <short hash>."
  6. A failing `takeNavigation` shows its error in the notice.
- **Follow HEAD.** Repo pref `followHead` (boolean, absent = off), toggled by a checkbox labelled "Follow HEAD" after the scope menu.
  - After each load, select `followTarget(...)`, clearing a search that hides it.
  - Turning the toggle on selects HEAD at once when it is loaded.
  - Toggling saves the pref; a save failure shows in the notice, like the other prefs.
  - The previous HEAD is the `head.hash` of the last load.

### Mock bridge

- `?mock&navigate=<hash>[&file=<path>]`: the first `takeNavigation` returns that target, and later calls return `{}`.
- Without `navigate`, it returns `{}`.
- `setPrefs` already keeps `followHead`.

## Verification

- `node --test web/test/navigate.test.js web/test/file-tree.test.js web/test/bridge.test.js`, then the whole web suite.
  - `navigationStep`: loaded and visible, loaded but filtered out, not loaded in a branch scope, not loaded in all.
  - `followTarget`: disabled, first load, unchanged HEAD, HEAD moved to a loaded commit, HEAD moved to an unloaded commit, unborn HEAD (null).
  - `findChange`: new path, old path of a rename, a path that is both one change's old path and another's new path, no match.
  - Mock `takeNavigation`: returns the URL's target once, then `{}`, and `{}` without the param.
- Mock-mode review (`scripts/dev.sh`, scripted fixtures; take hashes from `web/test/fixtures/scripted.json` by subject):
  1. Scope set to HEAD, `?mock&navigate=<"Work on x">`: the scope switches to all branches and "Work on x" is selected.
  2. `?mock&navigate=<"Rename util">&file=src/util.txt`: the rename is selected through its old path.
  3. `?mock&navigate=<"Add feature A">&file=src/app/main.txt`: the commit is selected and the not-changed notice shows.
  4. A search typed before reloading with `navigate`: the search clears when it hides the target.
  5. `?mock&navigate=` plus a hash not in the fixtures: the missing notice.
  6. Follow HEAD: select an old commit, turn the toggle on, and HEAD ("Delete docs") is selected. Reload the page and the toggle is still on.
