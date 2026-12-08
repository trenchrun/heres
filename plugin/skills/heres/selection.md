# The user's selection

## Reading it

Run `heres selection`. It prints `{"version": 1, "windows": [...]}` with one entry: the most recently focused window of the current directory's repo, in any of its worktrees, or of any repo when none of its windows is open. Its `repo` says which; check it before acting on the selection. When the user names another worktree or repo, run `heres selection --all`: it lists every worktree open in a window, the most recently shown first. Each entry has:

- `repo`: its worktree's top level.
- `commit`: the selected commit's full hash, or null.
- `uncommitted`: true when the user is looking at the uncommitted changes or a range to the working tree. `commit` is then null, `parent` is the commit they're compared with: HEAD, a range's base, or `"empty"` before the first commit; `lines` number `old` in it and `new` in the working tree.
- `range`: true when the user is looking at a range's combined changes. `parent` is then the base, and `commit` the head, or null with `uncommitted` true for a range to the working tree.
- `parent`: the commit it is compared with, `"empty"` for a root commit, or null.
- `file`: the shown diff's `path`, and its `oldPath` before a rename or copy; or null.
- `note`: the note the user is on, from a set posted with `heres notes`: its `number`, the set's `count` and its `text`. It is present while the window shows that note's place, and its file when it has one; null otherwise.
- `lines`: the diff lines the user selected, each with `kind` (`" "`, `"-"` or `"+"`), its `old` (parent) and `new` (commit) line numbers, null on the side that lacks it, and `text`. `truncated` is true when more were selected than listed, or when lines were left out to fit the user's size limit, 25,000 characters by default, or the prompt. Lines selected with `--lines` appear here like the user's own.

When more context is needed, or `truncated` is true, read it with git in `repo`: `git show <commit>`, `git diff <parent> <commit> -- <path>`. For the uncommitted changes, `git diff <parent> -- <path>`, or the file itself when it is untracked or `parent` is `"empty"`. For a range, `git log <parent>..<commit>` lists its commits and `git diff <parent> <commit> -- <path>` shows its diff; to the working tree, `git log <parent>..HEAD` and `git diff <parent> -- <path>`.

## A Send with the prompt

When the user has set up Heres' prompt hook, a selection they sent with ⌘↩ arrives with their next prompt, introduced as sent from Heres, in `heres selection`'s format. Use it as the selection they mean. Run `heres selection` only for what is selected now.

## Waiting for a Send

When the user will pick something in Heres for you, as in "wait while I select the lines", run `heres selection --wait`.

- Before running it, tell the user to press ⌘↩ (Edit ▸ Send Selection to Agent) when ready.
- It prints `{"version": 1, "windows": [...]}` with the entry that was sent, with the same fields, as they were when the user pressed Send.
- It can take minutes. Run it in the background when the shell tool reports back when the command ends, as Claude Code's `run_in_background` does.
- `--timeout <seconds>` sets when it gives up, from 1 to 3600 seconds; the default is 600.
