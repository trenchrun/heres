---
name: heres
description: Cite commits, files and diff lines as links that open in the Heres app whenever pointing the user at specific history in a Git repo; show a commit, file or lines, or the uncommitted changes, in Heres when the user asks; read what the user has selected in Heres when they refer to "this commit", "these lines" or what they're looking at in Heres; or wait for a selection the user will send from Heres.
---

# Heres

Heres, a history viewer for Git, shows a repo's history on macOS: the commit graph, a commit's changed files and their diffs, and the uncommitted changes. The `heres` command opens it, prints links that open it, and reports what the user has selected in it.

## Linking

When you point the user at commits, files or lines to look at, cite them as Markdown links, unprompted. `heres link` builds each URL: it takes the same arguments as opening, except `--background`, and prints a `heres://open` URL. It doesn't need Heres running.

- Write `[label](url)`, never inside backticks or a code block. Keep labels short: a short hash, a path, `path:40-58`.
- Link what the user should look at, not every mention.
- Chain several calls in one shell command, such as `heres link --commit a1b2c3d && heres link --commit a1b2c3d --file src/app.js --lines 40-58`; each prints one URL.
- Clicking a link brings Heres to the front on the target. The URL holds this machine's path to the repo.
- Uncommitted changes get no links. Cite in-progress lines as plain text, such as `src/app.js:40-58`, since they move as the file changes.

## Opening

Run `heres [--commit <rev>] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background] [path]` only when the user asks to see something in Heres. It brings Heres to the front and selects the commit, the file's diff when given, and the lines in it when given.

- `path`: a folder in the repo, the current directory by default.
- `<rev>`: any git revision, such as `HEAD~1`, a tag or a short hash.
- `--file <path>`: relative to the current directory, or absolute. It needs `--commit`.
- `--lines <n>[-<m>]`: one line or a range of lines in the file's diff. It needs `--file`.
- `--side old|new`: `new`, the default, numbers the lines in the commit; `old` numbers them in its parent, the first parent of a merge. It needs `--lines`.
- `--background`: updates Heres without bringing it to the front. Use it when the user asked Heres to follow along without interrupting them.

The window shows a notice when the commit isn't in its loaded history, when it doesn't change the file, and when the lines aren't all in the diff, which shows only changed lines and their context.

## Showing the uncommitted changes

Run `heres diff [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background]` from the repo's folder only when the user asks to see the uncommitted or in-progress changes in Heres. It brings Heres to the front on the repo's uncommitted changes: staged, unstaged and untracked, each file compared between HEAD and the working tree, refreshed as files change.

- It takes no path: it opens the repo containing the current directory.
- `--file <path>`: relative to the current directory, or absolute. It takes no `--commit`.
- `--lines <n>[-<m>]`: one line or a range of lines in the file's diff. It needs `--file`.
- `--side old|new`: `new`, the default, numbers the lines in the working tree; `old` numbers them in HEAD. It needs `--lines`.
- `--background`: as in Opening.

The window shows a notice when there are no uncommitted changes, when the file has none, and when the lines aren't all in its diff.

## Reading the selection

Run `heres selection`. It prints `{"version": 1, "windows": [...]}`, the most recently focused window first. Use the first window unless the user names a repo. Each window has:

- `repo`: the repo's top level.
- `commit`: the selected commit's full hash, or null.
- `uncommitted`: true when the user is looking at the uncommitted changes. `commit` is then null, `parent` is the HEAD commit they're compared with, or `"empty"` before the first commit, and `lines` number `old` in HEAD and `new` in the working tree.
- `parent`: the commit it is compared with, `"empty"` for a root commit, or null.
- `file`: the shown diff's `path`, and its `oldPath` before a rename or copy; or null.
- `lines`: the diff lines the user selected, each with `kind` (`" "`, `"-"` or `"+"`), its `old` (parent) and `new` (commit) line numbers, null on the side that lacks it, and `text`. `truncated` is true when more were selected than listed, or when lines were left out to keep the output under 25,000 characters or to fit the prompt's context. Lines selected with `--lines` appear here like the user's own.

When more context is needed, or `truncated` is true, read it with git in `repo`: `git show <commit>`, `git diff <parent> <commit> -- <path>`. For the uncommitted changes, `git diff <parent> -- <path>`, or the file itself when it is untracked or `parent` is `"empty"`.

When the user has set up Heres' prompt hook, a selection they sent with ⌘↩ arrives with their next prompt, introduced as sent from Heres, in `heres selection`'s format. Use it as the selection they mean. Run `heres selection` only for what is selected now.

### Waiting for a Send

When the user will pick something in Heres for you, as in "wait while I select the lines", run `heres selection --wait`.

- Before running it, tell the user to press ⌘↩ (Edit ▸ Send Selection to Agent) when ready.
- It prints `{"version": 1, "windows": [...]}` with the one window that sent, with the same fields as `heres selection`, as they were when the user pressed Send.
- It can take minutes. Run it in the background when the shell tool reports back when the command ends, as Claude Code's `run_in_background` does.
- `--timeout <seconds>` sets when it gives up, from 1 to 3600 seconds; the default is 600.

## Errors

- Exit 1: give the message back to the user as it is. "Heres isn't running." and "Heres quit." mean asking the user to open Heres.
- Exit 2: a mistake in the call; fix it.
- Exit 3: nothing was sent before the `--wait` timeout. Ask the user instead of waiting again unprompted.

## Limits

- Heres shows committed history and the uncommitted changes against HEAD. `heres diff` writes nothing: it doesn't stage, discard or touch the index.
- Its only writes are the user's own Fetch and Pull, from its toolbar or menu, and Download, from its changed files in a partial clone. The `heres` command neither fetches, pulls nor downloads.
- Don't run `heres` or `heres diff` unprompted, even with `--background`: an open replaces what the window shows, and can widen its branch scope and clear its search. Without `--background`, it also takes focus. Links are the unprompted way to point.
