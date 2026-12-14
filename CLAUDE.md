# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

Heres is a lightweight Git client for macOS: a commit tree with branch lanes and merges, the selected commit's changed files, and their diffs. A Swift (AppKit) shell runs git and hosts a web UI (HTML, CSS, ES modules) in a WKWebView. It is free and open source (MIT): macOS 14+ on Apple Silicon, distributed as a prebuilt app through the Homebrew tap `trenchrun/tap` and as a disk image on GitHub Releases, signed with a Developer ID and notarized.

Plans live in `feature-plans/<feature-id>/` as public design records: a `summary.md` and one `step<n>.md` per step. User docs live in `docs/`, and the README is the product page.

## Commands

- Build the app: `scripts/build.sh [debug|release] [--disable-sandbox]` → `build/Heres.app`, signed ad hoc, or with `HERES_SIGN_IDENTITY`, a Developer ID, and the hardened runtime; `--disable-sandbox` for builds inside a sandbox, such as Homebrew's
- Install: `scripts/install.sh` copies the app to `~/Applications`, links its `heres` command into `~/.local/bin`, removes the skill links it made in `~/.claude/skills` and `$CLAUDE_CONFIG_DIR/skills` before the plugin, and prints the commands that add the Claude Code plugin from the checkout's marketplace
- Package a release: `scripts/package.sh` builds the release app with a Developer ID, notarizes and staples it, checks its signatures, architecture and minimum macOS, and writes `dist/heres-<version>-arm64.tar.gz` and a signed, notarized `.dmg`, each with its sha256; the credentials it reads are in `docs/development.md` (Releases), and `--ad-hoc` packages without them, not for release
- Release: a pull request made with `scripts/bump-version.sh <version>` bumps the version, which the script sets in `CFBundleShortVersionString` and `CFBundleVersion` in `resources/Info.plist` and the plugin manifest's `version`, refusing one that isn't higher. When it merges and CI passes on `main`, `.github/workflows/release.yml` tags `v<version>` on that commit, tests, signs and notarizes with the repository secrets, packages and publishes the GitHub release, with notes grouped by the pull requests' labels (`.github/release.yml`), then pushes the version and the disk image's sha256 to `Casks/heres.rb` in `trenchrun/homebrew-tap`. Actions › Release › Run workflow on `main` retries it; `docs/development.md` (Releases) has the details
- Open a repo from a terminal: `heres [--commit <rev>] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background] [path]`, selecting a commit, a file's diff and lines in it when given (`--file` needs `--commit`, `--lines` needs `--file`, `--side` needs `--lines`); `--background` updates Heres without bringing it to the front
- Open the uncommitted changes or a range from a terminal: `heres diff [<rev> | <a> <b> | <a>..<b> | <a>...<b>] [--merge-base] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background]`, in the current directory's repo: the uncommitted changes against HEAD, the working tree against `<rev>`, or commit `<b>` against `<a>`; `...` and `--merge-base` compare with the merge base, and an omitted side of `..` or `...` is HEAD. It selects a file's diff and lines in it when given (`--lines` needs `--file`, `--side` needs `--lines`)
- Print the `heres://open` URL of the same target instead of opening it: `heres link` with the options above except `--background`, and `heres link diff` with a range between two commits
- Show an agent's notes in the current directory's repo: `heres notes [--background] [<file> | -]`, reading a note set as JSON from the file or stdin: an optional title and up to 100 notes, each on a commit, the uncommitted changes or a range, with an optional file and lines, and Markdown text. The window shows the first note and steps through them.
- Print what is selected as JSON in the most recently focused window of the current directory's repository, or of any repository when none of its windows is open: `heres selection`, or every worktree open in a window, most recently shown first, with `--all`
- Wait for the next selection the user sends (⌘↩) and print it: `heres selection --wait [--timeout <seconds>]`
- Print the comments still without a reply in the reviews sent from the current directory's repo, or every sent comment with `--all`, or wait for the next Send Review (⇧⌘↩): `heres review [--all | --wait [--timeout <seconds>]]`
- Reply to a review's comments: `heres review reply [<file> | -]`, reading `{"review", "replies": [{"comment", "text", "addressed"}]}` as JSON from the file or stdin; the window shows each reply on its comment, without coming to the front
- Print the current directory's repository's worktree overview as JSON, computed by GitCore without the app: `heres worktrees`, compact, or every field and path with `--all`
- The Claude Code hook that records each session's status and, on `UserPromptSubmit`, adds to the prompt a Send or a Send Review from the worktree the session works in, or from any worktree of its repository where no session works, and, on `SessionStart`, adds Task commits' instruction when the repository's mode turns it on: `heres hook`
- Print the folder of the Claude Code plugin in the app the command belongs to, which the marketplace's command source installs: `heres plugin path`
- Load the built plugin for one Claude Code session: `claude --plugin-dir build/Heres.app/Contents/Resources/plugin`
- Serve the agent commands to MCP clients as tools over stdio, the worktree overview among them as `read_worktrees`: `heres mcp`, added to Claude Code with `claude mcp add --scope user heres -- heres mcp`, which also tells Claude Code sessions loaded with it as a channel of each Send
- Swift tests: `swift test`, or `swift test --filter <suite>`
- Web tests: `node --test 'web/test/**/*.test.js'`, or `node --test web/test/<file>.test.js`
- CI: `.github/workflows/ci.yml` runs `swift test`, the web tests and `scripts/build.sh release` on macOS for every push and pull request to `main`, except changes to docs alone, which a Linux job detects
- Regenerate the web test fixtures, among them the Settings page's reply, after a change to GitCore's commands or settings: `swift run make-fixtures`
- Regenerate the app icon after a change to its source: `swift run make-icon branding/icon.svg resources/AppIcon.icns`
- Mock mode, the web UI in a browser on the recorded fixtures: `scripts/dev.sh`, then open the URL it prints, or `settings.html?mock` for the Settings page
- Implement a plan's steps unattended with the shared `run-plan` skill (claude-tools, github.com/trenchrun/claude-tools; optional for contributors): it runs `run_plan.sh` and relays its gates. This repo's gate, launch option and sessions are in `.claude/run-plan.toml`.

