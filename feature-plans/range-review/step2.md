# Step 2 — The page's data

## Goal

The fixtures hold three ranges recorded from the scripted repo:
- a commit range;
- a working-tree range;
- an empty range.

The page's pure modules hold the logic the range view needs:
- the working-tree list against a base;
- the toolbar's label and badge;
- the details summary;
- Follow HEAD's rule while a range's combined changes show.

Mock mode can take a range target.

## Files affected

- `Sources/make-fixtures/main.swift`: records the three ranges. The changes, diffs and blobs recording that `recordCommit` does for each parent is shared with the commit range's recording.
- `web/test/fixtures/scripted.json`: regenerated. Entries are only added.
- `web/js/parse.js`: `parseUncommitted` with `treeDiff`.
- `web/js/range.js` (new): `rangeToggle` and `rangeSummary`.
- `web/js/navigate.js`: `followTarget` holds still while a range's combined changes show.
- `web/js/bridge.js`: the mock's `base` navigation parameter; `?clean` applies only to `uncommitted` requests without a base.
- `web/test/helpers.js`: `recordedUncommitted` takes an optional base.
- `web/test/parse.test.js`, `web/test/range.test.js` (new), `web/test/navigate.test.js`, `web/test/bridge.test.js`: the tests below.

## Change surface

### Fixtures

`make-fixtures` finds "Rename util" (tag `v0.1`) and main's tip, "Empty commit", by subject in the `log {scope: "all"}` reply. It records:

1. **Commit range** from "Rename util" to main's tip:
   - `log {scope: "range", base, head}`;
   - `changes {hash: tip, parent: base}`;
   - each change's `fileDiff` and `blobs`, as `recordCommit` records them for a parent.
2. **Working-tree range** from "Rename util":
   - `log {scope: "range", base}`;
   - `uncommitted {base}`;
   - each diff-index entry's `uncommittedDiff {parent: base, path, oldPath?}`, and its old blob's `blobs`, as `recordUncommitted` records them for HEAD.
   - The untracked files' `untrackedDiff` replies are already recorded.
3. **Empty range** from main's tip to itself: `log {scope: "range", base: tip, head: tip}` and `changes {hash: tip, parent: tip}`.

### `parseUncommitted`

```js
/** Merges `status` and `diffIndex` into the changes against `head`, or, given `treeDiff`, against the request's base. */
export function parseUncommitted({ head, status, diffIndex, treeDiff })
```

- **Without `treeDiff`:** the rule and the result are unchanged.
- **With `treeDiff`** (each path followed by NUL):
  1. Read status's tracked (`1` and `u`) and untracked paths, and the conflicted ones, as today.
  2. Keep each diff-index entry whose path status lists as tracked, or `treeDiff` lists, and that has a numstat entry.
  3. Append status's untracked paths, as today.
- It returns `{ head, changes }` in today's shape. `conflicted` is set as today.
- A `treeDiff` that doesn't end in NUL throws an error naming `parseUncommitted` and the NUL-terminated paths it expected.

### `range.js`

```js
/** The range toggle's label (its ends), badge (the commit count) and tooltip (full hashes); a null head is the working tree. */
export function rangeToggle({ base, head, refs, count, truncated })

/** The details pane's lines for a range's combined changes: where it runs from and to, and its counts. */
export function rangeSummary({ base, head, refs, count, truncated, changes })
```

- **Inputs:**
  - `base` and `head` are full hashes, and `head` is null for the working tree.
  - `refs` is `parseRefs(...).refs`.
  - `count` is the number of commits in the range's log, null while it loads.
  - `truncated` says the log hit the commit cap.
  - `changes` are the combined changes, null while they load.
- **Naming an end:**
  - Its name is the short name of a ref pointing at it: the checked-out branch first, then local branches, remote branches and tags, as the log's labels order them. Without one, it is the short hash.
  - In the summary, an end is its short hash followed by every ref name pointing at it.
- **`rangeToggle`:**
  - `label`: `<base name> → <head name>`, with "working tree" for a null head.
  - `badge`: the count, `50,000+` when truncated, or empty while `count` is null.
  - `title`: both full hashes, or the base's and "the working tree".
- **`rangeSummary`** returns `{ ends, counts }`:
  - `ends`: "From <base> to <head>", or "From <base> to the working tree".
  - `counts`:
    - "N commits · M changed files", with singular forms for one.
    - Truncated counts read "More than 50,000 commits".
    - "No changes" replaces the file count when there are none.
    - Untracked and conflicted counts follow, as in `uncommittedSummary`, when the changes have them.

```js
const { label, badge, title } = rangeToggle({ base: range.base, head: range.head, refs: state.refs.refs, count, truncated });
```

### `followTarget`

```js
export function followTarget({ enabled, previousHead, head, isLoaded, rangeShown = false })
```

- It returns null while `rangeShown` is true, which means a range's combined changes show. Otherwise it decides as today.

### Mock bridge

- `?navigate=<hash>&base=<hash>` makes `takeNavigation` return `{commit, base, file?, lines?}`.
- `?navigate=uncommitted&base=<hash>` makes it return `{uncommitted: true, base, file?, lines?}`.
- A `base` that isn't a full hash fails with `invalidRequest`, "Invalid base: expected a full hash of 40 or 64 lowercase hexadecimal characters."
- `?clean` empties only `uncommitted` replies requested without a base.

## Verification

Tests to add:

- **`parse.test.js`:**
  - The recorded working-tree range against "Rename util":
    - `README.md`, whose mode the working tree reverted to the base's, isn't listed, though it is against HEAD.
    - `big.txt`, touched and added since the base, is listed with its line counts, though status doesn't list it.
    - `c.txt` and `d.txt`, which the base lacks and the working tree deletes, aren't listed.
    - `b.txt` is listed as conflicted.
    - The untracked files are those listed against HEAD.
  - Inline cases:
    - A touched entry without numstat that neither list names is left out.
    - A mode-only entry (`0 0`) whose path only `treeDiff` lists is kept.
    - A `treeDiff` without its final NUL is rejected with the expected-format error.
- **`range.test.js`:**
  - The label of the recorded commit range is `v0.1 → main`, and of the working-tree range `v0.1 → working tree`.
  - An end without refs shows its short hash.
  - With a branch and a tag at one end, the branch comes first.
  - The badge is empty while loading and `50,000+` when truncated.
  - The summary's ends list every ref at each end.
  - The counts cover singular and plural, "No changes", truncation, and untracked and conflicted counts.
- **`navigate.test.js`:** `followTarget` returns null with `rangeShown` even when HEAD moved to a loaded commit.
- **`bridge.test.js`:**
  - Mock `takeNavigation` with `base`, for a commit and for `uncommitted`, with a file and lines.
  - A malformed `base` fails naming `base`.
  - `?clean` empties `uncommitted` without a base and replays the recorded reply with one.

Commands:
- `swift run make-fixtures`. Comparing `web/test/fixtures/scripted.json` with its committed version (`git diff`) shows only added requests: no recorded reply changed.
- `node --test 'web/test/**/*.test.js'`.

## Left to later steps

- Using these modules and fixtures in the page: step 3.
