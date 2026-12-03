# Agent context — plan summary

## Goal

Heres' agent features cost an agent as little context as they can. Reads print the least by default, with `--all` for the rest, and the skill loads in parts. A Settings window turns off each feature that costs context, and states what it costs and what turning it off saves. Heres shows the window at first launch.

## Scope

- **Lean reads:**
  - `heres selection` prints one window: the most recently focused window of the current directory's repository, in any of its worktrees, matched by common dir. When none of that repository's windows is open, or the directory isn't in a repository, it prints the most recently focused window of any repository. With no window open, it prints `{"version": 1, "windows": []}`.
  - `heres selection --all` prints every window, as `heres selection` does today.
  - `heres review` prints the repository's reviews with only their comments that have no reply yet, from any Send. A review with none is left out. It takes the latest Send of each review it prints.
  - `heres review --all` prints every sent comment with its reply, as `heres review` does today.
  - The waits are unchanged: `heres selection --wait` prints the one window that sent, and `heres review --wait` the Send's comments. `--all` with `--wait` is a usage error.
- **The settings file:**
  - It is `settings.json`, beside the state file in Heres' Application Support folder: `{"version": 1, "links": true, "promptHook": true, "sizeLimit": 25000, "quotedLines": true}`.
  - The app writes it. The CLI and the hook read it on each run.
  - A missing file means the defaults, and a missing key its default. Unknown keys are ignored on read and kept on write.
  - A version other than 1, a value of the wrong type, or a `sizeLimit` other than 25,000, 12,000 or 6,000 is an error naming the file and the key.
- **Settings.** Costs are shown in tokens, at 4 characters a token, from GitCore's constants.

  | Setting | Key | Default | What it does | Off, or lower | Cost shown |
  |---|---|---|---|---|---|
  | Links unprompted | `links` | on | The `heres-links` skill triggers whenever the agent points at history | `heres-links` gets `disable-model-invocation: true`, so its description leaves every session. Agents link only while the `heres` skill is loaded, which happens when the user asks for Heres. Takes effect in new sessions | Its description in every session (≤ 300 characters), and the skill each time it loads (≤ 2,000) |
  | Prompt hook | `promptHook` | on | `heres hook` adds a Send for the session's repository to the next prompt | `heres hook` prints nothing and takes nothing. Sends wait for a `--wait` or `heres review` | Only what the user sends: up to the smaller of 9,000 characters and the size limit, per Send |
  | Size limit | `sizeLimit` | 25,000 | The most characters Heres hands an agent at once | 12,000 or 6,000. The selection keeps its first lines. Reviews drop their quoted lines first and never drop comments. The hook uses the smaller of 9,000 and the limit | The limit, per read or Send |
  | Quoted lines in reviews | `quotedLines` | on | Each comment carries the diff lines it is on, as the user saw them, up to 400 | `diffLines` is left out of `heres review`, its `--wait` and the hook | Up to 400 lines per comment |

- **The skill in parts:**
  - **`skills/heres-links/`:** linking only.
    - Its description triggers it whenever the agent points the user at specific history, and is at most 300 characters.
    - `SKILL.md` is at most 2,000 bytes.
  - **`skills/heres/`:** used on request.
    - Its description triggers it only on asks for Heres: showing something in Heres, a walk-through with notes, the user's selection, a Send to wait for, and a review. It is at most 500 characters.
    - `SKILL.md` is a core of at most 4,000 bytes: what Heres is, linking in short, when to use each command and which reference file to read first, and the errors.
    - The reference files `opening.md` (opening and ranges), `notes.md`, `selection.md` and `reviews.md` are at most 4,000 bytes each.
  - Tests enforce every cap.
- **Skills installed from the app:**
  - The bundle carries `skills/` in `Contents/Resources`.
  - At each launch, and when `links` changes, Heres writes `heres` and `heres-links` into `skills/` in its Application Support folder. When links are off, it adds `disable-model-invocation: true` to `heres-links`' frontmatter.
  - `install.sh` links `~/.claude/skills/<name>` and `$CLAUDE_CONFIG_DIR/skills/<name>` to those folders, in place of the checkout.
- **The Settings window:**
  - It opens from Heres ▸ Settings… (⌘,).
  - It is a web page, `web/settings.html`, in a WKWebView, with a bridge of its own: `settings`, `setSettings` and `resetSettings`.
  - Each change applies as it is made.
  - Mock mode runs it at `settings.html?mock`.
