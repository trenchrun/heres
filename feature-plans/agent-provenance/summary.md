# Agent provenance — plan summary

## Goal

Show which history agents wrote. Commits an AI coding agent co-wrote or authored get an agent icon and can be filtered to. The labels of branches and detached HEADs checked out in other worktrees, where parallel agents work, are marked.

## Scope

- **Agent commits.**
  - A commit is an agent commit when its author, or a `Co-authored-by` trailer, matches a built-in agent or a `heres.agent` pattern.
  - **Built-in agents.** Identities match case-insensitively. Each rule applies to the author and to the co-authors, unless it says otherwise.

    | Agent | Matches |
    |---|---|
    | Claude | email `noreply@anthropic.com` |
    | Codex | email `noreply@openai.com` |
    | Copilot | name `copilot-swe-agent[bot]`, or an email ending in `+copilot@users.noreply.github.com` |
    | Cursor | name `Cursor Agent`, or name `Cursor` with an email ending in `@cursor.com` |
    | Aider | an author name ending in ` (aider)`, or a co-author name starting with `aider (` |
    | Jules | name `google-labs-jules[bot]`, or an email containing `google-labs-jules[bot]@` |
    | Devin | name `devin-ai-integration[bot]`, or an email containing `devin-ai-integration[bot]@` |

  - **`heres.agent` patterns.** The multi-valued git config key `heres.agent`, from any config file git reads for the repo (system, global, local, includes), adds agents:
    - A value containing `@` matches the email; any other value matches the name.
    - `*` matches any run of characters, the match covers the whole email or name, and case is ignored. Examples: `bot@corp.example`, `*@agents.corp.example`, `Corp Bot*`.
    - The agent's name is the matched identity's name, or its email when the name is empty.
    - A built-in agent takes precedence when an identity matches both.
    - A value that is empty, or holds only `*` and spaces, is ignored. After a load, the toolbar's notice names it: `heres.agent "<value>" is ignored: it would match every name or email.`
    - Patterns are read with the refs, so a change shows after the next refresh (⌘R, or any ref change).
  - Trailers are the commit message's trailer block, as git parses it: `Co-authored-by` in any case, folded values unfolded, and no trailer lines in the subject or in a paragraph followed by more text.
- **The agent icon.**
  - One icon drawn for Heres, the same for every agent, in the text colour, so it follows light and dark mode and selected rows. No third-party logos.
  - The user picks it in step 3, from four candidates on a review page: a sparkle, a bot head, a terminal prompt and a chip.
  - **Log:** the icon sits in the Author column, before the author's name. Hovering it names each agent and the identity it matched, one per line, as `Claude, co-author: Claude Sonnet 5 <noreply@anthropic.com>` or `Copilot, author: Copilot <…>`. A commit shows one icon, however many agents match it.
  - **Details pane:** an Agent row (Agents for several) shows the icon and each agent's name, with the matched identity, for example `Claude (co-author: Claude Sonnet 5 <noreply@anthropic.com>)`.
- **Filtering.**
  - The search also matches co-authors' names and emails.
  - An Agents toggle in the toolbar, beside the search field, shows the icon and "Agents". While it's on, the log shows only agent commits, combined with any search text, and "No matching commits" when none match.
  - The toggle hides while no loaded commit is an agent commit, unless it's on. It isn't saved, and it takes no focus from the log.
  - Showing a commit the toggle hides, such as from a note, a review comment, a target or Follow HEAD, turns it off, just as the search is cleared today.
- **Worktrees.**
  - `git worktree list --porcelain -z` is read with the refs.
  - "Other worktrees" means every worktree except the window's own (the one whose path is the repo's top level), bare entries and prunable ones (folder gone).
  - **A branch checked out in another worktree:** its label gets a worktree mark. Its tooltip adds `checked out in <path>`, and `, locked: <reason>` (or `, locked`) when locked.
  - **Another worktree on a detached HEAD:** its commit gets a worktree label showing the folder name. Its tooltip reads `Detached HEAD of the worktree at <path>`, plus the lock. Several such worktrees on one commit get a label each.
  - **The All branches scope** also lists the commits reachable from other worktrees' detached HEADs, so commits an agent made on a detached HEAD (the Codex app's default) show.
  - **Refresh:** a worktree that checks out another branch or commit, is added, removed, locked or unlocked refreshes the labels, as a ref change does.
  - The details pane shows the same labels as the log.
- **Git floor.** Git 2.36 or later at runtime (from 2.31), for `worktree list -z`. Apple's git from Command Line Tools 16 is 2.39.
- **Docs:** README's feature list and an "Agent commits" section (the built-in list and `heres.agent`), worktree labels, and the runtime git floor.

## Out of scope

- **Sessions:** linking commits to the Claude Code session that wrote them, and the `Claude-Session` and `Agent-Logs-Url` trailers as links. The backlog's `agent-sessions` entry keeps this as research, to investigate before planning.
- **Per-agent logos:** Anthropic, OpenAI and GitHub require written permission to show their logos and forbid recolouring them.
- A settings UI for agent patterns, and turning off a built-in agent.
- Matching the committer: Aider's committer-only ` (aider)` marks commits of the user's own changes.
- A worktree list pane, opening a worktree in a new window from its label, worktrees in the branch selector, and other worktrees' uncommitted changes.
- Refreshing when a worktree's folder is deleted outside git: the next refresh drops its labels.
- A menu command or shortcut for the Agents toggle, and saving it.
- Agent marks in the CLI, the selection report and the MCP server.

## Approach

