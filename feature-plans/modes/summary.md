# Modes — plan summary

## Goal

Heres has two built-in modes, each a choice of tool for every region of the window. Engineering mode is today's Heres, unchanged. Product mode (a working name) applies its defaults to today's tools until the later Modes plans add its own. First launch asks for the app's mode, View ▸ Mode gives a repository its own, Settings lists every tool per mode with Reset to Defaults, and a tool that's off offers itself when something arrives for it.

This is step 1, "Tools and modes", of [the roadmap's Modes](../../docs/roadmap.md#modes).

## Scope

- **Branch.** Every Modes plan lands on `modes`, a branch from `main`, through pull requests into it. `modes` merges into `main` once every Modes plan has landed, so this plan can offer Product mode before its own tools exist.
  - On `modes`, `.claude/run-plan.toml` sets `base` to `origin/modes` and its `finish` advice names `modes`. `run_plan.sh` reads that file from the main checkout, so the checkout stays on `modes` while a Modes plan runs.
  - Each run fetches `origin/modes` and starts from it, so plan edits and merged steps are pushed before the next run.
  - The merge into `main` removes `base` and `finish`.
- **The tool catalog**, in GitCore. A region is either a **choice**, one tool among several, or **switches**, each tool on or off:

  | Region | Kind | Tools | Engineering | Product |
  |---|---|---|---|---|
  | Words | choice | Git terms `gitTerms` | Git terms | Git terms |
  | History | choice | Lane graph `laneGraph`: the graph, the branches menu, Follow HEAD, the Agents filter and search | Lane graph | Lane graph |
  | Details | choice | Commit pane `commitPane` | Commit pane | Commit pane |
  | Changes | choice | Files and line diff `lineDiff`: the changed files, the diff with word highlights and its side-by-side layout, Download | Files and line diff | Files and line diff |
  | Working state | switches | Uncommitted `uncommitted`, Worktrees `worktrees`, Ranges `ranges` | all on | Ranges off |
  | Agent | switches | Status `status`, Notes `notes`, Send Selection `selection`, Reviews `reviews` | all on | Send Selection off |
  | Actions | switches | Fetch `fetch`, Pull `pull`, Switch `switch`, New Branch `newBranch`, Remove and Clean Up `cleanUp` | all on | Switch, New Branch and Remove and Clean Up off |

  - Product's own tools (plain words, the timeline, the one scroll, Get latest and the others) join the catalog in later plans, which change Product's defaults. Until then, Engineering's tools stand in.
  - Ids are unique across regions and tools.
- **What a switch hides when off:**

  | Tool | Off hides |
  |---|---|
  | `uncommitted` | the Uncommitted toggle, View ▸ Toggle Uncommitted Changes, the worktree menu's Show Uncommitted Changes |
  | `worktrees` | the worktree switcher and its popover, the worktree menu's Switch to Worktree |
  | `ranges` | the range control, Review Work in the switcher and the worktree menu |
  | `status` | the toolbar's agent status and the switcher's state suffixes |
  | `notes` | the notes bar, notes in the panes, View ▸ Previous Note and Next Note |
  | `selection` | Edit ▸ Send Selection to Agent and ⌘↩, the Send … to Agent items of the context menus |
  | `reviews` | comments in the panes, the review bar, Add Comment, Send Review and ⇧⌘↩, View ▸ Previous Comment and Next Comment, the Comment on … items |
  | `fetch` | the Fetch button, Repository ▸ Fetch, and the Fetch when a window opens |
  | `pull` | the Pull button, Repository ▸ Pull, Switch and Pull |
  | `switch` | switching in the branch popover, Repository ▸ Switch Branch…, the Switch to and Check Out items |
  | `newBranch` | New Branch in the branch popover, Repository ▸ New Branch…, New Branch from Here… |
  | `cleanUp` | the Clean Up… button, Repository ▸ Clean Up…, Remove Worktree… in the switcher and the worktree menu |

  - With Switch and New Branch both off, the status bar shows the branch name without its popover.
  - A tool's state, such as review drafts, notes or an open range, is kept while it's off and shows again when it's turned on.
  - Each choice region has one tool in this plan. The menu items that belong to a choice tool (Find… to Lane graph, Toggle Side-by-Side Diff to Files and line diff) act only while it's chosen.
- **The modes file.** `modes.json` in Heres' Application Support folder, beside `settings.json`:
  - `version` 1.
  - `defaultMode`: `engineering` or `product`, absent until chosen.
  - `repositories`: each repository's own mode, keyed by its common dir's `RepoKey` path, as the window preferences are.
  - `tools`: per mode, only the values that differ from its defaults. A choice region is keyed by the region id with a tool id, and a switch by the tool id with `true` or `false`.
  - **Writes:** writing a default value removes its key, so a later plan's new default reaches every value nobody changed. Reset to Defaults removes the mode's `tools` entry.
  - **Reads:** unknown keys, and a choice naming a tool this version doesn't have, are kept and ignored. A value of the wrong type is an error naming `<key> in <path>`. A missing file means no default chosen, no repository modes and no customizations.
  - Only the app writes it. The CLI doesn't read it in this plan.
- **A repository's mode** is its own, else the app's default, else Engineering. It applies to every worktree page of the repository's window.
  - View ▸ Mode lists Engineering and Product, with the front repository window's mode checked.
  - Choosing a mode gives the repository that mode, and choosing the app default's mode removes the repository's own.
  - Every open window applies a change at once, whether it comes from the menu, Settings or an offer.
- **First launch.** Heres asks for a mode at launch while the modes file has no `defaultMode`. That covers new users, and people updating, who are asked once. Closing the window without choosing asks again at the next launch.
  - The question comes first in the Settings window. New users then see today's introduction and settings, and people updating see the settings.
  - Choosing a mode stores it as the default.
  - An unreadable modes file shows no question. Settings shows the failure instead.
- **Settings.** A Modes section comes before the agent settings:
  - Default mode, for repositories without their own (View ▸ Mode).
  - Tools for one mode at a time, picked with a control: each region's tools with their names and descriptions, a choice region's options, and each switch.
  - Reset to Defaults for the shown mode, enabled when it's customized.
  - When the modes file can't be read, the section shows the error with Reset Modes, which rewrites the file empty.
- **Offers.** When something arrives that needs a tool that's off in the window's mode, the window shows an offer bar instead of dropping it:
  - The offer names what arrived, says the tool is off in this mode, and has Turn On, which sticks in the mode, and Dismiss.
  - **Cases:** an agent's notes (`notes`); a target with a base, from `heres diff` or a Review Work (`ranges`); an uncommitted target (`uncommitted`); review replies (`reviews`); a press of ⌘↩ (`selection`) or ⇧⌘↩ (`reviews`).
  - Turn On shows what arrived. Dismiss drops it.
- **Names.** The working names Engineering and Product are defined once in the page's tools module and once in Swift. The ids `engineering` and `product` are internal and stay when the names change.
- **Docs:**
  - `docs/settings.md` gains a Modes section.
  - The README's Documentation line for Settings mentions modes.
  - `CLAUDE.md` changes the GitCore and app lines of its Architecture, and the rule that Fetch runs once when a window opens, which now needs the Fetch tool on. Approving this plan approves those `CLAUDE.md` edits.

## Out of scope

- Product mode's own tools and its agent-side tools: the later plans in the roadmap's Order.
- The per-file-type renderer choice and the diff header's chooser that offers it: `rendered-changes`, where the first renderer besides the line diff exists.
- The CLI, hook and MCP server reading a repository's mode: `agent-commits`.
- The first-run git check and Connect to Claude: `setup-without-terminal`.
- Modes per worktree, user-defined modes, and panes that move.
- Pruning the repository modes of repositories that no longer exist.

## Approach

- **GitCore owns the catalog, the defaults, the resolution and the file**, as it owns the agent settings' keys, defaults and validation while the page holds their labels. The window's reply, the app's menus and, later, the CLI resolve tools with the same code.
- **The app** keeps the file in a main-actor `ModeStore` that writes through GitCore. Like `AgentStatusStore`, it tells the windows of a change, and their pages get a `modeChanged` event and ask again. Menu validation reads the store.
- **The window page** asks for its mode along with `repoInfo` and `prefs`, before it first renders, so Engineering mode shows every control from the start. A pure module, `web/js/tools.js`, maps tools to controls, context-menu actions, keys and arriving targets.
- **The Settings page** asks for the modes with their own request, so the Modes section and the agent settings fail separately.
- **Contracts.** The steps specify them:
  - Window page: `mode` → `{ mode, own, choices, on, error }`, `turnOnTool { tool }`, and the `modeChanged` event.
  - Settings page: `modes`, `setDefaultMode { mode }`, `setTools { mode, changes }`, `resetTools { mode }`, `resetModes`.
  - An unreadable modes file answers `mode` with Engineering's defaults and the error, so the window stays usable and shows why.

## Dependencies

None added. Minimum macOS stays 14.

## Open questions and defaults

- **The modes' names** (Open in the roadmap): the working names ship on `modes`. Renaming changes the two name tables and the docs, and the ids stay.
- **CI on `modes`:** `.github/workflows/ci.yml` runs on `main` only.
  - Default: unchanged. `run-plan`'s gates run `swift test`, the web tests and a debug build for each step, and CI runs on the pull request from `modes` to `main`.
  - Adding `modes` to the workflow's branches would run CI on each step's pull request, which is worth it if others open pull requests into `modes`.
- **The first-launch texts** describe each mode as it will be when finished, since they ship only on `modes` until Product mode's plans have landed.

## Risk and rollback

- **Blast radius:**
  - every control, menu item, context-menu item and key that belongs to a switch;
  - the first launch;
  - the Settings page;
  - Fetch when a window opens;
  - a new file in Application Support.
- **Read-only guarantee:** unchanged. No git command is added, and Fetch when a window opens now also needs the Fetch tool on.
- **What could break:**
  - **Engineering parity:** a gating mistake could hide a control in Engineering mode. The tools module's tests assert that Engineering's defaults show every control, and each page step reviews `?mock` in Engineering mode against today's.
  - **Shortcuts:** a menu item hidden too late could let its key equivalent act. Off tools' items are disabled as well as hidden, and the page gates ⌘↩ and ⇧⌘↩ itself.
  - **Agents in Product repositories:** `heres notes`, `heres diff` and review replies reach the offer bar instead of disappearing. An agent asking for ⌘↩ gets an offer of Send Selection. `heres selection --wait` times out if the user dismisses the offer.
  - **Stored data:** `modes.json` is new. `settings.json` and the `UserDefaults` preferences don't change, and older versions of Heres ignore the new file.
- **Rollback:** revert the steps' commits on `modes`, or don't merge `modes`, and delete `modes.json` from `~/Library/Application Support/io.github.trenchrun.heres/`.

## Step index

Expected size: about 2,500 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | GitCore: the tool catalog with both modes' defaults, `modes.json` read, written and reset, the repository's mode and resolution, the Settings page's and the window page's new request kinds, and the recorded fixtures; `CLAUDE.md`'s GitCore line | — | `swift test` (the catalog's ids; reads, writes, defaults removed, unknown keys and tools kept and ignored, wrong types refused; the repository's mode; Product's resolved tools; the request kinds' decoding and refusals); `swift run make-fixtures` |
| 2 | The app: `ModeStore`, `mode`, `turnOnTool` and `modeChanged` in `Bridge`, the Settings kinds in `SettingsBridge`, View ▸ Mode, off tools' menu items, and the first-launch rule; `CLAUDE.md`'s app line | 1 | `swift test` (the store on a temporary folder: changes reported, an unreadable file's fallback, the menu items' tools, the first-launch rule; `SettingsBridge`'s modes kinds); debug build; launch, asked first: View ▸ Mode's check and Product mode's hidden menu items |
| 3 | The window page applies its mode: `tools.js`, the controls, context-menu items, keys and Fetch when a window opens that follow the switches, and mock mode's `mode` and `?mode=`; `CLAUDE.md`'s Fetch rule | 1 | `node --test` (Engineering shows every control; each switch's controls and menu actions; the reply's parsing and rejections); mock-mode review of `?mock` against today's page, of `?mock&mode=product` and of `?off=` |
| 4 | Offers: the offer bar for notes, ranges, uncommitted targets, review replies, ⌘↩ and ⇧⌘↩, Turn On and Dismiss, and mock mode's `turnOnTool` | 2, 3 | `node --test` (the tool each target and key needs; the offer's text); mock-mode review of `?mock&off=notes&notes`, a range target in Product mode, ⌘↩, Turn On, Dismiss and a failed Turn On |
| 5 | Settings: the first-launch mode question and the Modes section, mock mode's modes kinds and failures; `docs/settings.md` and the README | 2, 3 | `node --test` (the modes reply's parsing and rejections; the rows of each mode; Reset's state); mock-mode review of `settings.html?mock`, the first-launch question for a new user and for someone updating, and an unreadable modes file |
