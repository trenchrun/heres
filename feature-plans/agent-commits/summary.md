# Agent commits — plan summary

## Goal

In Product mode, agents commit after each task, with a plain-language subject, which the timeline shows, and a body saying what changed for the project's users. They name new branches and worktrees plainly, and reply to review comments without code terms. Two new switches in the Agent region hold these instructions. The hook, the MCP server and the review reads follow the repository's mode. Engineering mode keeps today's behavior: no instruction is added. Settings shows each instruction's context cost.

This is step 2.2, `agent-commits`, of [the roadmap's Modes](../../docs/modes-roadmap.md#order). It extends [`modes`](../modes/summary.md), with its catalog and `modes.json`, and [`timeline`](../timeline/summary.md), whose draft names come from branch names.

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **Two new tools**, switches in the Agent region, listed after Reviews:

  | Id | Name | Engineering | Product | What it asks of agents | Where it loads |
  |---|---|---|---|---|---|
  | `taskCommits` | Task commits | off | on | Commit after each task with a plain subject and body, push nothing unasked, and name new branches and worktrees plainly. Commit a review's fixes once every comment has its reply | At session start, and with each review |
  | `plainReplies` | Plain replies | off | on | Reply to review comments in plain words | With each review |

  - Engineering mode can turn either on, and Product mode can turn either off, like any switch.
  - Neither shows anything in the window, so neither has controls or offers. The window's `mode` reply lists them in `on` when they're on, through the existing code.
- **The instructions' texts.** Each text is a decision of this plan, written as facts about what the user wants, as Claude Code's hook documentation advises for added context. Neither names the mode, so each stays true when Engineering mode turns it on.

  | Text | Where it goes | Characters now | Cap | Tokens at the cap |
  |---|---|---|---|---|
  | **Session instruction** (`taskCommits`): "The user reviews this repository in Heres, their Git client, one version per task, so they want a commit after each task without being asked. Its subject, under 60 characters, says in plain words what changed, as the project's users would see it; its body says in one to three sentences what changed for those users, without code terms, then your usual trailers follow. They want nothing pushed unless they ask. New branches and worktrees get names of a few plain words, such as new-pricing-page." | The hook at session start, or the MCP server's instructions | 496 | 600 | 150 |
  | **Review sentence** (`plainReplies`): "The user asks for replies in plain words, without code, file names or git terms." | Each review's `instructions` | 80 | 100 | 25 |
  | **Review sentence** (`taskCommits`): "The user asks you to commit once every comment has its reply." | Each review's `instructions` | 61 | 100 | 25 |

  - **Tokens** are characters ÷ 4, `AgentCosts.charactersPerToken`, as Settings counts every other cost.
  - **Caps.** `AgentCosts` holds each cap, and a size-limit test checks each text against its cap, beside the skills' and the MCP server's caps.
  - **Trailers.** "your usual trailers" keeps Claude Code's `Co-Authored-By` line, from which the timeline names who made a version.
  - **Draft names.** "new-pricing-page" shows as "Draft: new pricing page" by the timeline's draft-name rule.
- **Session instruction: where it loads.**
  - **Claude Code** gets it from `heres hook` on `SessionStart`, through the plugin's hooks or the hooks added by hand, as `hookSpecificOutput.additionalContext`.
    - It's added when `source` is `startup`, `clear` or `compact`.
    - On `resume` and `fork` it's left out, since the session's transcript already holds it.
    - It's added only when the session's repository has `taskCommits` on. It needs neither Heres running nor Agent status on.
  - **Other MCP clients** get it in the MCP server's instructions, right after the opening sentence, when the server's folder is in a repository with `taskCommits` on.
    - The server leaves it out when the `initialize` request's `clientInfo.name` is Claude Code's, `claude-code`. Claude Code takes it from the hooks, so no session gets it twice.
    - The server's cap for its groups stays 2,000 characters. With the instruction, its total stays under 2,600, below Claude Code's 4,096 even though Claude Code never gets it.
  - **CLAUDE.md's rule changes:** a hook adds nothing to a session except to deliver what the user sent, and, at session start, the instructions of the agent tools the repository's mode turns on. The user approved this change while this plan was being written, and step 3 makes it.
- **Review instructions.**
  - Every review an agent reads carries an `instructions` string, from the review sentences of the tools that are on in its repository's mode, `plainReplies` first. It's left out when neither tool is on, or when there's no review, so Engineering mode's output is unchanged.
  - **Where a review is read:**
    - `heres review`, `--all` and `--wait`;
    - the prompt hook's Send Review;
    - the MCP tools `read_reviews`, `wait_for_review` and `take_send`.
  - The prompt hook's introduction already says the review is in `heres review`'s format, so the delivered JSON carries the field without new prose.
  - **Size.** The field counts toward the size limit. It's never dropped: quoted lines are dropped first, as today.
  - **Reviews and commits.** Today's advice, "Don't commit work under review unless asked", stays in the skill and the MCP instructions. With `taskCommits` on, the review's own sentence is that ask.
- **How the CLI learns a repository's mode.**
  - GitCore already resolves a repository's mode and tools from `modes.json`, keyed by its common dir's `RepoKey`.
  - The CLI reads the file beside the state file, as it reads `settings.json`.
    - The hook takes the common dir from the session's record, else from its folder.
    - The MCP server takes it from its default folder at `initialize`.
    - The review reads take it from each review's window.
  - It only reads the file. The app stays its only writer.
  - **An unreadable `modes.json`:** the agent tools count as off and the failure is reported. The hook and `heres review` write it to stderr. The hook exits 1 when it has nothing else to print, as it does for a recording failure. The MCP server writes it to its log. Reviews are still printed and delivered.
- **Settings.** The two tools' rows in the Modes section gain a cost line, as the agent settings show a cost line for each setting. The token counts come from the caps, which the `modes` reply carries in a new `costs` object.
  - Task commits: "Costs up to about 150 tokens at the start of each agent session in a repository in this mode, and 25 with each review. Applies to new sessions."
  - Plain replies: "Costs up to about 25 tokens with each review an agent reads."
  - No savings level, like the Agent status rows: both instructions are far below the lowest level.
- **What works where:**

  | Agent | Session instruction | Review instructions |
  |---|---|---|
  | Claude Code CLI, with the plugin or hooks added by hand | `heres hook` at session start | the prompt hook, `heres review`, the MCP review tools |
  | Claude Code CLI, with only the MCP server added by hand | none: Claude Code takes it from the hooks | `heres review`, the MCP review tools |
  | Desktop app's Code tab, local session, with the plugin | `heres hook`. Claude's plugin support table lists hooks as loading in the Code tab. Whether the plugin installs from Heres' marketplace there is the roadmap's first open test | as in the CLI |
  | Cursor, Codex and other local MCP clients | the MCP server's instructions | the MCP review tools |
  | Cowork, Claude chat | untested; `agents-outside-cli` | untested |
  | Cloud sessions, hosted builders | none: a cloud repository's CLAUDE.md is `agents-outside-cli` | none: Copy as message is `agents-outside-cli` |

- **Docs:**
  - `docs/settings.md`: the two tools, and that the hook, the review reads and the MCP server read `modes.json`.
  - `docs/claude-code.md`: the session instruction from the hook, and the instructions in reviews.
  - `docs/mcp.md`: the instruction for other clients, and the instructions in the review tools.
  - `docs/cli.md`: `instructions` in `heres review`'s output.
  - README: Product mode's agent instructions.
  - `CLAUDE.md`: the hook rule, the `heres hook` line, and the CLI's Architecture line, which now follows the repository's mode too.

## Out of scope

- Screenshots when something visible changed: `software-views`.
- The instructions in a cloud repository's CLAUDE.md, and Copy as message: `agents-outside-cli`.
- How replies come back from cloud sessions: `draft-status`.
- Heres committing for agents that don't: `heres-versions`.
- Naming the worktrees the desktop app creates, whose naming isn't documented. The instruction reaches only names the agent picks.
- Plain words in the CLI's, the hook's and the MCP server's own texts, as the timeline left them.
- Instructions in a selection Send or `heres selection`.

## Approach

- **GitCore** gains the two switches, off in Engineering and on in Product, and the caps in `AgentCosts`. The Settings `modes` reply gains the costs. A one-call lookup gives a repository's resolved tools.
- **heres-cli** holds the texts beside the hook's introductions and the MCP server's instructions.
  - One function builds a review's `instructions` from resolved tools, and `reviewsJSON` takes it.
  - The hook's `SessionStart` branch and the MCP server's `initialize` both read the repository's tools and use the same session text.
- **The Settings page.** `modes-model.js` turns the reply's costs into the rows' cost lines, and `modes-view.js` shows them as the agent settings rows do.
- **Contracts.** The steps specify them:
  - the `modes` reply's `costs`;
  - the reviews' `instructions`;
  - the hook's `SessionStart` output;
  - the server's `clientInfo` rule.

## Dependencies

None added. Swift 6.4.2 (tools 6.0, Swift 6 language mode), Node 24, macOS 14 and git ≥ 2.36 at runtime, unchanged. Claude Code facts are from its documentation in December 2026 (v2.1.341):

- `SessionStart`'s `additionalContext` is capped at 10,000 characters and reaches the model as a system reminder, as CLAUDE.md does.
- `SessionStart` runs on `startup`, `resume`, `clear`, `compact` and `fork`.
- After compaction, earlier hook context is summarized, and `compact` hooks add theirs again.
- MCP server instructions are cut at 4,096 characters, or at 2,048 before v2.1.296.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Claude Code's `clientInfo.name` | `claude-code`. The documentation doesn't state it, so step 3 captures it from a real session's `initialize` | A different name: the constant changes |
| Duplicate on `resume` and `fork` | Left out on both, since Claude Code replays the transcript, which holds it. A session switched to Product mode and then resumed lacks it until `/clear` or a new session | Claude Code no longer replaying hook context |
| A Claude Code session with only the MCP server, without hooks | No session instruction, while reviews still carry theirs. Product mode in Claude Code needs the hooks, as Agent status and the prompt hook do | Users who add only the server |
| Whether agents follow the session instruction | The step 3 run checks it once: a task in a Product-mode scratch repository ends with a commit with a plain subject and body | Agents not committing: strengthen the wording within the cap |
| A user's own uncommitted edits beside the agent's | Left to Claude Code's commit guidance, which stages the files it changed | Agents committing the user's edits |
| Reviews of changes not saved as a version | Committed once every comment has its reply. Those comments then show Outdated with their replies | — |

## Risk and rollback

- **Blast radius:**
  - the hook's `SessionStart` output, new;
  - the reviews' JSON in every route;
  - the MCP server's `initialize`, which now resolves its folder's repository and reads `modes.json`;
  - the Settings page's Modes rows and the `modes` reply.
- **Read-only guarantee:** unchanged. The CLI reads `modes.json` and never writes it. The MCP server's repository lookup is the read it already runs for push. No git command is added.
- **Stored data:** `modes.json`'s format is unchanged. A stored `taskCommits` or `plainReplies` value is read by this version, and kept and ignored by older ones.
- **What could break:**
  - **Engineering parity.** A mistake could add an instruction in Engineering mode. Tests assert, for a repository in Engineering mode, no `SessionStart` output, no `instructions` field, and the MCP instructions as today.
  - **Agents' commits.** In a Product repository, agents commit without being asked. That's the feature, local and never pushed. Turning off Task commits for the mode stops it in new sessions.
  - **A broken `modes.json`** must not stop the hook recording status or the reviews arriving. Tests cover both.
  - **The hook's exit code.** An unreadable `modes.json` makes `SessionStart` exit 1, which Claude Code shows as a non-blocking hook error. Exit 2 would block, and the hook never uses it.
- **Rollback:** revert the steps' commits on `modes`, or don't merge `modes`. Stored values for the two tools are then kept and ignored, and Reset to Defaults clears them.

## Step index

Expected size: about 900 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | The catalog: Task commits and Plain replies in GitCore, off in Engineering and on in Product, without effect until steps 2 and 3; a repository's tools in one call; their caps in `AgentCosts`; the `modes` reply's `costs`; the rows' names, descriptions and cost lines in Settings; the recorded modes fixture | — | `swift test` (the catalog's order and defaults, a repository's tools, the reply's costs); `node --test` (the costs' check, the rows' cost lines); `swift run make-fixtures`; mock-mode review of `settings.html?mock` |
| 2 | Review instructions: the review sentences; `instructions` in `heres review`, its wait, the prompt hook's Send Review and the MCP review tools; `docs/settings.md`, `docs/cli.md`, `docs/mcp.md`, `docs/claude-code.md`, the skill's `reviews.md` | 1 | `swift test` (the sentences' caps, each route in Product and Engineering mode, an unreadable modes file, the size limit with the field, `reviews.md`'s cap) |
| 3 | The session instruction: `heres hook` on `SessionStart`, and the MCP server's instructions by client; the docs, the README and `CLAUDE.md` | 2 | `swift test` (the hook by source, mode and settings, the server by client and mode, the text's cap, an unreadable modes file); `scripts/build.sh debug`; the `clientInfo` capture; launch, asked first: a task in a Product-mode scratch repository that ends in a plain commit, a review there answered in plain words, and the same task in Engineering mode |
