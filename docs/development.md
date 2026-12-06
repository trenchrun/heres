# Development

How to test and work on Heres from a checkout.

- Tests: `swift test` and `node --test 'web/test/**/*.test.js'` (Node 22 or later).
- `scripts/dev.sh` serves the web UI in a browser on recorded fixtures, without building the app.
- `swift run make-fixtures` re-records those fixtures after a change to the git commands.
- `swift run make-fixtures --from <repo>` records a real repo into `web/dev-fixtures/` (not committed), shown with `?mock=<name>`.
- `claude --plugin-dir build/Heres.app/Contents/Resources/plugin` loads the built plugin for one session. Not beside an installed `heres` plugin: two plugins of the same name register one set of hooks.

A Swift shell runs a fixed set of git commands and hosts the web UI (`web/`) in a WKWebView; the UI parses git's output, lays out the graph and renders the views. [`CLAUDE.md`](../CLAUDE.md) describes the architecture and its rules, and [`feature-plans/`](../feature-plans/README.md) holds the implementation plans, kept as design records.