## Architecture

- `Sources/GitCore`: finds git, telling Apple's stub without developer tools from a real git, resolves repos, validates typed requests, builds and runs the git commands: read-only requests, among them the uncommitted changes' status and diffs, and the user's Fetch, Pull, Download, Switch, New Branch, Remove, Clean Up, Get back with its Undo, and Save a copy actions; records a worktree's files as a Heres version, a commit under `refs/heres/versions/` made with a temporary index, and deletes the versions retention doesn't keep; keeps a folder without git's versions in its history, a git dir in Application Support whose work tree is the folder, opens the folder through it, and turns it into a repository with Start tracking; reads a file's content at a commit, a working file's size and content, and working files' modification times; serves a version's website files by address for the preview, and lists the files that name others; computes the worktree overview; reads and writes the agent settings file, the modes file and the agent session records; defines the modes' tool catalog and resolves a repository's mode and tools; shared by the app and the CLI. Foundation and Dispatch only (no AppKit, WebKit or Darwin-only APIs), so it stays portable.
- `Sources/Heres`: the AppKit app: one window per repository, with a page per worktree it has shown, menus, recents, FSEvents refresh, the `heres://` scheme handler serving `web/`, the JS bridge, the website preview's web views over the page, with no bridge, a non-persistent store and the `heres-site://` scheme handler serving a version's files, whose script reports the user's selections and pins and draws comments' pins, the screenshots of the page or a preview side written to Application Support for comments and deleted by their window, the setup assistant, shown at launch for a first launch, while no default mode is chosen or while git is missing, and from Heres ▸ Setup Assistant…; the Settings window, Get back's confirmation sheet, the Save panel of Save a copy, each window's Undo entry and saved files, the modes from the modes file with View ▸ Mode and the menu items of tools that are off hidden, the agent statuses from the session records with the Dock badge, the version keeper, which records the kept folders' worktrees when their files settle, when a Claude Code turn ends and at launch, then applies retention, holding while the window runs an action, with Repository ▸ Keep Versions of This Folder and its sheets, writing the bundled skills to Application Support, finding Claude Code and connecting its plugin through `claude plugin`, after a sheet, starting Apple's Command Line Tools installer, checking whether Heres runs from a place that stays, and the update checker, which reads GitHub's latest release at launch and daily, and from Heres ▸ Check for Updates…, with its update window, whose Install and Relaunch downloads the release, checks its checksum, signature and version, swaps it into the app's place and relaunches.
- `Sources/heres-cli`: the `heres` command, shipped as `Contents/Helpers/heres` in the app. It checks the repo, revision, file and lines through GitCore and hands its own app a `heres://open` URL, which `heres link` prints instead; `heres diff` hands it an uncommitted or range target; `heres notes` checks a note set, writes it to Heres' Application Support folder and hands the app a `heres://open` URL naming it; `heres selection` prints the current repository's window from the app's selection state file, or every window with `--all`, and `--wait` waits for a Send in it and marks it delivered; `heres review` prints a repository's unreplied review comments from the state file, or all with `--all`, and takes their reviews' Sends, and `--wait` waits for one; `heres review reply` checks replies against the state file, writes them to Application Support and hands the app a `heres://open` URL naming them; `heres worktrees` prints GitCore's worktree overview of the current directory's repository; `heres plugin path` prints the bundled plugin's folder; `heres hook` records sessions' statuses and delivers Sends to Claude Code prompts; and `heres mcp` serves the same commands as Model Context Protocol tools over stdio, the worktree overview as `read_worktrees`, and notifies Claude Code channel sessions of each Send. A folder without git that has a Heres history, and any folder inside it, opens through that history. The reads, the waits and the hook follow the agent settings file, and the repository's mode for the agent tools.
- `Sources/ProcessLookup`: the macOS-only lookup of a hook's or server's Claude Code process and whether a recorded process runs.
- `Sources/make-fixtures`: builds the scripted repos and records GitCore's command outputs into `web/test/fixtures/`.
- `Sources/make-icon`: renders an SVG into an iconset with AppKit and builds an `.icns` with `iconutil`; dev-only, the built app uses the committed `resources/AppIcon.icns`.
- `branding/`: the logo mark, app icon and wordmark sources, and the palette.
- `plugin/`: the whole Claude Code plugin: its manifest, hooks, server entry, the scripts those two run, slash commands and the `heres` skill. `scripts/build.sh` bundles it at `Contents/Resources/plugin`.
- `.claude-plugin/marketplace.json`: the marketplace whose command source, `heres plugin path`, installs the plugin.
- `plugin/skills/heres/` and `skills/heres-links/`: the global Claude Code skills that teach any session the `heres` command, on request, and linking to history, unprompted. The app bundles both in `Contents/Resources/skills` and writes them to Application Support at launch for the hand-added route.
- `web/js/`: pure modules (parsers, graph layout, diff, word diff, filtering, formatting) that import no DOM and run under node, and view modules that render their results.

