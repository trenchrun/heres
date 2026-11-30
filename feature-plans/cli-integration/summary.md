# CLI and agent integration — plan summary

## Goal

Let a terminal or an agent point gitview at a commit or file, and let an agent read what the user is looking at in gitview. First of three plans: `range-review` and `working-tree` follow as their own plans, each adding its CLI flag, URL parameter and skill text.

## Scope

- **CLI** (`gitview`, a Swift executable replacing `bin/gitview`):
  - `gitview [--commit <rev>] [--file <path>] [path]` opens or focuses the repo's window and selects the commit, and the file's diff when given. `path` defaults to `.`, as today.
  - `<rev>` is any revision git accepts (`HEAD~2`, `v1`, a short hash), resolved to a full hash.
  - `--file` takes a path relative to the current directory, or an absolute path, inside the repo. It requires `--commit`.
  - `gitview selection` prints the user's selection in every open window as JSON.
  - Exit codes: 0 on success, 1 on an error (message on stderr), 2 on bad usage. Errors include not a repo, an unknown revision, a path outside the repo, the app not found, and gitview not running (for `selection`).
- **Handoff to the app:** a `gitview://open?repo=<abs path>&commit=<full hash>&file=<repo path>` URL, delivered whether the app is running or not.
- **Navigation in the window:**
  - Selects the commit, switching the branch scope to all branches when the commit isn't in the current scope.
  - Clears a search filter that hides the commit.
  - Selects the file, matching its new or old path.
  - Shows a notice when the commit isn't in the loaded history or the commit doesn't change the file.
- **Follow HEAD:** a per-repo toolbar toggle. While it's on, each refresh that moves HEAD selects the new HEAD commit. Off by default.
- **Selection report:**
  - Each window reports its repo, selected commit, compared parent and file to an app-wide state file. It also reports the diff lines selected in the diff view: kind, old and new line numbers, and text, capped.
  - Windows are ordered most recently focused first.
  - The file is reset at launch and deleted at quit. A window's entry goes when the window closes.
- **Global Claude Code skill:**
  - `skills/gitview/SKILL.md` teaches any session the CLI. It opens gitview only when the user asks, and reads `gitview selection` when the user refers to what they're looking at in gitview.
  - `scripts/install.sh` symlinks it into `~/.claude/skills/` and into `$CLAUDE_CONFIG_DIR/skills/` when that is set and different.

## Out of scope

- Range review and uncommitted changes: the next two plans, noted in `feature-plans/backlog.md`.
- History or diffs printed as JSON. Agents run git directly, and parsing lives in JS.
- A Claude Code hook and a background (no-focus) open mode. Follow HEAD covers following an agent's commits.
- Choosing a merge parent from the CLI. The first parent is compared, as when clicking.
- Promoting clickable `gitview://` links in agent output. The declared scheme makes them work, but nothing relies on them.
- Checking in the CLI that the commit changes `--file`. The window's notice reports it.

## Approach

1. **GitCore stays the only git-argument builder.** It adds the following:
   - A `Revision` value: non-empty, at most 256 bytes, no NUL or control characters, no leading `-`.
   - A resolve command: `rev-parse -q --verify --end-of-options <rev>^{commit}`, with exit codes 0 and 1 allowed. Empty output means the revision doesn't resolve. Verified on git 2.39: tags peel to commits, a tree revision and `-n` exit 1.
   - `GitClient.resolveCommit`, returning a full hash or nil. It is not a bridge request, because only the CLI uses it.
   - Two types shared by the app and the CLI: `OpenTarget` builds and parses the handoff URL; `SelectionSnapshot` is the versioned state-file format and location (`~/Library/Application Support/local.gitview/selection.json`).
2. **CLI target `gitview-cli`:**
   - Shipped in the bundle as `Contents/Helpers/gitview`. `build.sh` signs the helper ad hoc before the app.
   - `install.sh` links `~/.local/bin/gitview` to the installed copy.
   - It finds its own app by resolving its executable's symlinks, falling back to a LaunchServices lookup of `local.gitview`. It opens the URL with that app through `NSWorkspace`, so a dev build that also declares the scheme never takes it. `NSWorkspace` delivers the URL without the Automation prompt that sending Apple Events directly would trigger.
3. **App:**
   - `Info.plist` declares the `gitview` URL scheme. The in-WebView `gitview://app/` asset scheme is unaffected, since WebKit's handler takes loads inside the view.
   - `application(_:open:)` routes `gitview://open` URLs. It validates them with `OpenTarget`, requiring a full 40- or 64-hex hash and rejecting unknown parameters, so an older app tells a newer CLI it doesn't support something. A failure shows an alert.
   - The window controller hands the target to its bridge as a pending navigation and sends a `navigate` event.
