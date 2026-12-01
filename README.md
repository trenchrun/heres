# gitview

A lightweight history viewer for Git on macOS, modelled on JetBrains' Log tab: the commit tree with branch lanes and merges, each commit's changed files, and their diffs.

## Requirements

macOS 14+, Xcode 16 (Swift 6) and git. Node 20+ only for the web tests.

## Build and install

```
scripts/build.sh release
scripts/install.sh
```

Then run `gitview` in a repo, or open a folder from the app's File menu. `gitview --commit <rev> [--file <path>]` also selects a commit, and a file's diff; `gitview selection` prints what is selected in each open window as JSON; `gitview --help` lists the options.

The toolbar shows how far the checked-out branch is ahead of and behind its upstream. Fetch (⇧⌘F) fetches all remotes, updating remote-tracking branches and tags. Pull (⇧⌘P) fetches, then fast-forwards the checked-out branch to its upstream; it never merges, rebases or overwrites local changes. Both are also in the Repository menu.

`install.sh` also links the `skills/gitview` Claude Code skill into `~/.claude/skills` (and `$CLAUDE_CONFIG_DIR/skills` when set), so any Claude Code session can open gitview on request and read what you've selected in it. The link points into this checkout, so install from a checkout you keep.

## Development

- Tests: `swift test` and `node --test 'web/test/**/*.test.js'`.
- `scripts/dev.sh` serves the web UI in a browser on recorded fixtures, without building the app.
- `swift run make-fixtures` re-records those fixtures after a change to the git commands.
- `swift run make-fixtures --from <repo>` records a real repo into `web/dev-fixtures/` (not committed), shown with `?mock=<name>`.

## How it works

A Swift shell runs a fixed set of git commands and hosts the web UI (`web/`) in a WKWebView. The UI parses git's output, lays out the graph and renders the views. Only two actions write to a repo: Fetch (remote-tracking refs, tags and objects) and a fast-forward-only Pull of the checked-out branch, and only when you click their buttons or use their menu commands.

The `gitview` command ships inside the app bundle. It checks its arguments with the same git layer, then hands the app a `gitview://open` link, launching it when needed. Each window reports its selection, diff lines included, to a state file in Application Support that `gitview selection` prints; the file is deleted when the app quits.

Plans: `feature-plans/`.