Rules:
- **Never changes your work unasked.** Only GitCore builds git arguments, from typed requests and actions, for the subcommands it allows; never through a shell. JS never passes arguments.
  - Requests only read: no git command that writes, takes a lock or contacts a remote. They run with every transport disallowed (`GIT_ALLOW_PROTOCOL` empty), so a partial clone can't fetch missing objects for them.
    - Requests on the working tree never refresh or lock the index: `status` runs with `GIT_OPTIONAL_LOCKS=0`, and diffs use `diff-index` or `diff --no-index`, never `git diff` against the working tree. They run the repo's clean filters as git does, except Git LFS's filter, which is off in diffs; `status` keeps it, so git-lfs may store a changed file whose size didn't change in `.git/lfs/objects`.
  - The exceptions are the user actions. Fetch fetches all remotes and writes remote-tracking refs, tags and objects. Pull fetches the branch's remote, then fast-forwards the checked-out branch with a merge that never autostashes and may run git's automatic maintenance (`gc --auto`). Get latest runs Fetch, then Pull's commands when the checked-out branch is behind its upstream and hasn't diverged. Download fetches what a commit's comparison with a parent needs from a partial clone's promisor remote, writing only object packs. Switch runs `git switch` to a local branch, to a new local branch tracking a remote branch, or to a new branch at a commit, and runs the post-checkout hook. When local changes block it, Bring Changes, chosen in a sheet, stashes them with untracked files, switches, then applies that stash by hash and drops it, keeping it when applying conflicts. Switch and Pull then runs Pull's commands. New Branch creates a branch with `git branch`, never tracking an upstream. Remove runs `git worktree remove` on a linked worktree, which deletes its folder with its git-ignored files. Clean Up removes worktrees the same way, then deletes local branches with `git branch -D`. Each first checks that its target is still what the page showed: the same HEAD or tip, the same HEAD and branch tip for Switch, listed, unlocked, and not the main worktree or the page's own. Get back stashes the changes in its scope, untracked files included, with a message it finds the stash by, then restores the index and working files from a commit, every tracked file or one path, removing tracked files the commit lacks. It refuses when ignored files are where the commit writes. Its Undo, only while the scope's status and HEAD are as Get back left them, restores the scope from HEAD and applies and drops the stash, keeping it when applying conflicts. Save a copy writes a commit's files as a zip, or one file, through git's filters to a file the user picked, outside the repository; it may fetch a partial clone's missing objects. Start tracking runs `git init` in a folder with a history, on the user's `init.defaultBranch` or `main`, fetches the history's versions into it over local transport only, then deletes the history.
  - Besides the user actions, recording a Heres version writes automatically, only in the folders the user turned on: a repository in `versions.json`, or a folder with a history. Only the app records them, while it runs; the CLI and the hook never do. Turning a repository off, after a sheet, deletes its versions' refs. Recording stages the worktree's files, as `git add --all` would but for untracked files over 50 MB and embedded repositories without a commit, into a copy of the index outside the repository, deleted afterwards, with hooks off. It writes only objects, Git LFS's objects through its clean filter, and a new ref under `refs/heres/versions/`, never the working files, the index, HEAD or branches.
    - A folder without git keeps its versions in its history, made by `git init` with its git dir in Application Support, which writes nothing in the folder. Recording there stages into the history's own index and moves its HEAD to the new version. After retention deletes a history's versions, `gc --auto` prunes their objects at once; GitCore never runs `gc` in a repository.
  - The actions run only from a button or a menu command, Get back and Save a copy from a button or a menu item, and Fetch also once when a repository's window opens, however it was opened, if its mode has Fetch or Get latest on. They never run from refresh, focus, FSEvents, switching worktrees, the CLI itself or `make-fixtures`.
  - Besides git, the app runs only `/usr/bin/xcode-select --install` from Install Command Line Tools…, the user's `claude` (`plugin list` and `marketplace list` to read, and install, update and enable only from Connect after its sheet), and `/usr/bin/tar` to extract a downloaded update, each with `Process`, never through a shell.
  - Besides git, Heres contacts only GitHub, for the update check: automatically while its switch is on and Heres can update itself, and from Check for Updates…; and for the release's download, from Install and Relaunch.
  - The app replaces its own bundle only from Install and Relaunch, after the download's checksum, its Developer ID team and a higher version check out.
