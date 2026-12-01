# Agent pointing — plan summary

## Goal

An agent points at exact diff lines in Heres, can update Heres without taking focus, and cites history as `heres://` links the user clicks.

## Scope

- **Lines:**
  - `heres --commit <rev> --file <path> --lines <n>[-<m>] [--side old|new]` selects lines in the file's diff. `new`, the default, numbers lines in the commit; `old` numbers them in the compared parent, the first parent as when clicking.
  - `--lines` requires `--file`; `--side` requires `--lines`.
  - The page scrolls the first line to the middle of the diff pane and selects the lines as one text selection, from the first to the last, as a drag would. `heres selection` then lists them. In the unified layout the selection also covers the other side's lines between them.
  - Notices: when some or none of the lines are in the diff (it shows only changed lines and their context), and when the file has no text diff.
  - A large diff keeps its Show diff gate; the lines are selected once the user shows it.
- **Background:** `heres --background …` updates the window without activating Heres or changing which of its windows is key or in front.
  - With no window for the repo, it opens one that doesn't become key: in front of Heres' other windows when Heres is inactive, which leaves it behind the active app, and behind Heres' key window when Heres is active.
  - When Heres isn't running, it launches in the background.
- **Links:** `heres link` takes `heres`'s arguments except `--background`, runs the same checks (repo, revision resolved to a full hash, file made repo-relative, lines), and prints the `heres://open` URL. A clicked link opens in the foreground. A folder named `link` opens as `heres ./link`.
- **URL:** `heres://open` gains `lines=<n>[-<m>]`, `side=old|new` (`new` when absent) and `background=1`, validated by `OpenTarget`. The URL encodes `(` and `)`, so it is always one Markdown link destination.
- **Skill:**
  - The agent cites commits, files and lines as Markdown links built with `heres link` whenever it points the user at specific history, unprompted. The skill's description loads it for that.
  - It runs `heres` only when the user asks, with `--background` when the user asked Heres to follow along. Even a background open replaces what the window shows.
  - `--lines`, `--side` and `--background` are documented.
- **Docs:** README and `CLAUDE.md` commands.

## Out of scope

- Several line ranges in one target: WebKit's text selection holds one range.
- Marks that outlast the selection, such as notes under lines: `agent-notes`.
- Showing lines outside the diff's hunks (expanding context): a v2 candidate in `log-viewer/summary.md`.
- Lines in uncommitted changes and ranges: `working-tree` and `range-review` extend the target.
- Choosing a merge parent for `--side old`.
- Checking in the CLI that the lines are in the diff: the window's notice reports it, as for `--file`.
- `heres link` printing Markdown: the agent writes the label.

## Approach

1. **GitCore.**
   - `LineRange` in `Values.swift`: a side (`old`, `new`), and start and end lines with 1 ≤ start ≤ end, read from and written as `<n>[-<m>]`. The CLI and the URL both parse through it.
   - `OpenTarget` gains `lines` and `background`. It still rejects unknown parameters, so an older app tells a newer CLI what it lacks.
2. **CLI.** `--lines`, `--side`, `--background` and the `link` subcommand. Syntax mistakes are usage errors (exit 2). `open` and `link` share the checks that build the target; `open` sets `NSWorkspace.OpenConfiguration.activates` to `!background`.
3. **Page.**
   - The pure `diff-selection.js` maps a line target to the positions of the shown rows (the inverse of `selectedLines`), and says whether all, some or none of the lines are shown.
   - The diff view selects and scrolls to given rows when it shows a diff, or when the user reveals a large one, so the selection reaches `onSelectLines` as a user's does.
   - `main.js` keeps the line target from `takeNavigation` until the target file's diff shows. It drops the target when another commit or file shows instead, or when the commit doesn't change the file.
4. **App.** The pending navigation carries the lines to `takeNavigation`. A background target skips `NSApp.activate()` and orders windows as above.
5. **Bridge contract.** `takeNavigation` returns `{commit, file?, lines?: {side, start, end}}`. The mock bridge reads `?mock&navigate=<hash>&file=<path>&lines=<n>[-<m>][&side=old]`.