- **First launch:** without `settings.json`, the Settings window opens with an introduction, and Heres writes the defaults as it shows it.
- **Docs:**
  - The README covers the lean reads, the two skills and their links, the Prompt hook's setting and a Settings section.
  - `CLAUDE.md` covers the commands, the install line and the architecture. Approving this plan approves the `CLAUDE.md` edits its steps list.

## Out of scope

- The MCP server's settings (push notices, tool groups), its lean reads, and sending a Send's notice only to the window's worktree. These are in the `mcp-server` plan, which runs after this one.
- `agent-status`'s switches, which that plan adds as settings.
- `heres settings` in the CLI. The Settings window is the only writer, and the CLI only reads.
- Measuring the installed skills' sizes at runtime.
- A setting for the `heres` skill. It loads only when the user asks for Heres. Users who want it gone remove its link, or turn it off in Claude Code's `/skills`.
- A hook limit separate from the size limit.
- Scoping `heres selection --wait` to a repository.
- The page's preferences in `UserDefaults`, which are unchanged.
- Packaging as a plugin (`agent-plugin`).

## Approach

1. **GitCore** gains two types:
   - `AgentSettings`: the model, its file, reading it (nil when the file is missing) and writing changes merged into it.
   - `AgentCosts`: the skills' caps, the hook's 9,000-character limit, the size limits and the quoted-line maximum. It is the one source for the tests, the CLI and the Settings page.
2. **The CLI:**
   - It reads the settings for the selection, the reviews, the waits and the hook.
   - `heres selection` finds the current directory's common dir through `GitClient.open`, as `heres review` already does.
   - The reviews' filter and budget sit beside the hook's.
3. **The skills:**
   - They are split by what triggers them, so that the default, links on, loads about 400 tokens in a conversation that cites history, not the whole skill.
   - Heres keeps its own copies in Application Support, so the skills always match the installed app.
   - The links setting changes one line of frontmatter.
4. **The Settings page:** a pure module turns the `settings` reply into rows and cost text, and the view renders them. Mock mode replays a reply that `make-fixtures` records from GitCore.
5. **The app:**
   - A `SettingsBridge` decodes a `SettingsRequest`, writes the file, and rewrites `heres-links` when `links` changes.
   - A `SettingsWindowController` hosts the page.
   - The app adds the menu item and the first-launch check.

## Dependencies

- No new packages or tools, and no new git commands. `heres selection` now runs the read-only calls `GitClient.open` makes, as `heres review` does.
- Unchanged: Swift 6.1.2, macOS 14 and Node 24.9. Git ≥ 2.31 at runtime, or 2.36 once `agent-provenance` lands.
- Claude Code 2.1.335. The facts below come from code.claude.com/docs `skills`, `hooks` and `tools-reference`:
  - A skill's description in the listing, with `when_to_use`, is cut at 1,536 characters.
  - The listing's budget is 1 % of the context window. Past it, the descriptions of the least-used skills are dropped.
  - `disable-model-invocation: true` takes the description out of context. The user can still run `/name`.
  - Files beside `SKILL.md` load only when read. The docs advise keeping `SKILL.md` under 500 lines.
  - `skillOverrides` turns personal skills off, but not plugin skills.
  - A hook's `additionalContext` is capped at 10,000 characters. Past that, it is saved to a file, and only its path and a 2,000-character preview reach the session.
  - Bash output is inline up to about 30,000 characters. Past that, it is saved to a file, with a preview.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| How the links setting reaches the skill | Heres keeps both skills in its Application Support folder and toggles `disable-model-invocation` on `heres-links` (chosen). A setting can change triggering only by changing the file Claude Code reads | Claude Code reading a skill toggle Heres could set |
| `heres review`'s default | Every comment still without a reply, from any Send (chosen). An unreplied comment from an earlier Send isn't hidden | — |
| The Settings UI | A web page in a WKWebView, with its own bridge (chosen) | — |
| The costs shown | GitCore's constants: the skills' caps, which tests enforce, and the settings' own limits. A GUI app can't find `CLAUDE_CONFIG_DIR`, and Heres writes the installed skills itself, so the caps hold | — |
| `heres settings` | None. One writer, the app, and the file is JSON | A setup without the app's window, such as an SSH session |
| First launch | The Settings window with an introduction, when `settings.json` is missing. Heres writes the defaults as it shows it, so the window shows once | — |
| `heres selection` without a window of the directory's repository | The most recently focused window of any repository. Its `repo` says which, and the skill tells agents to check it | Agents acting on another repository's selection: print no window instead |
| The hook's limit | The smaller of 9,000 and the size limit, with no setting of its own. A lower hook limit alone turns reviews into a pointer to `heres review`, which costs a call | — |
| The size limit's values | 25,000 (under Claude Code's 30,000 inline Bash output), 12,000 and 6,000 characters | — |
| A review over the size limit | It drops its quoted lines. If it is still over, it prints whole, since dropping comments would lose them | — |
| An unreadable settings file | The CLI and the hook exit 1, naming the file and the key. The page shows the error with Reset to Defaults | — |
| When a change applies | The CLI's settings on its next run. Links in new Claude Code sessions | — |
| Where a skill's frontmatter changes | Only `heres-links`' `disable-model-invocation` line. The bundled text is otherwise copied as is | — |

