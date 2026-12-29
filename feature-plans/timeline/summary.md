# Timeline — plan summary

## Goal

Product mode gets its own tools. Its window shows the history as a timeline of versions with drafts beside it, details in each version's card, plain words everywhere, the changes not saved as a version yet, the drafts' folders, the agent's status as a sentence, and Get latest. Engineering mode stays today's Heres, and can turn on any of these tools.

This is step 2.1, `timeline`, of [the roadmap's Modes](../../docs/modes-roadmap.md#order). It extends [`modes`](../modes/summary.md): its catalog, `modes.json`, offers and `tools.js`.

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **Seven new tools.** They join the catalog. Product's defaults become:

  | Region | Kind | Tools (new in bold) | Engineering | Product |
  |---|---|---|---|---|
  | Words | choice | Git terms `gitTerms`, **Plain words `plainWords`** | Git terms | Plain words |
  | History | choice | Lane graph `laneGraph`, **Timeline `timeline`** | Lane graph | Timeline |
  | Details | choice | Commit pane `commitPane`, **Timeline card `timelineCard`** | Commit pane | Timeline card |
  | Changes | choice | Files and line diff `lineDiff` | Files and line diff | Files and line diff |
  | Working state | switches | Uncommitted `uncommitted`, **Unsaved changes `unsaved`**, Worktrees `worktrees`, **Drafts `drafts`**, Ranges `ranges` | Uncommitted, Worktrees, Ranges | Unsaved changes, Drafts |
  | Agent | switches | Status `status`, **Plain status `plainStatus`**, Notes `notes`, Send Selection `selection`, Reviews `reviews` | all but Plain status | Plain status, Notes, Reviews |
  | Actions | switches | Fetch `fetch`, Pull `pull`, **Get latest `getLatest`**, Switch `switch`, New Branch `newBranch`, Remove and Clean Up `cleanUp` | all but Get latest | Get latest |

  - The catalog lists each new tool after its Engineering counterpart, which is the order Settings shows.
  - Turning on both tools of a pair, such as Status and Plain status, shows both.
  - **Tools that need the timeline.** Timeline card and Unsaved changes take effect only while the timeline is chosen. With the lane graph, the commit pane shows, and the Uncommitted toggle is the way to the uncommitted changes. Settings says so in their descriptions.
- **Product's new defaults reach everyone who hasn't changed them.** `modes.json` stores only the values that differ from a mode's defaults, so changing a default changes every value nobody set.
  - A value someone set stays theirs. A stored `false` that now equals the new default does nothing.
  - Each step that brings a tool's view also switches Product's default to it, so Product keeps working between steps. Plain words become Product's default once every text has them, with the timeline.
- **Plain words** (`plainWords`) replace git terms in every text Heres itself shows in the window: buttons, labels, tooltips, placeholders, notices, offers, error lead-ins, context menus, the app's menus and its alerts. This covers every tool, Engineering's included.
  - The vocabulary is the roadmap's table, extended where Heres needs more:

    | Git | Plain words |
    |---|---|
    | commit | version |
    | branch | draft |
    | merge, merged | combine, combined |
    | diff | what changed |
    | repository | folder |
    | uncommitted changes | changes not saved as a version yet |
    | worktree | a draft's folder; the main worktree is "the folder" |
    | HEAD | the version the folder is on |
    | hash | version ID |
    | remote, upstream | the online copy |
    | Fetch | Check for New Versions |
    | Pull | Get New Versions |
    | untracked | new |
    | detached | not on a draft |
    | parent | previous version |
    | message, subject | description, summary |
    | stash | set aside |

  - **Unchanged:** git's own messages, shown after a plain lead-in; the Settings page, which describes both modes; the CLI, the hook, the MCP server and the skill; what reaches agents, such as selection reports.
  - With Git terms chosen, every text is exactly today's.
  - A change of Words redraws every text the page shows, except a notice already showing, which keeps its words until replaced.
- **The timeline** (`timeline`) takes the log pane's place:
  - Each version has a card showing who made it, when, and its summary.
    - **Who made it:** the agent's name for an agent commit (agent-provenance's rules, such as "Claude"). Otherwise "You" when the author's email matches the repository's `user.email`, ignoring case, else the author's name.
    - **When:** the log's date format.
    - **Summary:** the subject.
  - **The main track** is the local counterpart of the repository's base, as worktree-overview detects it: `origin/HEAD`'s branch, else `main`, else `master`, else the folder's HEAD. Its versions are its first-parent chain, newest first, in one column.
  - **Drafts not yet combined** each get a side column: local branches, and the folders of linked worktrees, detached ones included. A column runs from the draft's newest version down to where it started.
    - A draft is named by its branch, or by its folder when detached: "Draft: new pricing page".
    - A worktree's draft shows even before its first version, so a new agent worktree appears at once.
    - Remote-only branches and tags get no track.
  - **Combined drafts** get no track. The version that combined one reads "Combined Draft: X", and its changes are the whole draft's. "Show its N versions" expands the draft's versions as a side column that ends at that card.
  - The shown folder's current version is marked.
  - With a range open, the timeline shows the range's versions in one column.
  - **Selection:**
    - Selecting a card shows its changes, as the log does.
    - Keys move through the cards in order.
    - When the folder's version moves on while its previous version was selected, the new one is selected.
    - A target inside a combined draft expands that draft. A target the timeline doesn't hold shows as a card pinned at the top, with a note saying why.
  - The lane graph's controls (the branches menu, Follow HEAD, the Agents toggle, search) and Find… hide while the timeline is chosen.