**Link rendering.** Claude Code 2.1.333 renders a Markdown link of any scheme in an assistant reply as an OSC 8 hyperlink showing the label, when it detects a terminal that supports them: `TERM_PROGRAM` ghostty, iTerm.app, kitty, WezTerm, Alacritty, Hyper or WarpTerminal, JetBrains' terminal, Windows Terminal, tmux ≥ 3.4, or `FORCE_HYPERLINK=1`. Elsewhere it prints `label (url)`. Only Markdown drawn by plugins limits schemes to http, https and file. So the skill always writes Markdown links. Whether a terminal opens a `heres://` URL is up to the terminal; step 3 checks Ghostty (cmux).

## Dependencies

None new. Swift 6.1.2, Node 24, git ≥ 2.31 at runtime, macOS 14. No new git commands.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| A line target on a large diff | Keep the Show diff gate and select the lines once the diff shows: the gate guards responsiveness on diffs of any size | Wanting lines at once: reveal automatically below a size |
| Lines partly outside the diff | Select the shown ones, with a notice: the diff shows only hunks | Expanding diff context |
| The unified layout's selection covers the other side's lines between | Yes, as a drag does: WebKit's selection is one contiguous range | Wanting one side only: the split layout shows it |
| The background option's name | `--background`: `open -g` uses the same term, and `--quiet` usually means less output | — |
| A background open that fails in the app | An alert, activating Heres: failures are never silent | — |
| Background opens in Open Recent | Added: an agent opens the user's own repos | Agents' opens crowding the list |
| How often agents link | When pointing the user at history to look at, not every mention. One `heres link` call per link, chained in one shell call: each link costs a git call and adds to the reply | Replies getting noisy |

## Risk and rollback

- **Read-only guarantee:** unchanged. `link` runs the existing `rev-parse --verify` through GitCore.
- **Links from any source:** a web page or app can open `heres://open` with lines and `background=1`. `OpenTarget` validates every parameter (digits and bounds, side, the value `1`) and `GitClient.open` the repo. The worst case is a window behind the active app on a local folder the Open panel could open; browsers ask before opening the scheme.
- **Version skew:** a link or CLI call with lines or background, opened by an older app, shows that app's "not a parameter this version of Heres supports" alert. Links without them work in both.
- **Window ordering:** AppKit's ordering for an inactive app is checked by launch in step 3. If a background window shows above the active app, the step stops for a decision.
- **Keyboard focus:** selecting lines must leave focus in the log, so ↑ and ↓ still move through commits. Checked in mock mode in Safari, which shares WebKit with the app.
- **Stored state:** none new. The selection report's format is unchanged.
- **Skill ahead of the command:** the installed skill links into the checkout, so the new skill is live as soon as the checkout has it, while `~/.local/bin/heres` points at the installed app. Run `scripts/install.sh` after merging; until then, an agent's `heres link` fails with a usage error.
- **Rollback:** revert the steps' commits; nothing to migrate.

## Step index

Expected size: about 800 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Line targets and links in GitCore and the CLI: `LineRange`, `OpenTarget`'s `lines`, `side` and `background`, `--lines`, `--side`, `--background`, `heres link` | — | `swift test` (line ranges, URL reading, writing and rejections, parentheses, CLI parsing); `swift run heres-cli link …` in this repo prints the URL |
| 2 | Line targets in the page: positions (pure), the diff view's selection and scroll, notices, the mock bridge's `lines` | — | `node --test` (positions, mock navigation); mock-mode review in Safari of "Edit main", "Large file" and "Binary and LFS", in both layouts |
| 3 | The app's handoff, the skill and docs: lines through `takeNavigation`, background activation and window ordering, `skills/heres/SKILL.md`, README and `CLAUDE.md` | 1, 2 | `swift test`; launches, asked first: lines selected, background with and without a window, a link clicked in the terminal; skill review |
