# Step 4 — Parsers and graph layout

## Goal

Pure JS modules that turn the bridge's raw git output into data, and lay out the commit graph. Everything the views draw comes from these.

## Files affected

- `web/js/parse.js` — `parseRefs`, `parseLog`, `parseCommit`, `parseChanges`, `parseBlobs`.
- `web/js/graph.js` — `layoutGraph`.
- `web/test/parse.test.js` — parser tests on `scripted.json`.
- `web/test/graph.test.js` — layout cases and the connectivity check.
- `web/test/graph-bench.test.js` — the 50,000-commit benchmark.

## Change surface

**Data** (JSDoc typedefs in `parse.js`).
```js
/** @typedef {{ name: string, short: string, kind: 'branch'|'remote'|'tag', hash: string, current: boolean }} Ref */
/** @typedef {{ hash: string|null, ref: string|null }} Head */
/** @typedef {{ hash: string, parents: string[], author: string, email: string, time: number, subject: string }} Commit */
/** @typedef {{ hash: string, parents: string[], author: string, authorEmail: string, authorTime: number,
               committer: string, committerEmail: string, committerTime: number, message: string }} CommitDetails */
/** @typedef {{ status: 'A'|'M'|'D'|'R'|'C'|'T', path: string, oldPath: string|null, similarity: number|null,
               oldMode: string, newMode: string, oldBlob: string, newBlob: string, added: number|null, deleted: number|null }} Change */
/** @typedef {{ id: string, type: string, size: number, lfs: { oid: string, size: number }|null }} BlobInfo */
```
`added` and `deleted` are `null` for binary files. `hash` of a tag ref is the peeled commit for annotated tags.

**Parsers**
```js
export function parseRefs(data)     // { forEachRef, head } → { refs: Ref[], head: Head }
export function parseLog(data)      // { log, limit } → { commits: Commit[], truncated: boolean }
export function parseCommit(data)   // { show } → CommitDetails
export function parseChanges(data)  // { diffTree } → Change[]
export function parseBlobs(data)    // { check, small } → Map<string, BlobInfo>

const { commits, truncated } = parseLog(await bridge.request('log', { scope: 'all' }));
```
- `parseRefs` skips symbolic refs (`origin/HEAD`). `short` drops `refs/heads/`, `refs/remotes/`, `refs/tags/`. `current` marks the branch `%(HEAD)` flags. `head.ref` is `null` when detached or unborn.
- `parseLog` reads groups of 6 NUL-separated fields. With more than `limit` commits it keeps the first `limit` and sets `truncated`.
- `parseChanges` reads the `--raw` entries, then the `--numstat` entries (renames and copies there carry an empty path followed by the two paths), and joins them by path. Rename and copy similarity comes from the status score (`R087` → 87).
- `parseBlobs` marks a blob as LFS when its content starts with `version https://git-lfs.github.com/spec/v1` and holds `oid sha256:<hex>` and `size <n>`.
- Malformed input (a field count that doesn't divide, an unknown status letter, a missing numstat entry) throws an `Error` naming the parser and what it expected.

**Layout**
```js
/** @typedef {{ lane: number, color: number }} Node */
/** @typedef {{ from: number, to: number, color: number }} Edge */
export function layoutGraph(commits)  // → { nodes: Node[], edges: Edge[][], tails: Edge[], width: number }

const graph = layoutGraph(commits);
```
`nodes[i]` is commit `i`'s lane and colour. `edges[i]` are the lines from row `i`'s centre to row `i + 1`'s centre (`from` lane to `to` lane). `tails` are lanes still open after the last row, drawn to the bottom edge. `width` is the largest lane count used. `color` is an index the view maps to a palette.

The algorithm is the decision:
1. Walk the commits in the given (topological) order, keeping an array of slots; each slot is empty or waits for one hash and has a colour.
2. For commit `c`, find the slots waiting for `c`. If none, `c` is a branch tip: it takes the first empty slot (or a new one at the end) with the next colour.
3. `c`'s lane is the lowest-index slot waiting for it, and its colour is that slot's. Every other slot waiting for `c` ends at `c` and becomes empty after this row.
4. `c`'s slot now waits for `c`'s first parent and keeps its colour. A root commit empties its slot.
5. Each further parent: when a slot already waits for it, `c` draws an edge into that slot; otherwise the parent takes the first empty slot (or a new one) with the next colour.
6. The edges from row `i` to row `i + 1`: every slot active after row `i` goes from its index to its own index, except that slots waiting for commit `i + 1` go to commit `i + 1`'s lane, and `c`'s edges into parent slots go from `c`'s lane to those slots.
7. Slots never move sideways; a freed slot is reused by the next new lane.
8. Slots still waiting after the last row become `tails`.

## Verification

- `node --test web/test/parse.test.js`, on `scripted.json`:
  - `parseLog`: the commit count of the scripted history; "Initial commit" has no parents; "Merge feature/a" has 2, "Octopus merge" 4; "Café ☕" and the empty-message commit decode exactly; a truncated input with `limit` 3 keeps 3 and sets `truncated`.
  - `parseRefs`: `main` is `current`; `origin/HEAD` is skipped; `v1.0` resolves to the commit, not the tag object; `origin/main` is a `remote`.
  - `parseChanges`: "Rename util" gives `R` with `oldPath` `src/util.txt`; "Copy main" gives `C`; "Delete docs" gives `D`; "Make script executable" gives `M` with modes `100644` → `100755` and 0/0 lines; "Binary and LFS" gives `null` counts for `assets/logo.png`; "Café ☕" gives the path `données/naïve.txt`; "Merge feature/a" against each parent gives different change lists.
  - `parseBlobs`: the "Update LFS" pointer gives `lfs.size` 23456; `assets/logo.png` gives no `lfs`.
  - Each malformed-input case throws, naming what was expected.
- `node --test web/test/graph.test.js`, with hand-written commit lists and expected lanes worked out by hand:
  - linear history stays in lane 0, one colour;
  - a fork and merge: the merge parent opens lane 1 with a new colour and rejoins lane 0 at the fork point;
  - an octopus merge opens two extra lanes;
  - two tips sharing a parent converge at it;
  - a freed lane is reused by the next tip;
  - a parent outside the list becomes a tail;
  - the first-parent chain keeps its colour.
  - Connectivity, on the scripted log and the criss-cross case: for every commit and each parent in the list, the edges form a path from the commit's lane to the parent's lane.
- `node --test web/test/graph-bench.test.js`: `layoutGraph` on 50,000 generated commits (about 10 concurrent branches with periodic merges, built from a fixed seed) finishes in under 300 ms and passes the connectivity check.