- **Timeline card** (`timelineCard`): the selected card expands to hold what the commit pane shows, laid out for the card: who made it, when, the description, the agents, the drafts and tags, and notes and comments on the version. It has no hash, parents or committer, and Copy Link stays in its menu. The details pane leaves the layout, and the files pane takes its place.
- **Unsaved changes** (`unsaved`): the changes not saved as a version yet, as the first card of a folder's track, with their count.
  - Selecting the shown folder's card shows those changes. With Timeline card, it also shows what they're compared with.
  - Another folder's card, from the counts the window already reads, opens that folder with its changes shown.
  - An uncommitted target, such as from `heres diff`, needs Uncommitted, or Unsaved changes while the timeline is chosen. The offer names Unsaved changes while the timeline is chosen, else Uncommitted.
- **Drafts** (`drafts`): a toolbar switcher for the folder and each draft's folder. It is hidden while there's only one folder, as the worktree switcher is.
  - Its label is the shown folder's name.
  - Its popover lists each folder, from the worktree overview: its name; its unsaved changes or none; its versions not yet combined; its last activity; "Combined" once its versions are in the main track; "Folder missing" for a missing one, which can't be opened. With Plain status on, each row also shows its agent's sentence.
  - Picking a row opens that folder.
  - In the timeline, a worktree draft's track header opens its folder while Drafts or Worktrees is on.
- **Plain status** (`plainStatus`): the shown folder's agent status as a sentence in the toolbar, such as "Claude is working on Website", "Claude needs you in Draft: new pricing page", "Claude is done in Website" or "Claude is waiting in Website". It adds the other folders that need you. Its tooltip gives the task and the times.
  - The sentence also shows on the header of each folder's track in the timeline, and in the drafts switcher's rows.
  - The place is the folder's name, or the draft's name in the window's words. The agent is "Claude", since statuses come from Claude Code's hooks.
- **Get latest** (`getLatest`): a status-bar button and Repository ▸ Get Latest (⇧⌘L).
  - It runs Fetch, then Pull when the branch is behind its upstream and hasn't diverged, as one action with one busy state and one notice.
  - When Pull can't run, it still fetches, and the notice says why the new versions couldn't come in.
  - The label adds how many versions are new, as Pull's does.
  - The fetch when a window opens runs when Fetch or Get latest is on, and only fetches.
