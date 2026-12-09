# Step 6: the timeline's model

## Goal

Pure modules turn the history the page already loads into the timeline:

- the main track, and drafts not yet combined as side tracks;
- combined drafts folded into the version that combined them, expandable;
- the folders' unsaved-changes cards;
- each card's who, when and summary;
- the columns.

Draft names come from a module that Plain status and the drafts switcher reuse in steps 9 and 10. No view yet.

## Files affected

| File | Change |
|---|---|
| `web/js/timeline.js` | New pure module: `mainBranch`, `whoMadeIt`, `combinedName`, `layoutTimeline` |
| `web/js/drafts.js` | New pure module: `draftWords`, `draftName` |
| `web/js/parse.js` | `parseOriginHead` |
| `web/js/words.js` | The timeline's and drafts' entries |
| `web/test/timeline.test.js`, `web/test/drafts.test.js` | New |
| `web/test/parse.test.js` | `parseOriginHead` |
| `web/test/helpers.js` | Takes `generatedHistory` from `graph-bench.test.js`, for both benchmarks |
| `web/test/graph-bench.test.js` | Imports `generatedHistory` |
| `web/test/timeline-bench.test.js` | New: the layout's time on 50,000 commits |

## Change surface

### `web/js/parse.js`

```js
/** The ref origin/HEAD points at, such as refs/remotes/origin/main, from the refs reply's for-each-ref output; null without one. */
export function parseOriginHead({ forEachRef });
```

### `web/js/drafts.js`

```js
/** A draft's words: a branch's last `/` part or a folder's name, a leading `worktree-` dropped, `-` and `_` as spaces; the name itself if nothing is left. */
export function draftWords(name);
/** A draft's name in the window's words: plain "Draft: new pricing page"; in git terms the branch's short name, or the folder marked detached. */
export function draftName({ branch, folder }, words);
```

### `web/js/timeline.js`

```js
/** The main track's branch: origin/HEAD's branch as a local branch when it exists, else that remote branch, else main, else master; null without one. */
export function mainBranch(refs, originHead); // → { ref, hash } | null

/** Who made a commit: its agents' names for an agent commit, else "You" when its email matches `userEmail` ignoring case, else its author. */
export function whoMadeIt(commit, agents, userEmail, words);

/** The draft a merge's subject names: Merge branch '<b>', Merge remote-tracking branch '<r>/<b>' or Merge pull request #<n> from <owner>/<b>; null otherwise. */
export function combinedName(subject);
```

```js
/** Lays out the timeline's tracks and cards in rows, and the columns they take. */
export function layoutTimeline(
  { commits, agents, refs, head, originHead, worktrees, root, userEmail, unsaved, expanded, range, target },
  words,
); // → { tracks: Track[], cards: Card[], columns: number, rows: Map<string, number>, folders: Map<string, string> }
// rows maps a hash to its card's row; folders maps each live worktree's path to its track's id
```

```js
const timeline = layoutTimeline({ ...history, unsaved: changesOf(overview, root, own), expanded: state.expanded, range: false, target: null }, state.words);
```

**Inputs:**

- `commits` and `agents` are the log's (`parseLog`, `logAgents`).
- `refs`, `head` and `originHead` come from the refs reply, and `worktrees` from `parseWorktrees`. `root` is the shown folder.
- `unsaved` lists folders with changes not saved as a version yet, `{ path, hash, count }`, as `changesOf` gives them.
- `expanded` holds the merges whose combined drafts show.
- `range` is true while a range is open.
- `target` is a hash the timeline must hold, or null.

**Types:**

```js
/** @typedef {{ id: string, kind: 'main'|'draft'|'combined'|'range', name: string, ref: string|null, worktree: string|null,
               column: number, rows: [number, number], start: string|null, combinedBy: string|null }} Track */
// rows: the first and last row it spans, the row of the card it starts from included; start: that card's hash, or null
// combinedBy: for a worktree's draft whose HEAD is in a combined draft, the merge that combined it
/** @typedef {{ kind: 'version', hash: string, track: string, row: number, column: number, who: string, agents: Agent[], time: number,
               summary: string, combines: { name: string|null, count: number, expanded: boolean }|null, current: boolean,
               names: string[], tags: string[] }
            | { kind: 'unsaved', path: string, track: string, row: number, column: number, count: number }
            | { kind: 'pinned', hash: string, row: number, column: 0, who: string, agents: Agent[], time: number, summary: string }} Card */
```

- `current` marks the shown folder's HEAD.
- `names` lists drafts that claim nothing and have no folder, shown on their home card, except one named as the card's combined draft.
- `tags` lists the commit's tags.
- A combining card's `summary` is "Combined Draft: <name>" in plain words, or "Merged <branch>" in git terms, while its subject names a draft. Otherwise it's the subject.

