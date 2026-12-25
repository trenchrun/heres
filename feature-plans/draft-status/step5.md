# Step 5: The tools and the model

## Goal

Pure modules decide which online drafts show, where their versions go on the timeline, what they're called and what each version's status is. The two switches exist in Settings, without effect until step 6.

## Files affected

- `web/js/draft-status.js`, new.
- `web/js/timeline.js`: the online tracks and the claim order.
- `web/js/drafts.js`: online drafts' names.
- `web/js/words.js`: their texts.
- `Sources/GitCore/Modes.swift`: `onlineDrafts` and `draftStatus`, after `drafts` in Working state; Product only.
- `Sources/Heres/MainMenu.swift`: both ids among those a folder's history hides.
- `web/js/tools.js`, `web/js/modes-model.js`: names, descriptions, timeline-only, hidden in a folder's history.
- Tests: `draft-status.test.js` (new), `timeline.test.js`, `drafts.test.js`, `timeline-bench.test.js`; `ModesTests`, `tools.test.js`, `modes-model.test.js`; the re-recorded modes fixture.

## Change surface

**Settings' descriptions.**

- Online drafts: "Drafts and new versions in the online copy, such as those of Claude's cloud sessions, on the timeline after a fetch. The 12 with the newest versions show."
- Draft status: "On a version's card, whether it's only in a draft, not online yet, or part of your site."

**`draft-status.js`.**

| Function | Input | Output |
|---|---|---|
| `onlineMain` | refs, `originHead`, upstreams | `{ref, hash}` or null |
| `draftTips` | commits, refs, worktrees, the main and online main | `{bases, tips}` for `combinedDrafts`, or null when there is nothing to ask |
| `onlineDrafts` | refs, commits, the `combined` reply or null | the remote branches to lay out, newest first; none for null |
| `versionPlace` | a version's hash, the laid-out timeline, the commits, `combined` | `'draft'`, `'notOnline'`, `'online'` or null |
| `placeText` | a place, whether the folder is a website, words | the line, or null |

- `draftTips` takes the tips of local drafts, detached folders and remote branches that neither main branch reaches, the 100 newest.
- `onlineDrafts` leaves out the online main branch, remote branches that a base holds, those a local draft already reaches, and all but the 12 newest by their tip's commit time.

**The place of a version.** The first that applies:

1. reached from the online main branch: `online`;
2. reached from the folder's main branch: `notOnline`, or null without an online main branch;
3. its draft's tip is held by the online main branch: `online`; by the folder's main branch: `notOnline`, or null without an online one;
4. on a draft's track, once `combined` is known: `draft`;
5. otherwise null, as for a pinned version, Heres' versions, or a draft's version while `combined` is unknown or failed.

**`timeline.js`.** `layoutTimeline` also takes `online: {main, drafts, shown}`; without it, the layout is today's. `Track.kind` gains `'online'` (New online) and `'onlineDraft'`.

1. After the main track's claims, the online main's first-parent chain claims unclaimed commits until it meets a claimed one. Its merges fold their drafts as the main track's do, and expand the same way.
2. Local drafts claim, in today's order. Then `drafts` claim, in the order given. One that claims nothing gets no track and no name on a card.
3. A track starts from the card of its oldest commit's first parent, as today. The first parent may be on New online or on a local draft.
4. With `shown` false, step 1 still claims, no online track or card shows, and a draft that starts from a hidden version starts from the nearest shown first-parent ancestor.
5. A range's layout doesn't change.

**Names.** `onlineDraftName({ ref, byClaude }, words)`:

- Git terms: the branch without `refs/remotes/`.
- Plain words: "Draft from Claude (cloud): {name}" when the branch, without its remote, starts with `claude/` and a version the track claims is by the agent Claude; else "Online draft: {name}".
- `{name}` is `draftWords`' result. For a `claude/` branch, a last part of `-` and 6 lowercase letters and digits with at least one digit is dropped first, unless nothing would be left.

The website and status texts are the summary's. In git terms: "Only on this branch, not merged into {base}", "Merged into {main}, not pushed yet" and "In {base}".

## Verified by

- `swift test --filter ModesTests`: the catalog's order and defaults, Engineering unchanged.
- `swift run make-fixtures`, and mock-mode review of `settings.html?mock`: both rows, in both modes.
- `node --test` on the test files above:
  - every existing layout case, unchanged, without `online`;
  - a cloud draft from the online main's newest version doesn't claim its versions; one from an older version; a remote branch ahead of its local draft; a diverged main; a merge on the online main, folded and expanded; `shown` false;
  - the limit of 12, a squash-combined branch, an unanswered check;
  - each place, with and without an online copy, for a squash-combined local draft and for an expanded combined one;
  - names: a digit ending, an all-letters ending, `claude/new-footer`, `claude/` with no agent commit, a remote other than `origin`;
  - the `website` and `app` fixtures laid out whole;
  - the benchmark, with 100 remote branches, within its 300 ms.