- **A new read.** `user.email` joins the refs request, for "You".
- **Mock mode.** `?on=<tool>[,<tool>…]` turns on switches and chooses choice tools in the mocked mode, as `?off=` turns switches off. A second scripted fixture set, `website`, is a small website project like the reference user's: their versions and Claude's, combined drafts, a draft in an agent's worktree, a new agent worktree with changes only, a branch-only draft, unsaved changes, and an online copy two versions ahead.
- **Docs:**
  - `docs/settings.md`: Product's tools, as each step lands.
  - `docs/development.md`: the `website` fixture set.
  - README: Product mode's tools.
  - `CLAUDE.md`: Get latest among the actions, the rule for the fetch when a window opens, and `make-fixtures` building two scripted repos. Approving this plan approves those `CLAUDE.md` edits.

## Out of scope

- Asking agents for plain-language commit messages and branch names: `agent-commits`.
- The one scroll of what changed and its renderers, and the changes summary on each card: `rendered-changes`. Product mode keeps the file list and line diff.
- Heres' own versions: `heres-versions`. The timeline shows commits only.
- Drafts from cloud sessions and their status, remote-only branches as drafts, and "This draft isn't part of your site yet": `draft-status`.
- Save a copy of this version and Get this version back: `version-actions`.
- Search and the Agents filter in the timeline.
- Plain words in Settings, the CLI, the hook, the MCP server, the skill and agent-facing reports, and in git's own messages.
- Combining drafts, pushing, and naming drafts from branch descriptions or sessions' tasks.
- Translations into other languages.

## Approach

- **GitCore** gains the seven tools, Product's defaults, and the `userEmail` output of `refs`. Nothing else in Swift decides anything new: Get latest runs the existing `fetch` and `pull` actions in turn, and the page's pure modules decide when.
- **Words.** A pure module, `web/js/words.js`, holds both vocabularies with the same keys. The modules and views that show text take the window's vocabulary instead of literals.
  - Entries are strings with `{placeholders}`, or plural pairs, never functions, so a test reads every text. Texts with no git term, such as "Select a file", stay where they are.
  - Swift keeps its own small table for the app's menu titles and alerts, picked by the window's Words choice. Menu titles change with the main window, where the tools' items already update.
  - A test on each side asserts that no plain entry contains a git term.
