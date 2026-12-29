# Modes releases

Every step of the [Modes roadmap](modes-roadmap.md) is built on the `modes` branch. This doc splits that work into releases, each made on its own branch from `main`.

## Order

A release needs the ones in its Needs column first. Releases 1 to 4 go in this order; the rest can move wherever their needs allow.

| # | Release | Steps | Needs | Status |
|---|---|---|---|---|
| 1 | Timeline | `modes`, `timeline`, `agent-commits`, `version-actions`, `setup-without-terminal` | – | On `release-timeline` |
| 2 | What changed | `rendered-changes` | 1 | To do |
| 3 | Website previews | `site-previews` | 2 | To do |
| 4 | Comments on what you see | `rendered-comments`, `agents-outside-cli` | 3 | To do |
| 5 | Automatic versions | `heres-versions` | 2 | To do |
| 6 | Data and documents | `data-renderers`, `document-renderers` | 2 | To do |
| 7 | Quick Look | `quick-look` | 2 | To do |
| 8 | Agent's notes | `version-notes` | 1, and 2 for notes on files | To do |
| 9 | Live site servers | `server-previews`, `site-screenshots`, `start-preview` | 4, 5 | To do |
| 10 | Cloud sessions | `draft-status`, `cloud-comments` | 4 | To do |
| 11 | Text in code | `shown-text` | 4, 6 | To do |
| 12 | Comments on data and documents | `renderer-comments` | 4, 6 | To do |
| 13 | Pictures on comments | `dropped-screenshots` | 4, 8 | To do |

Releases 5 to 8 are the most standalone: no other release's code is needed beyond 1 and 2.

## Timeline release

- **`modes`** is the base of every other step.
- **`agent-commits`** fills the timeline: Claude Code commits only when asked.
- **`version-actions`** needs only `modes` and `timeline`. Its ⋯ button in the one scroll comes with `rendered-changes`.
- **`setup-without-terminal`** isn't needed by the timeline's code. It's in for people who don't use a terminal, and its updater brings them the later releases.
- **Not in it:** Product mode shows changed files as the file list and line diff until release 2.

## What ties the steps together

Found by listing, for each step's commit, which other steps' files it edits or imports:

| Step | Tie | Strength |
|---|---|---|
| `site-previews` | Adds the Website view beside `rendered-changes`' one scroll | Code |
| `rendered-comments` | Adds pins to `site-previews`' web views, and quotes to `rendered-changes`' prose view | Code |
| `agents-outside-cli` | Extends `setup-without-terminal`'s Setup section; `read_screenshot` reads `rendered-comments`' screenshots | Code |
| `heres-versions` | Extends `version-actions`, the timeline and the changes summary | Code |
| `document-renderers` | Uses `data-renderers`' zip and XML readers | Code |
| `shown-text` | Uses `data-renderers`' JSON and XML readers, and `rendered-comments`' prose comments | Code |
| `draft-status`, `cloud-comments`, `start-preview` | Extend `agents-outside-cli`'s review message | Code |
| `site-screenshots` | Moves and deletes its pictures with `heres-versions`' folder histories | Small |
| `version-notes` | Shows a file's notes in `rendered-changes`' one scroll | Small |
| `quick-look` | Shares a zip helper with `data-renderers`, in the test repositories only | Small |

## Conflicts to expect

The first three steps of release 1 picked without conflicts, since nothing before them was skipped. The other two came after three skipped steps:

| Step | Source files in conflict | What they were |
|---|---|---|
| `version-actions` | 11, one of them a view not released yet | Neighboring lines, one git command and one access level that skipped steps had added, and `GitRunner`'s output, which a skipped step had split |
| `setup-without-terminal` | 2 | Neighboring lines |

Docs and tests conflict too. Tests that list every tool, such as `ModesTests.swift`, `tools.test.js` and `bridge.test.js`, conflict in each release that adds a tool.

Some steps' commits also hold fixes to code already released. Before a release, read the pull requests of the steps still to come for them. `GitRunner`'s timeout, fixed in `agents-outside-cli` (#40), came with release 1.

## Making a release

1. Branch from `main`, once the releases it needs have merged.
2. Cherry-pick each step's commit from `modes` with `git cherry-pick -x`, its plan's commit first. Each step is one commit, titled with its pull request.
3. Resolve each conflict against the step's own diff, `git show <commit> -- <file>`. Git's conflict hunks also hold neighboring lines of steps not released yet; leave those out.
4. Leave out what the step adds to a view that isn't released yet, and bring it with that view's release.
5. Regenerate the fixtures with `swift run make-fixtures`, never by hand.
6. In `docs/modes-roadmap.md` and `docs/roadmap.md`, keep this branch's side: they already describe every step. In the roadmap, point the released steps' plan links at `feature-plans/`. Update the status above.
7. Run `swift test`, the web tests and `scripts/build.sh release`.

`modes` takes no new work: a fix goes to `main`. After the last release, `git diff main origin/modes` shows anything left behind.

