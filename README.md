# gitview

A lightweight, read-only Git history viewer for macOS, modelled on JetBrains' Log tab: the commit tree with branch lanes and merges, each commit's changed files, and their diffs.

## Requirements

macOS 14+, Xcode 16 (Swift 6) and git. Node 20+ only for the web tests.

## Build and install

```
scripts/build.sh release
scripts/install.sh
```

Then run `gitview` in a repo, or open a folder from the app's File menu.

## Development

- Tests: `swift test` and `node --test 'web/test/**/*.test.js'`.
- `scripts/dev.sh` serves the web UI in a browser on recorded fixtures, without building the app.
- `swift run make-fixtures` re-records those fixtures after a change to the git commands.
- `swift run make-fixtures --from <repo>` records a real repo into `web/dev-fixtures/` (not committed), shown with `?mock=<name>`.

## How it works

A Swift shell runs a fixed set of read-only git commands and hosts the web UI (`web/`) in a WKWebView. The UI parses git's output, lays out the graph and renders the views. It never writes to a repo.

Plans: `feature-plans/`.