## Risk and rollback

- **Agents' output changes:** `heres selection` and `heres review` print less by default. The skill describes `--all` from the same step, and the hook and the waits print the same shapes.
- **The skills' location moves:**
  - `install.sh` replaces the links into the checkout with links into Application Support. They resolve once Heres has run.
  - If Heres can't write the skills, the links dangle and Claude Code doesn't see the skills. The error goes to the log and to the Settings page under Links.
- **The settings file:**
  - A broken file stops the selection and review reads, and the hook, with a message naming the key. The hook's exit 1 lets the prompt go ahead without the Send.
  - Notes, opens and links don't read the file.
- **Stored state:**
  - `settings.json` and `skills/` in Application Support are new, and Heres never deletes them. Quitting still deletes the state file, the delivered markers, and the note and reply folders.
  - `UserDefaults` is untouched.
- **Read-only guarantee:** unchanged. No git command is added, and the settings, the skills and the page write only to Heres' Application Support folder.
- **Rollback:**
  - Revert the steps' commits.
  - Delete `settings.json` and `skills/` from `~/Library/Application Support/io.github.trenchrun.heres/`.
  - Run the earlier `install.sh` to link the skill to the checkout again.

## Plans that build on this one

- **`mcp-server`:**
  - Its reads take this plan's lean defaults and settings.
  - Its step 4 adds the push and tool-group switches to `AgentSettings` and the page.
  - Its notices go to the window's worktree.
- **`public-release`:** its Homebrew caveats link both skills from Heres' Application Support folder.
- **`agent-plugin`** and **`agent-status`:** their backlog entries record how a plugin's skills and new switches fit these settings.

## Step index

Expected size: about 2,000 lines, including tests and the skills' text.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Lean reads and the settings file in the CLI. `AgentSettings` and `AgentCosts` (limits). `heres selection [--all]` and `heres review [--all]`. The size limit, quoted lines and the prompt-hook switch in the reads, the waits and the hook. Help, README, `CLAUDE.md` and the skill's paragraphs | — | `swift test`: the file's read, write, defaults and errors; the window chosen for each case; unreplied comments; budgets at each limit; no hook output, nothing taken and no git when the hook is off; `--all` parsing and usage errors |
| 2 | The skill in parts, installed from the app. `heres-links`, and `heres` with its core and reference files. Caps in `AgentCosts` and size tests. `build.sh` bundles `skills/`. The app writes them to Application Support at launch, toggling `heres-links` by the setting. `install.sh` links there. README and `CLAUDE.md` | 1 | `swift test`: every cap, the frontmatter toggle, and writing into temporary folders that replace stale files; `scripts/install.sh`; launches, asked first: a Claude Code session lists both skills, and with `links` off in a hand-edited file it lists only `heres`; skill review |
| 3 | The Settings page in mock mode. `SettingsRequest` and the `settings` reply in GitCore. `web/settings.html`, its pure module and view, the mock bridge's kinds, and the fixture `make-fixtures` records | 1, 2 | `swift test`: decoding, the reply; `node --test`: rows, cost text, the reply's checks, mock kinds; `swift run make-fixtures`; mock-mode review of ready, first launch, unreadable file with reset, a failed save and a skills error |
| 4 | The Settings window in the app. `SettingsBridge`, `SettingsWindowController`, `WebView` for any page, Heres ▸ Settings… (⌘,), first launch, and rewriting `heres-links` on a change. README and `CLAUDE.md` | 3 | `swift test`: the bridge's replies on a temporary folder, including writes, reset, and the skills rewritten when `links` changes; launches, asked first: first launch shows the window once, ⌘, opens it, and each change reaches `settings.json`, the CLI and the skills |
