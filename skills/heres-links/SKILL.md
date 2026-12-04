---
name: heres-links
description: Cite commits, ranges of commits, files and diff lines as links that open in the Heres app, whenever pointing the user at specific history in a Git repo.
---

# Heres links

When you point the user at commits, files or lines to look at, cite them as Markdown links that open in Heres, a macOS viewer for Git history, unprompted.

`heres link [--commit <rev>] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [path]` prints a `heres://open` URL, without opening Heres or needing it running.

- `<rev>`: any git revision. `path`: a folder in the repo, the current directory by default.
- `--file`: relative to the current directory; it needs `--commit`. `--lines`: one line or a range in the file's diff; it needs `--file`.
- `--side`: `new`, the default, numbers the lines in the commit or a range's head; `old` in its parent or a range's base.
- A range between two commits, such as a branch's commits: `heres link diff <a>...<b> [--file <path>] [--lines <n>[-<m>]] [--side old|new]`. It also takes `<a> <b>`, `<a>..<b>` and `--merge-base`, as `git diff` does; `...` compares with the merge base. The URL holds full hashes, so it outlives branch moves.

With Heres' MCP tools connected, the `link` tool returns the same URLs, up to 100 a call.

Writing links:

- Write `[label](url)`, never inside backticks or a code block. Keep labels short: a short hash, a path, `path:40-58`.
- Link what the user should look at, not every mention.
- Chain several calls in one shell command, such as `heres link --commit a1b2c3d && heres link --commit a1b2c3d --file src/app.js`; each prints one URL.
- Clicking a link brings Heres forward on the target. The URL holds this machine's path to the repo.
- Uncommitted changes, and ranges to the working tree, get no links. Cite in-progress lines as plain text, such as `src/app.js:40-58`, since they move as the file changes.
- Point with links only: `heres` and `heres diff` open Heres and replace what its window shows.
