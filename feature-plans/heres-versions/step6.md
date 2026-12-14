# Step 6 — The timeline's model with versions

## Goal

`layoutTimeline` places Heres' versions among the commits, and each version card knows who made it, its summary, and what it compares with. The `website` fixture set holds versions to test and review it on.

## Files affected

- `web/js/timeline.js`: the `versions` input, version cards, placement, and a layout for a repository without commits.
- `web/js/kept-versions.js`: `compareWith`.
- `web/js/words.js`: "Heres" as who made a version, in both vocabularies.
- `Sources/RepoBuilder/WebsiteRepo.swift`: versions on the main folder, and in the new agent worktree before its first commit, recorded with `recordVersion` at fixed dates.
- `Sources/make-fixtures/main.swift`: records the `versions` reply and the versions' changes in the website set.
- `web/test/fixtures/website.json`: re-recorded.
- `web/test/timeline.test.js`, `web/test/kept-versions.test.js`.
- `docs/development.md`: the website set's versions.

## Change surface

**`layoutTimeline`'s input** gains `versions: Version[]`, from step 2's parser. When it's absent or empty, the layout equals today's.

**A new card kind:**

```js
/** { kind: 'kept', hash: string, track: string, row: number, column: number, who: string, agent: string|null, time: number,
      summary: string, folder: string, compareWith: string|'empty', trigger: string, leftOut: number } */
```

```js
const layout = layoutTimeline({ commits, agents, refs, head, originHead, worktrees, root, userEmail, unsaved, expanded, range, target, versions }, words);
```

**Placement,** the decision this step implements:

1. **Above a shown commit.** A version whose `base` has a shown card takes the rows right above that card, below whatever was above it. Versions above the same card are ordered newest first.
2. **Its track.** It's the folder's track, from the layout's `folders` map, when that track holds the base's card or starts from it. Otherwise it's the track of the base's card.
3. **Hidden commits.** A version whose base is inside a collapsed combined draft shows when that draft expands, in the draft's track. A version whose base isn't shown is left out. When it's the target, it shows as a pinned card, as a commit target does.
4. **No base.** A version without a base goes on its folder's track, the main track when the folder has none, newest first, after the unsaved cards.
5. **Without commits.** With no commits but some versions, the layout has one main track, named as today's main track in the window's words, holding rule 4's cards.
6. **Ranges.** With a range open, versions aren't shown.
7. **Columns and spans.** These count version cards as cards of their track, so a draft whose only cards are versions gets its column.

**What a version compares with** (`kept-versions.js`):

```js
/** The hash a version compares with: the folder's version recorded just before it on the same base, else its base, else 'empty'. */
export function compareWith(version, versions) {}
```

This is the same rule `recordVersion` uses (step 1).

**The card's fields:**

- `who` is `version.agent`, else `words.timeline.heres` ("Heres" in both vocabularies).
- `summary` is `versionSummary` (step 2).
- `current` isn't set on version cards.

**The fixture.** The `website` set gains:

- three versions on the main folder: two on the latest commit, and one on an older commit, made before a commit;
- two versions in the new agent worktree's folder, which has no commit of its own yet;
- one version over the 50-change record limit;
- the `versions` reply, and each version's `changes` against `compareWith`, as the commits' changes are recorded.

Dates are fixed, as the set's commits' are.

## Verification

Write the tests first. `node --test web/test/timeline.test.js web/test/kept-versions.test.js`; `swift run make-fixtures`; then `node --test 'web/test/**/*.test.js'` and `swift test`.

- **Each placement rule on small cases:**
  - several versions above one commit, newest first;
  - a version of a linked worktree whose draft has commits, and one whose draft has none, where the version starts the draft's track;
  - a version on a commit in another track;
  - a base inside a collapsed combined draft, then expanded;
  - a base not loaded;
  - a version target pinned;
  - no base;
  - no commits at all;
  - a range open.
- **`compareWith`:** the previous version on the same base, a previous version on another base giving the base, the first version, and no base giving `'empty'`.
- **Cards:** `who` for an agent and for none, in both vocabularies; the summary.
- **The `website` fixture:** the layout's tracks and rows match the expected placement, and a layout without versions equals the layout recorded before this step.
- **Performance:** the 50,000-commit benchmark with 500 versions stays within the timeline's existing timing test.
