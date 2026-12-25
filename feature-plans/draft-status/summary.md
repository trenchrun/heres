# Draft status: plan summary

## Goal

Work that Claude does in the cloud shows up in Heres and can be reviewed there. After a fetch, a cloud session's branch is a draft on the timeline. Each version's card says whether it is only in a draft, not online yet, or part of your site. Comments pasted into a cloud session come back as replies, carried by its commits. A message to paste sets a repository up for cloud sessions.

This is step 8, `draft-status`, of [the roadmap's Modes](../../docs/modes-roadmap.md#order). It builds on:

- [`timeline`](../timeline/summary.md): the layout, draft names, the timeline card and Get latest;
- [`agents-outside-cli`](../agents-outside-cli/summary.md): Copy as message;
- [`agent-commits`](../agent-commits/summary.md): the instructions agents get;
- [`setup-without-terminal`](../setup-without-terminal/summary.md): Settings' Setup section.

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **Two new tools,** switches in Working state after Drafts. Both are on in Product mode and off in Engineering mode, take effect only while the timeline is chosen, and are hidden in a folder's history.

  | Id | Name | Shows |
  |---|---|---|
  | `onlineDrafts` | Online drafts | the online copy's drafts and new versions, on the timeline |
  | `draftStatus` | Draft status | where the selected version is, on its card |

- **Online drafts.**
  - A remote branch gets a side track when it has versions that no local draft or main branch has. At most 12 show, those with the newest versions. Drafts combined by a squash are left out.
  - A remote branch ahead of its local draft gets its own track, starting from the local draft's card.
  - Names, in plain words and in git terms:

    | Branch | Plain words | Git terms |
    |---|---|---|
    | `origin/claude/gallery-page-b306uy`, with a version by Claude | Draft from Claude (cloud): gallery page | origin/claude/gallery-page-b306uy |
    | any other, such as `origin/spring-sale` | Online draft: spring sale | origin/spring-sale |

  - Selecting a version shows its changes and, for a static site, its website preview, as for any version.
  - **New online.** Versions the online main branch has and the folder's main branch lacks get a track of their own, "New online". Cloud drafts usually start from there, and these versions would otherwise count as theirs. Get latest still brings them in.
- **Draft status.** One line on a version's card:

  | The version is | In a website's folder | In any other folder |
  |---|---|---|
  | only in a draft | Only in this draft, not part of your site yet | Only in this draft, not part of the main version yet |
  | in the folder's main branch, not the online one | Not online yet | Not online yet |
  | in the online main branch | Part of your site | Part of the main version online |
  | in the main branch of a folder without an online copy | no line | no line |

  - A draft combined by a squash has the status of the main branch that holds its changes.
  - A folder is a website when the preview's detection finds one at the main branch's newest version, or when the user chose a site folder.
  - Unsaved changes, Heres' own versions, and versions older than the loaded history have no line.
- **Replies in commits.**
  - Copy as message asks the agent to end the commit that makes a comment's change with a line such as `Heres-Reply: 1f3a-3 Made the heading friendlier`. `1f3a` is the first 4 characters of the review's id and `3` the comment's number, so an old commit never answers a new review.
  - **On the comment:** while the review is open, the reply shows as Addressed, as other agents' replies do, whether the commit came from a fetch or a local agent.
  - **On the version's card:** always, under "Replies to your comments", as "Comment 3: Made the heading friendlier". The lines leave the description. The commit pane keeps the message as written.
- **The message's own commit sentence.** With Task commits on, Copy as message says "The user asks you to commit the changes." The review instructions agents read elsewhere keep "commit once every comment has its reply".
- **The setup message.** Settings' Setup section gains a row, Claude in the cloud, with Copy Setup Message. The message asks the agent to add a section to the repository's `CLAUDE.md`, and nothing else. The row says to paste it into a cloud session once per repository, and that it works once that draft is combined into the main branch.
- **Mock mode:** the `website` set gains a Claude cloud draft with a reply line, a teammate's online draft and a squash-combined one. The `app` set gains an online copy behind its main branch.
- **Docs:** `docs/settings.md`, `docs/cli.md`, `docs/development.md`, `docs/modes-roadmap.md`, README and `CLAUDE.md`. In the roadmap, the hooks and setup script move to `mailbox-relay`, since the setup script is a claude.ai setting and Heres has no Linux build to install. Approving this plan approves these `CLAUDE.md` edits, to Architecture's GitCore line: it reads reply lines from commit messages, and finds which drafts a main branch holds.

## Out of scope

- Hooks or a setup script for cloud sessions, and a Linux `heres`.
- Keeping a review after its window closes.
- Knowing whether a host published the site, or which branch it publishes.
- Opening, combining, pushing or deleting an online draft, and online drafts in the drafts switcher.
- Agent status from cloud sessions, and their screenshots and examples: cloud sessions can push only branches.
- Replies for comments the agent answers without a commit. It says those in its chat.
- Online drafts in the lane graph, which already shows remote branches.

## Approach

- **GitCore** gains two read-only requests, the two switches, the message's instructions and the setup message. The squash check is Clean Up's, shared.
- **Pure modules:**
  - `reply-lines.js`, new: reads and removes reply lines, and picks the replies to apply;
  - `draft-status.js`, new: which online drafts show, and each version's state;
  - `timeline.js` and `drafts.js`: the new tracks and names;
  - `review-message.js`: the request for reply lines;
  - `setup-model.js`: the row.
- **Views and `main.js`** show the results and make the requests.

### Bridge contract

| Request | Params | Reply |
|---|---|---|
| `commitReplies` | `{code, since}`: 4 lowercase hex characters, seconds since 1970 | `{log}`: NUL-separated hash, commit time and full message per commit |
| `combinedDrafts` | `{bases, tips}`: 1 or 2 hashes, 1 to 100 hashes | `{combined: {<base>: [<tip>]}}`: the tips whose changes each base holds |
| `setup` (Settings page) | as today | gains `cloud: {message, tokens}`: the setup message, and the section's cost at its cap |
| `mode` | as today | `messageInstructions` replaces `reviewInstructions`, which only Copy as message used |

### Reading replies

A decision, implemented in `reply-lines.js` and GitCore:

1. The page reads after each load while the review has a sent comment without a reply. `since` is a day before the first comment was numbered, to allow for clock differences.
2. GitCore runs `git log --branches --remotes` and HEAD, with `--since`, `-E`, `-i` and `--grep` for the code at a line's start.
3. The page reads the lines from the message itself, wherever they are, with indented lines continuing one. Git's trailer format isn't used: it misses lines separated from the last block by a blank line.
4. Replies apply oldest commit first, each commit once, so a later reply from another route isn't overwritten.

### Laying out the online copy

A decision, implemented in `timeline.js` and `draft-status.js`:

1. The online main branch is `origin/HEAD`'s target, else the main branch's upstream, else none.
2. The main track and its combined drafts claim versions first, as today.
3. The online main branch's first-parent chain then claims what is left, down to the main track, as New online. Its merges fold their drafts, as the main track's do.
4. Local drafts claim next, then remote branches, newest first.
5. Remote branches show only once `combinedDrafts` has answered, so a squash-combined one never flashes.
6. With Online drafts off, step 3 still claims but shows nothing, and the layout is otherwise today's.

### Texts

The section for `CLAUDE.md`, a decision:

> ## Cloud sessions
>
> This section applies only to Claude Code cloud sessions. The user reviews the work in Heres, their Git client, one version per task. Commit after each task and push the branch. The commit's subject, under 60 characters, says in plain words what changed, as the project's users would see it; its body says the same in one to three sentences, without code terms. When you can choose the branch's name, use `claude/` and a few plain words, such as `claude/new-pricing-page`.

It is capped at 600 characters in `AgentCosts`, about 150 tokens in every session of the repository, local ones included. The row states that cost.

## Dependencies

None added. Swift 6 language mode (tools 6.0), Node 24, macOS 14 and git 2.36 or later at runtime, unchanged.

- **git,** checked on 2.54 in a scratch repository: `log -i --grep` finds reply lines in any paragraph, while `%(trailers)` returned nothing for one a blank line above `Co-Authored-By`.
- **Claude Code cloud sessions** (`code.claude.com/docs`, December 2026):
  - They load the `CLAUDE.md` of the branch they start from.
  - They push their branch when Claude reaches a stopping point. Anything other than a branch is rejected.
  - Commits are by `Claude <noreply@anthropic.com>`, which Heres already recognizes.
  - The `claude/` prefix is documented for scheduled tasks. The `-<6 characters>` ending is only observed, in public issues.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| The random ending of cloud branch names | Dropped in plain words only when its 6 characters include a digit, so "claude/new-footer" keeps its last word. An ending of letters alone stays in the name | Claude documenting the pattern |
| Will a cloud session rename its branch when asked? | Asked, not relied on: it may be told to keep the branch it was given | Step 7's test |
| Do agents write the reply line? | Expected; step 7 tests it with a real cloud session | Agents leaving it out: reword within the message |
| "Part of your site" when the host publishes another branch, or a build failed | Said anyway: Heres can't see the host. `docs/settings.md` explains what it means | Users misled by it |
| Squash on GitHub drops the reply lines | The draft's own commits still carry them until its branch is deleted | — |
| Two reviews with the same code | 1 in 65,536; accepted | — |
| More than 100 online branches | Only the 100 newest are checked | — |

## Risk and rollback

- **Read-only guarantee:** unchanged. Both requests only read, with transports disallowed. No new fetch: online drafts come from the existing ones. Heres writes no `CLAUDE.md`; it copies text.
- **Blast radius:** the timeline's layout and card, Copy as message's text, the `mode` reply, Settings' Setup section, and two recorded fixture sets.
- **What could break:**
  - **The timeline.** A wrong claim order would move versions between tracks. Existing layout tests stay as they are and must pass with both tools off.
  - **A false status.** A squash-combined draft with later edits to the same files can still read "Only in this draft", as in Clean Up. A failed check shows no line, and a notice.
  - **Speed.** The 50,000-commit layout keeps its 300 ms limit, with online branches added to the benchmark.
  - **Shared repositories.** The `CLAUDE.md` section reaches everyone who uses the repository. The row says so.
- **Stored data:** only the two switches in `modes.json`, which older versions keep and ignore.
- **Rollback:** revert the steps' commits on `modes`, or don't merge `modes`. A `CLAUDE.md` section already added stays until the user removes it.

## Step index

Expected size: about 1,900 lines including tests, without the recorded fixtures.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Reading reply lines: the `commitReplies` request and `reply-lines.js` | — | `swift test` (the command, a real repository with lines in every position, invalid params); `node --test` (reading, removing, which replies apply) |
| 2 | Asking for them: `messageInstructions` and the paragraph in Copy as message; `docs/cli.md` | 1 | `swift test` (the sentences and their cap); `node --test` (the message); `swift run make-fixtures` |
| 3 | Replies in the window: on the comment and on the version's card; `docs/cli.md`, `docs/development.md`, `CLAUDE.md` | 2 | `node --test` (the card's fields, the mock); mock-mode review of `?mock=website&mode=product&commitReplies` |
| 4 | The squash check and the fixtures: `combinedDrafts`, the `website` and `app` sets; `docs/development.md`, `CLAUDE.md` | — | `swift test` (the check on a real repository, the limits); `swift run make-fixtures`; mock-mode review of `?mock=website&mode=product` |
| 5 | The tools and the model: the two switches; online drafts, New online, names and states in `draft-status.js`, `timeline.js` and `drafts.js` | 4 | `swift test` (the catalog); `node --test` (the claim order, the limit of 12, names, each state, today's layouts unchanged, the benchmark); mock-mode review of `settings.html?mock` |
| 6 | The timeline and card: the tracks, their menus and the status line; `docs/settings.md`, `docs/development.md`, README | 3, 5 | `node --test`; mock-mode review of `?mock=website&mode=product`, `?mock=app&mode=product` and `?mock=website` in Engineering mode |
| 7 | The setup message: the row, its text and cap, and a test with a real cloud session; `docs/settings.md`, `docs/claude-code.md`, `docs/modes-roadmap.md`, README | 6 | `swift test` (the cap, the reply); `node --test` (the row in both vocabularies); `scripts/build.sh debug`; mock-mode review of `settings.html?mock`; asked first, with the user's Claude account and a scratch GitHub repository: the setup message, a cloud draft, and a pasted review answered by commit |
