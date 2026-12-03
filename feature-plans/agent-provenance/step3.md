# Step 3 — The agent icon in the page

## Goal

The log and the details pane mark agent commits with Heres' agent icon. Hovering the icon names the agent. An Agents toggle filters the log to agent commits, and ignored `heres.agent` values get a notice. The README documents agent commits.

## Files affected

- `web/icons/agent.svg` (new): the agent icon the user picks from the candidates.
- `web/js/log-view.js`: the icon and its tooltip before the author's name.
- `web/js/details-view.js`: the Agent row.
- `web/index.html`: the Agents toggle.
- `web/js/main.js`: patterns and agents on each load, the toggle, filter and navigation rules, the notice, and reloads when patterns change.
- `web/css/app.css`: the icon and the toggle.
- `README.md`: a "What it does" line and an "Agent commits" section.

## Change surface

### The icon

- **A pick, made first.** Draw four candidates for this project:
  - a sparkle (a four-pointed star with a small companion);
  - a bot head (a rounded face with two eyes and an antenna);
  - a terminal prompt (`>_` in a rounded square);
  - a chip (a square with pins).

  None may resemble a vendor's mark.
- **The review page** shows each candidate:
  - enlarged;
  - at its real size, before the author's name in sample log rows, light and dark, unselected and selected;
  - in the Agents toggle.

  The user's pick becomes `web/icons/agent.svg`. This is a gate: finish the work that doesn't depend on the pick, then ask. With review gates off, take your recommendation and list it under Decisions.
- About 12 px, single-colour, and using no third-party mark.
- It takes the text colour: dim in the Author column, white in a selected row, and right in light and dark mode.
- It doesn't take the pointer from the row: clicking it selects the commit, as clicking the row does.

### Log view

- `setData` takes `agents`, from `logAgents`, beside the commits.
- **Agent commit:** the Author column shows the icon, then the author's name. The name still ellipsizes and the icon stays visible.
  - Hovering the icon shows `agentTitle(agents)`.
  - The rest of the column keeps today's `author <email>` tooltip.
- **Other commits:** unchanged.

### Details pane

- `setCommit` takes `agents` for the commit.
- **With agents:** after Author and Committer, a row labelled Agent (Agents for several) lists each agent as the icon followed by `agentLine(agent)`.
- **Without agents:** no row.

### Toolbar toggle

- An Agents toggle sits just before the search field. It shows the icon and "Agents", and is pressed while on.
- **Visible:** while any loaded commit has an agent, or while the toggle is on.
- **Hidden:** while off and no loaded commit has an agent.
- **On:** the log shows `filterCommits(commits, query, agents)`, without graph lines as with a search, and "No matching commits" when none match.
- **Off:** today's search alone.
- It takes no focus from the log, like the Uncommitted toggle. It isn't saved, so new windows start with it off.

### Page rules (`main.js`)

- **Each history load:**
  - `parseAgentPatterns` reads the refs reply, and `logAgents` computes the agents. The log view and the details pane get them.
  - Agents are kept in state beside `commits`.
- **Reloads:** a change in the refs reply's `agentPatterns` re-shows the history, as a change in `forEachRef` or `head` does today.
- **Notice:** when `ignored` isn't empty after a load, the toolbar notice shows `ignoredPatternsNotice(ignored)`.
- **Showing a commit the filter hides** turns the toggle off, as the search is cleared today. This covers a click on a parent, a note or review comment, a target, and Follow HEAD (the `isFilteredOut` and `showCommit` path).
- Escape in the search clears only the search.

### README

- **"What it does":** a line on agent commits (the icon, the Agents filter) and worktree labels. Step 4 completes the worktree part.
- **New "Agent commits" section under Usage:**
  - the built-in agents and what each matches (the summary's table);
  - `heres.agent` with its two forms and `*`, for example `git config --global --add heres.agent '*@agents.corp.example'`;
  - that a change shows after ⌘R.

## Verification

- The icon pick, on its review page (see The icon).
- `node --test 'web/test/**/*.test.js'` passes. No new pure logic: the texts and the filter were tested in step 2.
- Mock-mode review in Safari (`scripts/dev.sh`, then `?mock`), on the scripted fixture:
  - "Add feature A", "Add b", "Add c", "Add d" and "Work on x" show the icon before the author. "Copy main" and every other commit show none.
  - Hovering the icon on "Work on x" shows `Codex, co-author: Codex <noreply@openai.com>`. On "Add c" it shows `Copilot, author: Copilot <198982749+Copilot@users.noreply.github.com>`.
  - The icon stays visible when the Author column is narrowed. It turns white on the selected row in the focused log, and follows dark mode.
  - The details pane of "Work on x" has an Agent row for Codex, without Jane Doe. "Add d" lists Corp Bot. "Edit main" has no row.
  - The Agents toggle shows the five agent commits. With "codex" typed in the search, it shows only "Work on x". With "zzz", it shows "No matching commits".
  - Searching "jane" with the toggle off finds "Copy main" and "Work on x".
  - With the toggle on, select "Add feature A" and click its parent "Rename util" in the details pane: the toggle turns off and "Rename util" is selected.
  - In the recorded empty range (base and head both "Empty commit"), the toggle is hidden while off, and stays visible while on.
  - Clicking the toggle leaves the keyboard focus in the log.
