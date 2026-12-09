# Step 3: plain words in the history, details and working-state tools

## Goal

These Engineering tools take the window's vocabulary, so they read plainly once Plain words is chosen:

- the lane graph: its headers, messages, branches menu, Follow HEAD, the Agents toggle and search;
- the commit pane and its summaries;
- the ref labels and worktree marks;
- the range control and summary;
- the worktree switcher and its overview popover;
- the status badge.

With Git terms they read as today.

## Files affected

| File | Change |
|---|---|
| `web/js/words.js` | The entries of the areas below |
| `web/js/log-view.js` | Column headers, messages, the truncation banner and tooltips from the vocabulary; `setWords` |
| `web/js/filter.js` | `scopeOptions`' labels and groups take the vocabulary |
| `web/js/details-view.js` | The commit pane's row names, the uncommitted and range summaries' headings, and its messages; `setWords` |
| `web/js/labels.js` | `refLabels`' titles and `worktreeOptions`' labels take the vocabulary |
| `web/js/range.js` | `rangeToggle` and `rangeSummary` take the vocabulary |
| `web/js/overview.js` | `overviewRows`' header, stats, notes, reasons and hint labels take the vocabulary |
| `web/js/worktrees-view.js` | Its buttons and states from the vocabulary; `setWords` |
| `web/js/agent-status.js` | `toolbarStatus`' texts take the vocabulary |
| `web/js/main.js` | Passes the vocabulary to the above; sets the lane graph's static texts (Follow HEAD, the Agents toggle's title, search's placeholder and label, the branches menu's label) |
| `web/test/filter.test.js`, `labels.test.js`, `range.test.js`, `overview.test.js`, `agent-status.test.js` | Pass the git-terms vocabulary |

## Change surface

The calls follow step 2's rule: each function takes the vocabulary as its last parameter, and each view gets `setWords`. For example:

```js
export function overviewRows(overview, root, nowMs, { statuses, locale, timeZone, busy }, words);
```

### Examples of plain texts (the rest follow the summary's table)

| Where | Git terms (today) | Plain words |
|---|---|---|
| Log headers | Subject · Author · Date · Hash | Summary · Made by · Date · Version ID |
| Branches menu | All branches · HEAD · Local · Remote | All drafts · The folder's version · Drafts · Online copy |
| Search | Filter by subject, author or hash | Filter by summary, who made it or version ID |
| Follow HEAD | Follow HEAD | Follow the folder's version |
| Commit pane | Hash · Parents · Refs · Committer | Version ID · Previous versions · Names · Saved by |
| Label tooltip | main (checked out in /a/b) | main (open in /a/b) |
| Detached label | HEAD (detached) | The folder's version, not on a draft |
| Range | From a1b2c3d4 to the working tree · 4 commits | From a1b2c3d4 to the folder's files now · 4 versions |
| Overview | 3 uncommitted · clean · All its commits are in main · Upstream gone | 3 not saved · all saved · All its versions are combined into main · Its online copy is gone |
| Status badge | Needs you · 4 min · 2 other worktrees need you | Needs you · 4 min · 2 other drafts need you |

## Verification

- `node --test 'web/test/**/*.test.js'`: the vocabulary test from step 2 covers the new entries, and the changed modules' existing tests pass the git-terms vocabulary and keep their assertions.
- **The leftovers check** from step 2, on this step's modules and views.
- **Mock-mode review**, both with `?mock` (unchanged from today) and with `on=plainWords` added:
  - the log's headers, a filtered search with no match, and the branches menu;
  - the label tooltips of the worktree marks and of the detached worktree;
  - the commit pane of a merge;
  - the uncommitted summary;
  - a range (`?mock&navigate=<hash>&base=<hash>`);
  - the worktree popover with its notes and hints;
  - the status badge (`?mock&sessions`).

## Tests changed

The existing tests of `scopeOptions`, `refLabels`, `worktreeOptions`, `rangeToggle`, `rangeSummary`, `overviewRows` and `toolbarStatus` gain the git-terms vocabulary as an argument. Their assertions don't change.

## Left to later steps

The actions, and the app's menus and alerts: step 4.