- **Timeline.** A pure module, `web/js/timeline.js`, turns the log, refs, worktrees, agents and `user.email` into tracks, cards and columns. The layout is the decision below. A virtualized view, `timeline-view.js`, draws it in the log pane's place.
- **Drafts.** A pure module, `web/js/drafts.js`, names drafts in both vocabularies and builds the switcher's rows. The timeline, the switcher and Plain status share it.
- **Timeline card.** The details view gains a card layout. Its root moves into the selected card, which the view keeps rendered, so notes, comments and the comment editor work unchanged.
- **The timeline's layout.** This is the decision; `timeline.js` implements it:
  1. **Main track:** the first-parent chain from the main track's tip, within the loaded commits.
  2. **Combined drafts:** walk the main track's merges from oldest to newest, marking the main track as reached. Each merge claims the commits reachable from its other parents that nothing has reached yet. That set is the combined draft it shows.
  3. **Drafts:** the tips of local branches other than the main track's, and linked worktrees' detached HEADs, ordered by their tip's position in the log, newest first. Each draft claims the unclaimed commits it reaches.
     - A draft that claims nothing has a home card: its tip's card, or the card of the merge that combined its tip while that combined draft is collapsed.
     - A branch's draft that claims nothing shows as a name on its home card. A worktree's draft that claims nothing shows as an empty track there.
  4. **Where a draft starts:** the card that its oldest claimed commit's first parent is on: a main-track card, or another draft's card.
  5. **Rows:** one card per row, in log order. Unsaved-changes cards come first, each in its folder's column. Commits nothing claims, such as those reachable only from remote branches or tags, are left out.
  6. **Columns:** the main track takes column 0. Each side track takes the leftmost column free from its first row to the row where it starts, side tracks taken in order of their first row. Expanded combined drafts are side tracks too.
  7. **Naming a combined draft:** from the merge's subject when it matches `Merge branch '<b>'`, `Merge remote-tracking branch '<r>/<b>'` or `Merge pull request #<n> from <owner>/<b>`. Otherwise the card keeps the subject and is marked as combining.
  8. **Draft names:** the branch name's last `/` component, or a detached worktree's folder name. A leading `worktree-` (Claude Code's worktree branches) is dropped, and `-` and `_` become spaces. In Git terms, the name is the branch, or the folder marked detached.
- **Get latest's sequence:**
  1. Fetch.
  2. Reload the refs, the upstreams and the counts.
  3. Pull when the tracking state is a branch with an upstream, behind it, and not ahead.
  4. Reload.
  5. One notice, from both results.

## Dependencies

None added. Swift 6.4.2 (tools 6.0, Swift 6 language mode), Node 24, macOS 14 and git ≥ 2.36 at runtime, unchanged. `config -z --get user.email` prints the value followed by NUL, or exits 1 with no output when it's unset (checked on git 2.54).

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Draft names from random branch names, such as `worktree-bright-running-fox` | "Draft: bright running fox": the branch is the only name a draft has. Claude Code's CLI names unnamed worktrees with random words; the Desktop app's naming isn't documented | `agent-commits` asking agents to name branches plainly |
| "You" without `user.email` | The author's name | — |
| Plain status's agent name | "Claude": statuses come only from Claude Code's hooks | `agents-outside-cli` adding other agents' statuses |
| Get latest's shortcut | ⇧⌘L, since ⇧⌘P stays Pull's when both are on | — |
| Online versions not yet in the folder | Not on the timeline; Get latest's label counts them | `draft-status` showing online drafts |
| Timeline card and Unsaved changes with the lane graph | No effect; the commit pane and the Uncommitted toggle stand in | A lane-graph form of either |
| A combined draft's merge by squash or fast-forward | A plain version on the main track: git keeps no draft to show | — |
| Many drafts at once | Columns keep a minimum width and the timeline scrolls sideways | Users with more drafts than fit |

## Risk and rollback

- **Blast radius:**
  - every text the window, its menus and its alerts show;
  - the log pane's place and the panes' layout while the timeline is chosen;
  - the toolbar and status bar in Product mode;
  - the refs request;
  - the fetch when a window opens;
  - the `modes.json` defaults.
- **Read-only guarantee:**
  - One read is added: `config -z --get user.email`.
  - Get latest runs the existing Fetch and Pull, only from its button or menu item. Pull keeps its rules: fast-forward only, never autostash.
  - The fetch when a window opens now also runs with Get latest on, and still only fetches.
- **What could break:**
  - **Engineering parity.** A missed literal could change a git-terms text. The git-terms vocabulary holds today's exact strings, existing tests keep asserting them, and the words steps review `?mock` in Engineering mode against today's.
  - **Plain-words gaps.** A literal left in a view shows a git term in Product mode. The vocabulary test catches terms in the table, and each words step's review goes through its tools in `?mock&mode=product`.
  - **Navigation.** A note, a review comment or a `heres --commit` target outside the timeline's tracks shows pinned at the top rather than nowhere.
  - **Performance.** The layout is linear in the loaded commits, at most 50,000, and the view is virtualized like the log. Step 6 times the layout on the 50,000-commit benchmark history.
  - **Get latest while files change.** Pull's fast-forward refuses to overwrite local changes, and its message shows after a plain lead-in.
  - **Stored data.** The file format is unchanged. Older Heres versions keep and ignore the new tools' keys and choices, as `modes` specified.
- **Rollback:**
  - Revert the steps' commits on `modes`, or don't merge `modes`.
  - Stored choices of the new tools are kept and ignored by a version without them, and Reset to Defaults clears them.

## Step index

Expected size: about 4,700 lines including tests. A large plan: three steps of plain words, four for the timeline with its fixture, and four for Product's own status, drafts and Get latest.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | The catalog: the seven tools in GitCore, off and unchosen in both modes, with their names and descriptions in Settings, the recorded modes fixture, and mock mode's `?on=` | — | `swift test` (ids unique, kinds, both modes' defaults unchanged, the new choices accepted, the Settings reply's new rows); `node --test` (the rows and names, `?on=`); `swift run make-fixtures`; mock-mode review of `settings.html?mock` |
| 2 | Plain words: `words.js` and its vocabulary test; the shared panes' texts, notices and errors, offers, context menus, the uncommitted toggle and summary, notes and review texts | 1 | `node --test` (equal keys, no git term in plain words, placeholders filled; existing tests on the git-terms texts); mock-mode review of `?mock` against today's and of `?mock&on=plainWords` |
| 3 | Plain words in the lane graph, the commit pane, ref labels, ranges, the worktree switcher and its overview, and the status badge | 2 | `node --test`; mock-mode review of those tools in both vocabularies, with `?on=plainWords` and `?sessions` |
| 4 | Plain words in the actions (Fetch and Pull, the branch popover, New Branch, Clean Up) and the app's menus and alerts | 2 | `node --test`; `swift test` (the app's two tables hold the same entries, no git term in the plain one); mock-mode review; launch, asked first: the menus and an alert in both vocabularies |
| 5 | The `website` fixture set and `user.email`: `userEmail` in the refs request, `parseUserEmail`, the scripted website repo and its recording, `?sessions` in its folders; `docs/development.md` and `CLAUDE.md`'s make-fixtures line | — | `swift test` (the command among the reads, the reply with the email set and unset); `node --test` (`parseUserEmail`, the set's sessions); `swift run make-fixtures`; mock-mode review of `?mock=website` |
| 6 | The timeline's model: `timeline.js` and `drafts.js`'s names | 2, 5 | `node --test` (each layout rule on small cases and on the `website` fixture; the 50,000-commit timing) |
| 7 | The timeline view and Unsaved changes: the view in the log pane's place, cards, tracks, combined drafts, selection and keys, menus, the lane graph's controls hidden, the uncommitted target's rule; Product's Words, History, Unsaved changes and Uncommitted defaults | 3, 4, 6 | `node --test` (the controls and targets of the new tools); `swift test` (Product's defaults); mock-mode review of `?mock=website&mode=product` and `?mock=website&on=timeline` in Engineering mode |
| 8 | Timeline card: the details view's card layout in the selected card, the panes without the details pane, the uncommitted and range summaries in their cards; Product's Details default | 7 | `node --test` (the card's fields); `swift test` (Product's default); mock-mode review: a selected card with notes and a comment draft, the unsaved card, a range, a pinned target |
| 9 | Plain status: the sentence in the toolbar and on the timeline's track headers; Product's Plain status and Status defaults | 7 | `node --test` (the sentences, places and urgency; the tool's control); `swift test` (Product's defaults); mock-mode review with `?mock=website&mode=product&sessions` |
| 10 | Drafts: the drafts switcher and its rows, opening a folder from a track header; Product's Drafts and Worktrees defaults | 9 | `node --test` (the switcher's label and rows; the tool's control and menu items); `swift test` (Product's defaults); mock-mode review with `?mock=website&mode=product&sessions` |
| 11 | Get latest: its availability, label, sequence and notice, the button, the fetch when a window opens; Product's Actions defaults; `CLAUDE.md` | 2, 4 | `node --test` (when it pulls, its state, the notices' cases); `swift test` (Product's defaults); mock-mode review of `?mock=website&mode=product`, including `?aheadBehind=` and `?actionError=` |
| 12 | Repository ▸ Get Latest (⇧⌘L); README | 11 | `swift test` (the menu item's tool, the app's texts); `scripts/build.sh debug`; launch, asked first, on a scratch clone behind its remote |
