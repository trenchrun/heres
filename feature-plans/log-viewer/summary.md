# gitview — plan summary

## Goal

A lightweight, read-only macOS app that shows a Git repository's history the way JetBrains' Log tab does: a commit tree with branch lanes and merges, the selected commit's details and changed files, and the diff of a selected file.

## Scope (v1)

- **Opening a repo:** File › Open (⌘O), File › Open Recent, a folder dropped on the Dock icon, Finder's Open With, and `gitview [path]` in a terminal. One window per repo; opening a repo that is already open focuses its window. A subfolder opens its repo's top level.
- **Log:** all branches (default), HEAD only, or one local or remote branch. Columns: graph and subject, author, date, short hash. The graph has coloured lanes, fork and merge lines, and labels for local branches, remote branches, tags and HEAD. A branch keeps its colour along its first-parent line. The list is virtualized.
- **Search:** filters by subject, author name or email, or hash prefix. While a filter is active only matching commits show, without graph lines, as in JetBrains.
- **Details:** full message, author and committer with dates, full hash with a copy button, parents (clicking one selects it), and the refs that point at the commit.
- **Changed files:** a directory tree with collapsible folders. Each file shows its status (added, modified, deleted, renamed, copied, type changed), `old → new` for renames, and +/− line counts. A merge commit compares with its first parent by default, with a selector for each parent. A root commit compares with the empty tree.
- **Diff:** unified or side-by-side, toggled and remembered. Changed lines show their changed words highlighted. 3 context lines, hunk headers. Dedicated states for binary files (size before → after), LFS pointers (LFS object, size before → after), mode-only changes, and large diffs (over 3,000 lines or 1 MB, collapsed behind a "Show diff" button).
- **Refresh:** automatic when refs change (FSEvents on the git dir and common dir, debounced), on window focus, and with ⌘R. The selected commit and file stay selected when they still exist.
- **Layout:** the log on the left and the commit details with changed files on the right, with the diff below both at full width. Both splits are draggable.
- **Look and keys:** follows the system's light or dark mode. ↑/↓ move the commit selection, ⌘F focuses search, Esc clears it. Window frame and pane splits are remembered per repo.

## Out of scope

