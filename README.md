<picture>
  <source media="(prefers-color-scheme: dark)" srcset="branding/wordmark-dark.svg">
  <img src="branding/wordmark-light.svg" alt="Heres" height="72">
</picture>

A history viewer for Git on macOS.

From Latin *hērēs*, heir: every commit inherits from the ones before it.

<img src="branding/screenshots/dark.png" alt="Heres showing a repo's commit graph, a commit's changed files and a word-level diff">

## What it does

- Shows the commit graph, with a lane for each branch and the merges between them.
- Lists each commit's changed files as a tree.
- Shows their diffs, unified or side by side, with word-level changes highlighted.
- Shows the uncommitted changes (staged, unstaged and untracked, against HEAD) in a mode of their own, refreshed live as files change.
- Refreshes live as the repo changes.
- Writes to a repo only when you click a button or use a menu command: Fetch (remote-tracking refs, tags and objects), a fast-forward-only Pull of the checked-out branch, and, in a partial clone, Download of a commit's missing file contents.
- Comes with a command and a Claude Code skill: open a commit or lines from the terminal, let an agent cite history as links that open in Heres, walk you through changes with notes in Heres, read what you've selected, and take your review of its changes.

## Build from source

Requirements: macOS 14 or later, and Command Line Tools 16 or later or Xcode 16 or later.

```
scripts/build.sh release
scripts/install.sh
```

`build.sh` builds `build/Heres.app`. `install.sh` builds it, copies it to `~/Applications`, links the `heres` command into `~/.local/bin` and links the Claude Code skill.

## Usage

```
heres [--background] [path]
heres --commit <rev> [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background] [path]
heres diff [<rev> | <a> <b> | <a>..<b> | <a>...<b>] [--merge-base] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background]
heres link [--commit <rev>] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [path]
heres link diff (<a> <b> | <a>..<b> | <a>...<b>) [--merge-base] [--file <path>] [--lines <n>[-<m>]] [--side old|new]
heres notes [--background] [<file> | -]
heres selection [--wait [--timeout <seconds>]]
heres review [--wait [--timeout <seconds>]]
heres review reply [<file> | -]
```

- `heres` opens the repo containing `path`, the current directory by default. You can also open a folder from the app's File menu.
- `--commit` selects a commit, any revision git understands, and `--file` shows that file's diff in it.
- `--lines` selects one line or a range, such as `40-58`, in that diff, numbered in the commit; `--side old` numbers them in the parent it's compared with. The window says when some of them aren't in the diff, which shows only changed lines and their context.
- `--background` updates Heres without bringing it to the front. A repo without a window opens one behind the app you're in.
- `heres link` prints the `heres://` URL that opens the same target, for a link to click, without opening Heres. `heres link diff` prints the URL of a range between two commits, fixed to their hashes; uncommitted changes get no links, since their lines move.
- `heres diff` opens the current directory's repo on its uncommitted changes, with `--file`, `--lines` and `--background` as above. Its lines are numbered in the working tree; `--side old` numbers them in HEAD. The window says when there are no uncommitted changes, or none in the file.
- `heres diff` with revisions opens a range, as `git diff` reads them: `<rev>` compares the working tree with a revision, `<a> <b>` or `<a>..<b>` compares two commits, and `<a>...<b>` compares `<b>` with the merge base of the two. `--merge-base` does the same for two revisions, or compares the working tree with the merge base of `<rev>` and HEAD, which reviews a branch's work, uncommitted changes included. An omitted side of `..` or `...` is HEAD. The toolbar shows the range in place of the branch selector: the log lists its commits, its toggle shows their combined changes, and choosing a commit or ⌘U keeps the range open until you close it. `--side old` numbers lines in the base.
- The Uncommitted toggle in the toolbar, or View ▸ Toggle Uncommitted Changes (⌘U), shows the uncommitted changes in place of a commit: each changed file once, compared between HEAD and the working tree, with its count on the toggle. The toggle, ⌘U, or choosing a commit in the log turns it off. With Follow HEAD on, a commit that moves HEAD turns it off and selects that commit, and changes appearing while HEAD is selected turn it on.
- `heres notes` shows an agent's notes in the current directory's repo. It reads a note set as JSON from a file or stdin: an optional title and up to 100 notes, in order, each on a commit, the uncommitted changes or a range, with an optional file and lines, and text in a Markdown subset. Paths are relative to the repo's top level. A new set replaces the window's set, which lasts until you close it or the window.
  ```sh
  heres notes <<'EOF'
  {"title": "How renames are parsed", "notes": [
    {"commit": "HEAD~2", "text": "Adds rename detection."},
    {"commit": "HEAD~2", "file": "web/js/parse.js", "lines": "40-58", "text": "Pairs each `R` entry with its old path."},
    {"base": "main", "commit": "HEAD", "mergeBase": true, "file": "README.md", "text": "The branch's doc change."}
  ]}
  EOF
  ```