- **Deterministic output.** Every git call overrides the user config that changes output and uses NUL-separated formats.
- **Spends little of an agent's context.** The skill, hooks, CLI output and MCP server are lean without losing features: a hook adds nothing to a session except to deliver what the user sent, and, at session start, the instructions of the agent tools the repository's mode turns on, output prints the least by default with a flag for more, and size limits are tested.
- **Parsing lives in JS.** Swift returns raw stdout, except the repo info it needs itself and the worktree overview, which GitCore computes for the page, the CLI and the MCP server; the pure modules parse it.
- Logic a view needs goes into a pure module, not the view.
- No dependencies: no Swift packages, npm packages, vendored libraries or CDN files. `web/` has no build step.

## Guidelines

- Swift 6 language mode with strict concurrency; UI types are `@MainActor`. Never lower the language mode or add `@preconcurrency`, `nonisolated(unsafe)` or `@unchecked Sendable` to get around a diagnostic without asking.
- Tests come first; the testing policy is in `.claude/skill-notes/tdd.md`, which the shared `tdd` skill inserts with its method. Never weaken, skip or delete a test to make a change pass.
- Tests build their own temporary repos and never touch the user's repos or global git config.
- Never fail silently. Git errors reach the UI as a visible error state; parsers reject malformed input with an error naming what was expected. If something cannot be achieved as asked, ask instead of removing code or adding stubs.
- Ask before adding a dependency or tool.
- Commit, push or change git config only when asked.
- Every change reaches `main` through a pull request; never push to `main`.
- **Always ask before every launch of the app** (`open build/Heres.app`, `heres`, opening it after `scripts/install.sh`): it opens a window and takes focus. An approval covers only the launches it named; `--launch` (the run-plan skill's option for this repo) approves the launches a plan's steps specify. Mock-mode pages may be opened with `open`.
- When asked to review code, review the code itself. Don't run tests, builds or tools unless asked.
- Review pages and previews go to local files (the scratchpad unless a path is given), opened with `open`. Publish an Artifact only when asked; the `run-plan` skill publishes its gates' review pages.
- When a change alters a decision recorded here, in the README or in `docs/`, update it.
- Unless explicitly told to, do not modify this file.

## Documenting

Comments and docs are short and objective, written for a future reader without the context of the current conversation. Unless explicitly needed or asked, they describe the current state only, without:
- history, or the request that led to the change
- justification or rejected alternatives (those belong in the commit message)
- duplicated code (point to the code instead)
- verbosity

Limits: comment lines ≤160 characters, type doc ≤2 lines, member doc 1 line, plain comment block ≤2 lines. Swift docs use `///`, JS docs `/** … */`. Details in the `autonomous-developer` skill's Documenting section.

**BAD:**
```swift
/// Runs git for the bridge. We first passed raw arguments from JS, but that let the UI run any
/// command, so per the discussion requests are typed now. Kills git after 20 s.
```

**GOOD:**
```swift
/// Runs one read-only git request in a repo and returns its raw stdout.
```

## Mindful Limits

- Flag tasks that will result in a high effort or workload before starting them.
- If a task hits a roadblock that requires reverting and changing approach, ask for guidance first, explaining why and suggesting a way forward.
- If a session passes 150K tokens, finish the immediate reasoning and check in: warn "Context has reached X tokens (150K threshold)" and ask whether to proceed.
- Ask for confirmation before spawning more than 2 agents in parallel.