- Any write action: commit, checkout, branch, merge, rebase, fetch, push, stash.
- Uncommitted changes, the working tree and the index.
- File history, comparing two commits, blame (v2 candidates).
- Syntax colouring; expanding diff context.
- Image previews for binary and LFS images (v2 candidate: local LFS objects in `.git/lfs/objects/` could be shown).
- Searching full message bodies.
- Submodule contents (a submodule change shows as a pointer change).
- Bare repositories (opening one shows an error saying they aren't supported).
- A custom app icon, signing beyond ad-hoc, notarization, the App Sandbox, other platforms.

## Approach

```
gitview.app
├─ Swift shell (AppKit, no SwiftUI, no nib)
│   ├─ windows, menus, open panel, recents, FSEvents watcher
│   ├─ GitCore: builds fixed read-only git commands, runs them, returns raw output
│   └─ WKWebView: serves web/ through the gitview:// scheme, JS bridge
└─ web/ (HTML, CSS, ES modules; no build step, no dependencies)
    ├─ parsers, graph layout, diff and word diff   ← pure modules, tested with node
    └─ views: log list, details, file tree, diff
```

1. **Swift shell, web UI.** A SwiftPM package (no Xcode project). `scripts/build.sh` assembles the `.app` bundle and signs it ad hoc. No App Sandbox, since the app runs git on any folder. Minimum macOS 14. GitCore stays portable: it imports only Foundation and Dispatch and uses only APIs that swift-corelibs-foundation also provides (no `import Darwin`, `os.log` or `FileHandle.bytes`), so it would build on Linux and Windows. The git locator's candidate paths are its only macOS-specific part.
2. **Read-only by construction.** JS never passes git arguments. The bridge exposes typed requests (repo info, refs, log for a scope, commit details, changes for a commit and parent, file diff, blob info). Swift validates them (hashes are 4–64 lowercase hex characters, a branch scope is a full ref name under `refs/heads/`, `refs/remotes/` or `refs/tags/`, revisions go after `--end-of-options` and paths after `--` with literal pathspecs) and builds argument arrays for a fixed set of subcommands: `rev-parse`, `rev-list`, `for-each-ref`, `log`, `show`, `diff-tree`, `diff`, `cat-file`. Each window is bound to one repo, so requests carry no repo path. Commands run directly, never through a shell.
3. **Deterministic git output.** Every call overrides the user config that changes output (the full list is in step 2; among them `core.quotepath=off`, `color.ui=never`, `log.showSignature=false`, `i18n.logOutputEncoding=UTF-8`, `diff.noprefix=false`, `diff.mnemonicPrefix=false`) and uses `-z` or NUL-separated formats. Diffs use `--no-ext-diff --no-textconv -M`. The environment sets `GIT_OPTIONAL_LOCKS=0` and `GIT_TERMINAL_PROMPT=0` and drops inherited `GIT_*` variables. The git binary is the first of `/opt/homebrew/bin/git`, `/usr/local/bin/git`, `/usr/bin/git` that exists.
4. **Parsing in JS.** Swift returns raw stdout (UTF-8, invalid bytes replaced), except the repo info it needs itself. JS parses it. The parsers are tested against fixtures recorded by running the real commands through GitCore on a scripted repo (`make-fixtures`), so fixtures and app can't drift apart.
5. **Graph layout.** Lane assignment over `git log --topo-order`: each lane waits for a commit hash; a commit takes the first lane waiting for it, other lanes waiting for it merge into it, its first parent inherits its lane and colour, and further parents take a lane already waiting for them or the first free one. The output is drawing segments per row. Only the visible rows are drawn, on a canvas. Parents outside the loaded set (branch filter, commit cap) draw a line to the bottom edge.
6. **Assets through a custom scheme.** A `WKURLSchemeHandler` serves `web/` at `gitview://app/`, because WebKit's CORS rules block ES module scripts loaded from `file://` URLs.
7. **Bridge.** `WKScriptMessageHandlerWithReply`: JS calls `await bridge.request(kind, params)` and gets `{ok, data}` or `{ok: false, error}`. Swift kills a git call after 20 s. JS drops replies that a newer request superseded. Swift sends events (`refresh`, menu commands) by calling `window.gitview.onEvent`. Preferences (diff layout, pane splits, branch scope) are stored by Swift in `UserDefaults` through the bridge.
8. **Mock mode for UI work.** `web/` runs in any browser with a bridge that replays the recorded fixtures (`scripts/dev.sh`, then `index.html?mock`), so the UI can be built and reviewed without rebuilding the app.
9. **Scale.** The log loads in one call. Target: 50,000 commits laid out in under 300 ms (benchmark test). Larger histories load the newest 50,000 in topological order and say so.
10. **Binary and LFS files.** `--numstat` marks binary files. For those, the app reads the old and new blob sizes (`cat-file -s`) and, for blobs up to 1 KB, their content, to recognise LFS pointers (`version https://git-lfs.github.com/spec/v1` with `oid` and `size`). Ebbfall's `.gitattributes` marks every LFS type `-text`, so without this they would show only "Binary files differ".

## Dependencies

None to install. Xcode 16.4 with Swift 6.1 (build, `swift test` with Swift Testing), Node 24 (`node --test` for the web modules), Python 3 (only the optional mock-mode server), git 2.31 or newer at runtime (`rev-parse --path-format`; Apple's git is 2.39). No third-party packages, no CDN.

## Project layout

```
~/Projects/gitview/
├─ Package.swift
├─ Sources/GitCore/         git locator, runner, repo resolution, typed read-only commands, validation
├─ Sources/gitview/         AppKit app: main, windows, menus, bridge, scheme handler, watcher
├─ Sources/make-fixtures/   builds a scripted repo and records command outputs for the web tests
├─ Tests/GitCoreTests/      unit tests and integration tests on temporary repos
├─ web/                     index.html, css/, js/, test/ (node --test), test/fixtures/
├─ resources/Info.plist
├─ scripts/                 build.sh, install.sh, dev.sh
├─ bin/gitview              terminal launcher (`open -a gitview <path>`)
├─ feature-plans/           plans; this one is log-viewer/
├─ .claude/skills/          plan-feature, autonomous-developer, tdd
├─ CLAUDE.md, README.md, .gitignore
```

`CLAUDE.md` and `README.md` already list the commands the steps create (build and install in step 1, `make-fixtures` and `dev.sh` in step 3, the launcher in step 8): `scripts/build.sh [debug|release]` (→ `build/gitview.app`), `scripts/install.sh` (copies the app to `~/Applications`, links `bin/gitview` into `~/.local/bin`), `swift test`, `node --test web/test/`, `scripts/dev.sh`.

## Open questions and defaults

| Question | Default | What would change it |
|---|---|---|
| Diff context | 3 lines, fixed | Wanting an expand-context control (v2) |
| Large-diff threshold | 3,000 lines or 1 MB, collapsed behind a button | Too many diffs collapsed in practice |
| Search fields | Subject, author, hash; not bodies | Wanting body search: adds the body to the log payload |
| Dates | "Today 14:02", "Yesterday 09:10", then the locale's short date and time | Preferring relative ("3 h ago") or ISO dates |
| Commit order | Topological, no toggle | Wanting date order |
| Commit cap | 50,000 newest | Opening larger repos regularly: add paging |
| Bundle identifier | `local.gitview` | Distributing the app |
| App icon | macOS default | Wanting a custom icon (small extra step) |
| Launching the app during development | Implementer asks before each launch, since it takes focus (`CLAUDE.md`) | — |

## Risk and rollback

- **Prerequisite:** the repo exists with an initial commit on `main`, since steps are built in a worktree (`autonomous-developer` skill).
- **Blast radius:** a new folder, plus `~/Applications/gitview.app` and the `~/.local/bin/gitview` link written by `scripts/install.sh`. Rollback: delete those three.
- **Repos it opens:** untouched. It runs only the read-only subcommands above, without a shell, and `GIT_OPTIONAL_LOCKS=0` keeps it from taking locks while you use git in a terminal.
- **Risks and fallbacks:**
  - ES modules through the custom scheme: proven in step 1's shell before anything builds on it. Fallback: concatenate the modules into one classic script in `build.sh`.
  - Open Recent for folders relies on a folder document type in `Info.plist`. Fallback: a recents list in `UserDefaults` with its own menu.
  - Swift 6 strict concurrency with AppKit and WebKit delegates: main-actor types. Fallback: Swift 5 language mode for the app target only.
  - Lane layout edge cases (octopus merges, criss-cross merges, missing parents, shallow clones): covered by layout tests in step 4.
  - Very large repos: the 50,000-commit cap and a virtualized list.

## Step index

Expected size: about 3,000 lines including tests, implemented over 2–3 sessions.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Scaffold: package, app shell with a WKWebView served by `gitview://`, git locator, build and install scripts | — | `swift test` (git locator); `build.sh` produces a signed `.app` without warnings; a launch (asked first) shows a page that loads an ES module |
| 2 | GitCore: git locator, process runner, repo resolution, typed read-only commands, validation | 1 | `swift test`: argument building, validation rejections, integration on temporary repos |
| 3 | Bridge and fixtures: request decoding, message handler, events, preferences, `make-fixtures` (scripted repo, and recording a real repo), JS bridge (WebKit and mock), `dev.sh` | 2 | `swift test` (request decoding); fixtures re-recorded identically; `node --test` (mock bridge, latest-only) |
| 4 | Parsers and graph layout (JS) | 3 | `node --test`: parsers on fixtures, layout cases, 50,000-commit benchmark under 300 ms |
| 5 | Log view: virtualized list, canvas graph, ref labels, branch filter, search, keyboard | 4 | `node --test` (filtering, date formatting); review in mock mode |
| 6 | Commit details and changed-files tree, with the merge parent selector | 4, 5 | `node --test` (tree building); review in mock mode |
| 7 | Diff view: diff parser, unified and side-by-side, word highlights, binary, LFS, mode and large-diff states | 3, 6 | `node --test` (diff parser, line pairing, word diff); review in mock mode |
| 8 | App integration: menus, open panel, recents, folder document type, one window per repo, launcher, FSEvents refresh, state persistence | 2, 3, 5–7 | `swift test` (watcher path filter, repo dedupe); checklist on ebbfall (launch asked first) |