- The notes bar, below the toolbar, shows the set's title and the current note's position, and steps through the notes, as View ▸ Previous Note (⌘[) and Next Note (⌘]) do. Stepping to a note shows it as `heres` or `heres diff` would. Each note on what the window shows appears as a card: under its last line in the diff, at the top of the diff, or under the commit's details or the summary of the changes. Clicking a card makes it the current note.
- `heres selection` prints what is selected in each open window as JSON, diff lines included, the most recently focused window first. `uncommitted` is true for a window showing the uncommitted changes, `range` for one showing a range's combined changes, and `note` holds the current note while the window shows what it is on.
- Edit ▸ Send Selection to Agent (⌘↩) sends the window's selection to an agent waiting with `heres selection --wait`, or with the [prompt hook](#prompt-hook) to your next Claude Code prompt. The wait prints it once, takes no Send made before it started, and gives up after `--timeout` seconds, 600 by default, with exit status 3.
- Edit ▸ Add Comment (⇧⌘K), or Comment in the diff's header, writes a comment on the selected diff lines, all in one hunk, or on the shown file when no lines are selected. A saved comment is a draft, shown as a card beside the lines, until you send it. Cards follow their lines as the working tree changes, and say Outdated when the lines are gone. The review bar, below the notes bar, counts the comments and steps through them, as View ▸ Previous Comment (⌥⌘[) and Next Comment (⌥⌘]) do. A review lasts until you close it or its window; closing a window or quitting Heres with unsent comments asks first.
- Edit ▸ Send Review to Agent (⇧⌘↩), or Send in the review bar, numbers the drafts and sends them as one review to an agent waiting with `heres review --wait`, or with the [prompt hook](#prompt-hook) to your next Claude Code prompt. `heres review` prints the reviews of the current directory's repo, in any of its worktrees, with each window's sent comments, and takes their latest Send so that the hook doesn't add it again.
- `heres review reply` is how the agent answers: it reads replies to a review's comments as JSON from a file or stdin, each with the comment's number, text and whether the comment was addressed. The review's window shows each reply on its comment's card, marked Addressed or Answered, without coming to the front.
- `heres selection` and the wait print compact JSON. A long selection leaves out its last lines to stay under 25,000 characters, and sets `truncated`.
- `heres --help` lists the options.

The toolbar shows how far the checked-out branch is ahead of and behind its upstream. Fetch (⇧⌘F) fetches all remotes; Pull (⇧⌘P) fetches, then fast-forwards the checked-out branch, and never creates a merge commit, rebases or overwrites local changes. Like `git pull`, it may then run git's automatic maintenance (`gc --auto`).

In a partial clone (`git clone --filter=…`), Heres doesn't download missing contents by itself. A commit whose contents are missing shows a Download button in its changed files, which fetches what that commit needs from the remote.

Reading the uncommitted changes runs your clean filters, as `git status` does. With Git LFS, diffs turn its filter off, and status may store a changed file whose size didn't change in `.git/lfs/objects`. Heres never writes `.git/index`.

The `skills/heres` skill teaches Claude Code to cite commits, files and lines as links that open in Heres, to open Heres on request, to walk you through changes with notes in Heres when you ask, to read what you've selected in it, to wait for a selection you send, and to fix what your review asks, replying to each comment. `install.sh` links it into `~/.claude/skills` (and `$CLAUDE_CONFIG_DIR/skills` when set). The link points into the checkout, so install from one you keep.

### Prompt hook

With Heres' Claude Code hook, a selection or a review you send reaches the next prompt you submit in a Claude Code session working in that repository, in any of its worktrees, unless an agent waiting with `heres selection --wait` or `heres review --wait`, or `heres review`, took it first. Each Send arrives once, and expires after 30 minutes. A review too long for the prompt arrives without its quoted lines, or as a pointer to `heres review`.

To set it up, merge this into `~/.claude/settings.json`, or `$CLAUDE_CONFIG_DIR/settings.json`:

```json
{
  "hooks": {
    "UserPromptSubmit": [
      { "hooks": [{ "type": "command", "command": "heres hook" }] }
    ]
  }
}
```

`heres` must be on the PATH Claude Code runs with; otherwise give its full path, such as `~/.local/bin/heres`.

## Development

- Tests: `swift test` and `node --test 'web/test/**/*.test.js'` (Node 22 or later).
- `scripts/dev.sh` serves the web UI in a browser on recorded fixtures, without building the app.
- `swift run make-fixtures` re-records those fixtures after a change to the git commands.
- `swift run make-fixtures --from <repo>` records a real repo into `web/dev-fixtures/` (not committed), shown with `?mock=<name>`.

A Swift shell runs a fixed set of git commands and hosts the web UI (`web/`) in a WKWebView; the UI parses git's output, lays out the graph and renders the views. `CLAUDE.md` describes the architecture and its rules, and `feature-plans/` holds the implementation plans.

## Support

If Heres is useful to you, you can [sponsor its development on GitHub](https://github.com/sponsors/trenchrun).

## License

[MIT](LICENSE).

Git is a trademark of Software Freedom Conservancy; Heres is not affiliated with the Git project.