1. **Reads.** Verified on Apple git 2.39.5 in scratch repos:
   - **Co-authors** are a seventh log field: `%(trailers:key=Co-authored-by,valueonly,unfold,separator=%x1f)`, values separated by U+001F. Git matches the key case-insensitively, unfolds folded values and ignores trailer-like lines outside the trailer block. Every option exists in git 2.31. On 50,000 commits, a third of them with a trailer, the log took 233 ms instead of 210 ms and its output grew 12 %.
   - **Worktrees:** `worktree list --porcelain -z`. Each line ends with NUL, and each record ends with an empty line. A record has `worktree <path>`, then `bare`, or `HEAD <hash>` with `branch <ref>` or `detached`, then optionally `locked[ <reason>]` and `prunable <reason>`. An unborn HEAD reads as forty zeros. Paths are real paths, as `rev-parse --show-toplevel` prints them, also when a worktree was added through a symlink. The main worktree comes first. Listing never prunes, and `.git` was unchanged after the read.
   - **Patterns:** `config -z --get-all heres.agent` prints each value followed by NUL, or exits 1 with no output when the key is unset.
   - **Detached HEADs in the log:** `log … --branches --remotes --tags HEAD --end-of-options <hash>… --` lists commits reachable only from those hashes.
   - Both new subcommands are reads: GitCore gains only these builders for `worktree` and `config`.
2. **Bridge.** The `refs` reply gains the raw outputs `worktrees` and `agentPatterns`. The `log` request's `all` scope takes optional `heads`: other worktrees' detached HEADs, which the page reads from the refs reply.
3. **Page.**
   - `parseLog` reads the co-authors.
   - `agents.js`, a pure module, holds the built-in table, reads the patterns and returns each commit's agents.
   - `filter.js` adds co-authors and the agents-only filter.
   - `parseWorktrees` reads the list.
   - `labels.js`, a pure module, takes over `refLabels` from the log view, with the worktree marks and labels.
   - The views draw what these modules return.
4. **Fixtures.** The scripted repo gains agent commits and worktrees; the recorder replaces temporary paths with `/fixtures/…`. Subjects stay as they are; the hashes of commits whose messages change, and of their descendants, change on regeneration.

## Dependencies

None new. Swift 6.1.2, Node 24 and macOS 14, unchanged. Git ≥ 2.36 at runtime, up from 2.31, for `worktree list --porcelain -z`. Every Command Line Tools and Xcode version the README accepts ships git 2.39 or later.

## Open questions and defaults

- **Codex's trailer** comes from a search summary of OpenAI's config reference (`Codex <noreply@openai.com>`). If the real email differs, the row changes; nothing else does.
- **Cursor's co-author email** isn't documented. The rule needs the name `Cursor` with an `@cursor.com` email, or `Cursor Agent`, so a guessed address can't produce false matches.
- **Copilot in VS Code** (`git.addAICoAuthor`) has no documented identity. It's covered if it uses Copilot's GitHub noreply address. Otherwise, a row is added once the identity is known.
- **A detached worktree's label** shows the folder name. Some tools name the folder after the repo (Codex's folder naming isn't documented), so the tooltip carries the full path.
- **`heads`** is capped at 1,000 per request. The page passes every other worktree's detached HEAD, deduplicated. More than 1,000 makes the log fail with an error naming the field.

## Risk and rollback

- **Blast radius:** the log and refs reads every window makes, the log parser, the ref labels in the log and details pane, and the filter. No stored preferences, state files or CLI output change.
- **Read-only guarantee:** `worktree list` and `config --get-all` were checked to leave `.git` unchanged, and listing never prunes a stale worktree. Both run under the existing read environment (no optional locks, no transports).
- **What could break:**
  - With git older than 2.36, the refs request fails, and the log shows git's error in place of the commits.
  - Dev fixtures recorded before step 1 (`web/dev-fixtures/`, untracked) no longer parse in mock mode. Re-record them with `swift run make-fixtures --from <repo>`.
  - A false agent match marks a human commit. The built-in rules use fixed emails and bot names, and patterns are opt-in.
- **Rollback:** revert the steps' commits. There's nothing to migrate: `heres.agent` values become unused config.

## Step index

Expected size: about 1,400 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | GitCore reads: the co-author log field, `worktree list`, `heres.agent` patterns, the `all` scope's `heads`, the refresh rule for other worktrees, RepoBuilder helpers, the recorder's path rewrite, `parseLog`'s co-authors | — | `swift test`: arguments, decoding and rejections, integration on temporary repos (trailers, worktrees of each kind, patterns set and unset, a detached-only commit in the log, `.git` unchanged); `node --test`; `swift run make-fixtures` changes only the new field and outputs |
| 2 | Agent detection and filtering: `agents.js`, the search's co-authors and the agents-only filter, agent commits and a `heres.agent` pattern in the scripted repo | 1 | `node --test` (each built-in rule and its near misses, patterns, precedence, the scripted commits' agents, filtering); `swift run make-fixtures` |
| 3 | The agent icon in the page: the icon pick, the log's icon and tooltip, the details pane's Agent row, the Agents toggle, the ignored-pattern notice, README | 2 | The icon pick on a review page; `node --test`; mock-mode review in Safari of each state on the scripted fixture |
| 4 | Worktrees in the page: worktrees in the scripted repo, `parseWorktrees`, `labels.js`, the marks and labels in the log and details pane, detached HEADs in the All branches log, README | 1, 3 | `node --test`; `swift run make-fixtures`; mock-mode review in Safari; a launch, asked first, on a scratch repo with worktrees to check refresh |