4. **Bridge contract:**
   - `takeNavigation` returns and clears the pending `{commit, file}`, or nothing. The page calls it after its first load and on each `navigate` event, so a target set before the page loads isn't lost.
   - `setSelection` carries the selection report, validated and size-capped. Swift writes it to the state file.
   - The mock bridge serves `?mock&navigate=<hash>[&file=<path>]` and keeps the last selection report for inspection.
5. **Pure modules hold the logic:**
   - Navigation decides whether to switch scope, clear the filter, select, or show a notice.
   - Follow HEAD decides from the previous HEAD, the current HEAD and the toggle.
   - The selected diff lines are deduplicated (split layout shows context lines on both sides as the same line object), sorted in file order, capped and formatted.
   - Views only map DOM to these.

## Dependencies

None new. The same toolchain as `log-viewer`: Xcode 16.4 / Swift 6.1, Node 24, git ≥ 2.31 at runtime (`--end-of-options` on rev-parse). Claude Code reads personal skills from `<config dir>/skills/<name>/SKILL.md`, and a symlinked skill folder is supported (code.claude.com/docs/en/skills).

## Open questions and defaults

| Question | Default | What would change it |
|---|---|---|
| Follow HEAD default and storage | Off, per repo (`prefs.repo.followHead`) | Wanting it on everywhere: make it global |
| Selected-lines cap | 400 lines; `truncated: true` beyond | Agents needing larger selections |
| `gitview selection` filtering | All windows, most recently focused first | Wanting `gitview selection [path]` for one repo |
| Navigation outside the current scope | Switch to all branches and save that choice, as the scope menu does | Preferring a temporary switch |
| Skill location in the repo | `skills/gitview/` (not `.claude/skills/`, which holds this repo's dev skills) | — |
| A folder named `selection` | Opened as `gitview ./selection` | — |

## Risk and rollback

- **Read-only guarantee:** unchanged. The one new git command is `rev-parse --verify`, built by GitCore without a shell.
- **The URL scheme is system-wide.** A web page can trigger `gitview://open` after the browser's confirmation prompt. The worst case is a window opening on a local folder with the same read-only commands the Open panel allows.
- **Stored state:**
  - The new pref key `followHead` is absent in older prefs, so it reads as off.
  - The selection file holds code snippets from your repos in Application Support. It is deleted at quit. A crash can leave it stale, so `selection` also checks that the app is running.
- **Install:**
  - `~/.local/bin/gitview` now points into `~/Applications/gitview.app` rather than the repo.
  - New skill links go into one or two Claude config dirs. `install.sh` refuses to replace a non-link at either place.
  - Rollback: reinstall from the previous commit and remove the skill links.
- **Two running copies** (dev build and installed) would share the selection file. Accepted for a personal tool.

## Step index

Expected size: about 1,800 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Navigation and Follow HEAD in the web UI: navigation and follow decisions (pure), file selection by new or old path, the toolbar toggle, the mock bridge's `takeNavigation` | — | `node --test` (decisions, mock bridge); mock-mode review with `?mock&navigate=` on "Work on x" while scoped to HEAD, on a rename's old path, and on a file the commit doesn't change |
| 2 | URL handoff in the app: `OpenTarget`, the URL scheme, routing in `AppDelegate`, pending navigation and the `navigate` event, the `takeNavigation` request | 1 | `swift test` (URL build/parse and rejections, request decoding); launch (asked first) with `open 'gitview://open?…'` selecting a commit and file |
| 3 | The CLI: `Revision` and `resolveCommit`, the `gitview-cli` target (arguments, path resolution, app lookup, handoff), bundling and signing, the install link, `bin/gitview` removed, README and `CLAUDE.md` commands | 2 | `swift test` (validation, resolve on temporary repos, arguments, path cases: symlinked cwd, deleted file, absolute path, `..` escaping); `build.sh` and `codesign --verify --deep --strict`; CLI error exits; launch (asked first) via the CLI |
| 4 | Selection report: selected diff lines (pure), the diff view's line mapping, `setSelection` and `SelectionSnapshot`, the app's store with focus order, close and quit handling | 2 | `node --test` (line selection, mock bridge); `swift test` (snapshot coding, request decoding and cap, store ordering); launch (asked first) and inspect the state file |
| 5 | `gitview selection` and the global skill: the CLI subcommand, `skills/gitview/SKILL.md`, skill links in `install.sh`, docs | 3, 4 | `swift test` (subcommand output, not-running error); skill review; `install.sh` run by the user |