### The layout (the decision)

1. **The main track's tip** is `mainBranch`'s commit, else HEAD's. The main track is its first-parent chain within the loaded commits. A parent outside the loaded commits ends the chain.
2. **Combined drafts.** Mark the main track as reached. Walk its merges from oldest to newest. Each merge claims the commits reachable from its parents after the first that nothing has reached yet, and marks them reached. Their number is the card's `count`.
3. **Drafts.** The candidates are the local branches other than the main track's, and linked worktrees on a detached HEAD, without bare, prunable or unborn ones. They're ordered by their tip's position in the log, newest first.
   - Each draft claims the unclaimed commits it reaches.
   - A draft checked out in a worktree knows that worktree.
   - **A draft that claims nothing** has a home card: its tip's card when the tip is shown, else the card of the merge whose combined draft holds the tip.
     - A branch's draft adds its name to its home card.
     - A worktree's draft is an empty track that starts at its home card. When its HEAD is in a combined draft, `combinedBy` names that merge.
     - A draft whose tip isn't loaded is left out.
4. **Where a track starts:** the card holding its oldest claimed commit's first parent, on the main track or another draft. A parent outside the loaded commits leaves `start` null.
5. **Rows**, in this order:
   1. a pinned card, when `target` is loaded but on no track;
   2. the unsaved cards, the shown folder's first, then in worktree list order;
   3. one card per shown commit, in log order.

   A shown commit is on the main track, a draft, or an expanded combined draft. A combined draft that isn't expanded takes no rows. A `target` inside a combined draft counts as expanded. Commits nothing claims, such as those only remote branches or tags reach, take no rows.
6. **Columns.** The main track takes column 0. Each other track takes the leftmost column that's free from its first row to its start's row, the tracks taken in order of their first row.
   - An expanded combined draft spans from its newest version to its start. Its last card connects to the merge that combined it.
   - **A folder's track** is its draft's track, which a worktree's draft always has. A folder without a draft, such as the main worktree on the main track's branch, is on the main track. Its unsaved card sits in that track.
7. **With `range` true:** one `range` track holds every commit in log order. There are no drafts, unsaved cards or combined drafts.
8. **Names:**
   - The main track is the main worktree's folder name in plain words, or its branch's short name in git terms.
   - A draft is `draftName` of its branch, or of its worktree's folder when it's detached.
   - A combined draft is `draftWords` of `combinedName`.

## Verification

- `node --test web/test/timeline.test.js web/test/drafts.test.js web/test/parse.test.js`, on small inline histories:
  - a linear history;
  - a draft forking and where it starts;
  - a combined draft by a merge: count, name and summary in both vocabularies, and one without a draft in its subject;
  - two merges where the later one reaches the earlier one's draft;
  - a merge of the main track into a draft that was later combined;
  - a squash merge as a plain version;
  - stacked drafts, where one claims and the other is a name;
  - a worktree draft with no versions;
  - a worktree's draft and a branch whose versions a merge combined: the empty track at the merge's card with `combinedBy`, and the branch's name left out when the merge names it;
  - a detached worktree's draft;
  - commits only remote branches or tags reach, left out;
  - parents outside the loaded commits;
  - column reuse;
  - unsaved cards first, in their folders' columns, the shown folder's first;
  - an expanded combined draft, and a target that expands one;
  - a pinned target;
  - a range;
  - `mainBranch`'s order with each ref present or missing;
  - `whoMadeIt` for an agent commit, a matching email in another case, another author, and no `user.email`;
  - `combinedName`'s three patterns and near misses;
  - `draftWords`' cases: `worktree-`, a `/` prefix, `_`, and a name that leaves nothing;
  - `parseOriginHead` with and without origin/HEAD, and malformed input.
- **On the `website` fixture,** the whole layout:
  - the main track 16, 14, 11, 10, 8, 7, 3, 2, 1;
  - 8 combining "new footer" (3 versions) and 10 combining "faq page" (1);
  - the side tracks: `new-pricing-page` (18, 17) starting at 16, `bright-running-fox` empty at 16, `quiet-river` (15) at 14, and `spring-sale` (13, 12) at 11 with `sale-banner` named on 12;
  - three unsaved cards;
  - 19 and 20 left out;
  - three columns.
- `node --test web/test/timeline-bench.test.js`: `layoutTimeline` on the 50,000-commit generated history in under 300 ms, the fastest of three runs, as the graph benchmark measures.
- `node --test 'web/test/**/*.test.js'` stays under 5 s.

## Left to later steps

The view, selection and Unsaved changes: step 7. Plain status and the drafts switcher, which reuse `draftName`: steps 9 and 10.
