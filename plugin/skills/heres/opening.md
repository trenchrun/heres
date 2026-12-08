# Opening Heres

Run these only when the user asks to see something in Heres. Each brings Heres to the front on the target; `--background` updates Heres without bringing it to the front, for a user who asked it to follow along without interrupting them. An open switches the repo's window to the worktree it runs in, replaces what it shows there, and can widen its branch scope and clear its search.

## A commit, a file or lines

`heres [--commit <rev>] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background] [path]` selects the commit, the file's diff when given, and the lines in it when given.

- `path`: a folder in the repo, the current directory by default.
- `<rev>`: any git revision, such as `HEAD~1`, a tag or a short hash.
- `--file <path>`: relative to the current directory, or absolute. It needs `--commit`.
- `--lines <n>[-<m>]`: one line or a range of lines in the file's diff. It needs `--file`.
- `--side old|new`: `new`, the default, numbers the lines in the commit; `old` numbers them in its parent, the first parent of a merge. It needs `--lines`.

The window shows a notice when the commit isn't in its loaded history, when it doesn't change the file, and when the lines aren't all in the diff, which shows only changed lines and their context.

## The uncommitted changes and ranges

`heres diff [<rev> | <a> <b> | <a>..<b> | <a>...<b>] [--merge-base] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background]` takes no path: it opens the repo containing the current directory. Without revisions, it shows the uncommitted changes: staged, unstaged and untracked, each file compared between HEAD and the working tree, refreshed as files change.

With revisions, as `git diff` takes them, it opens a range:

- `<base>...HEAD`: a branch's commits since it left `<base>`, such as `main...HEAD`. Use it to review a branch's committed work.
- `--merge-base <base>`: the working tree against the merge base of `<base>` and HEAD. Use it to review a branch's work including its uncommitted changes, even after `<base>` moved on.
- `<rev>`: the working tree against exactly that revision.
- `<a> <b>` or `<a>..<b>`: commit `<b>` against commit `<a>`. `<a>...<b>` and `--merge-base <a> <b>` compare `<b>` with the merge base of the two.
- An omitted side of `..` or `...` is HEAD. When the ends have several merge bases, it uses the first and names it in a warning on stderr.

The window lists the range's commits and shows their combined changes, from the base to the head or the working tree, until the user closes the range. A range to the working tree refreshes as files change.

- `--file` and `--lines` work as above, without `--commit`.
- `--side old|new`: `new`, the default, numbers the lines in the working tree, or a range's head commit; `old` numbers them in HEAD, or a range's base.

The window shows a notice when there are no changes, when the file has none, and when the lines aren't all in its diff.

## What Heres writes

- `heres diff` writes nothing: it doesn't stage, discard or touch the index.
- Heres' only writes are the user's own Fetch and Pull, from its footer or menu, Download, from its changed files in a partial clone, Remove, from the worktree overview, which deletes a worktree's folder, Clean Up, from its footer or menu, which removes worktrees and deletes local branches, and one Fetch when a repository's window opens, from the app, `heres` or a link. The `heres` command itself never fetches, pulls or downloads.
