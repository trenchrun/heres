---
name: heres
description: Cite commits, ranges of commits, files and diff lines as links that open in the Heres app whenever pointing the user at specific history in a Git repo; show a commit, a range of commits such as a branch's work, a file or lines, or the uncommitted changes, in Heres when the user asks; post notes on commits, files and lines in Heres, stepped through as a guided tour, when the user asks to be walked through changes or history, as in "walk me through this branch", or for notes or an explanation in Heres; read what the user has selected in Heres when they refer to "this commit", "these lines" or what they're looking at in Heres; wait for a selection the user will send from Heres; or address a review the user sends from Heres, with comments on diff lines and files, or wait for one when they will review in Heres.
---

# Heres

Heres, a history viewer for Git, shows a repo's history on macOS: the commit graph, a commit's changed files and their diffs, a range of commits with their combined changes, and the uncommitted changes. The `heres` command opens it, prints links that open it, shows an agent's notes in it, reports what the user has selected in it, prints the reviews the user sends from it, and shows replies to their comments.

## Linking

When you point the user at commits, files or lines to look at, cite them as Markdown links, unprompted. `heres link` builds each URL: it takes the same arguments as opening, except `--background`, and prints a `heres://open` URL. It doesn't need Heres running.

- Write `[label](url)`, never inside backticks or a code block. Keep labels short: a short hash, a path, `path:40-58`.
- Link what the user should look at, not every mention.
- Chain several calls in one shell command, such as `heres link --commit a1b2c3d && heres link --commit a1b2c3d --file src/app.js --lines 40-58`; each prints one URL.
- A range between two commits, such as a branch's commits: `heres link diff <a>...<b> [--file <path>] [--lines <n>[-<m>]] [--side old|new]`, with the commit forms of `heres diff` below. The URL holds the ends' full hashes, so it shows the same range after the branches move.
- Clicking a link brings Heres to the front on the target. The URL holds this machine's path to the repo.
- Uncommitted changes, and ranges to the working tree, get no links. Cite in-progress lines as plain text, such as `src/app.js:40-58`, since they move as the file changes.

## Opening

Run `heres [--commit <rev>] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background] [path]` only when the user asks to see something in Heres. It brings Heres to the front and selects the commit, the file's diff when given, and the lines in it when given.

- `path`: a folder in the repo, the current directory by default.
- `<rev>`: any git revision, such as `HEAD~1`, a tag or a short hash.
- `--file <path>`: relative to the current directory, or absolute. It needs `--commit`.
- `--lines <n>[-<m>]`: one line or a range of lines in the file's diff. It needs `--file`.
- `--side old|new`: `new`, the default, numbers the lines in the commit; `old` numbers them in its parent, the first parent of a merge. It needs `--lines`.
- `--background`: updates Heres without bringing it to the front. Use it when the user asked Heres to follow along without interrupting them.

The window shows a notice when the commit isn't in its loaded history, when it doesn't change the file, and when the lines aren't all in the diff, which shows only changed lines and their context.

## Showing the uncommitted changes and ranges

Run `heres diff [<rev> | <a> <b> | <a>..<b> | <a>...<b>] [--merge-base] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background]` from the repo's folder only when the user asks to see the uncommitted or in-progress changes, or a range of commits such as a branch's work, in Heres. Without revisions, it brings Heres to the front on the repo's uncommitted changes: staged, unstaged and untracked, each file compared between HEAD and the working tree, refreshed as files change.

With revisions, as `git diff` takes them, it opens a range:

- `<base>...HEAD`: a branch's commits since it left `<base>`, such as `main...HEAD`. Use it to review a branch's committed work.
- `--merge-base <base>`: the working tree against the merge base of `<base>` and HEAD. Use it to review a branch's work including its uncommitted changes, even after `<base>` moved on.
- `<rev>`: the working tree against exactly that revision.
- `<a> <b>` or `<a>..<b>`: commit `<b>` against commit `<a>`. `<a>...<b>` and `--merge-base <a> <b>` compare `<b>` with the merge base of the two.
- An omitted side of `..` or `...` is HEAD. When the ends have several merge bases, it uses the first and names it in a warning on stderr.

The window lists the range's commits and shows their combined changes, from the base to the head or the working tree, until the user closes the range. A range to the working tree refreshes as files change, as the uncommitted changes do.

- It takes no path: it opens the repo containing the current directory.
- `--file <path>`: relative to the current directory, or absolute. It takes no `--commit`.
- `--lines <n>[-<m>]`: one line or a range of lines in the file's diff. It needs `--file`.
- `--side old|new`: `new`, the default, numbers the lines in the working tree, or the head commit of a range between two commits; `old` numbers them in HEAD, or a range's base. It needs `--lines`.
- `--background`: as in Opening.

The window shows a notice when there are no uncommitted changes or the range has no changes, when the file has none, and when the lines aren't all in its diff.

## Showing notes

Run `heres notes [--background]` from the repo's folder only when the user asks to be walked through changes or history, such as a branch's work or how a feature evolved, or to see notes or an explanation in Heres. Never post notes unprompted.

It reads a note set as JSON from stdin, or from a file given as its argument. Pass the JSON through a quoted heredoc, so the shell leaves the text as written:

```sh
heres notes <<'EOF'
{
  "title": "How renames are parsed",
  "notes": [
    {"commit": "HEAD~2", "text": "This commit adds rename detection."},
    {"commit": "HEAD~2", "file": "web/js/parse.js", "lines": "40-58", "text": "Pairs each `R` entry with its old path."},
    {"uncommitted": true, "file": "web/js/main.js", "lines": "12", "side": "old", "text": "This line is replaced below."},
    {"base": "main", "commit": "HEAD", "mergeBase": true, "file": "README.md", "text": "The branch's doc change."}
  ]
}
EOF
```

- `title`: optional, one line.
- `notes`: the notes, in the order the user steps through them. Each has:
  - `commit`: any revision, as `--commit` takes it, compared with its first parent; or `"uncommitted": true`, the uncommitted changes against HEAD. One of the two, not both.
  - `base`: a revision that makes the note's place a range, as `heres diff <base> <commit>` compares, or `heres diff <base>` with `uncommitted`.
  - `mergeBase`: `true` compares with the merge base of `base` and `commit`, or of `base` and HEAD with `uncommitted`, as `--merge-base` does. It needs `base`.
  - `file`: a path relative to the repo's top level, as git prints it, not to the current directory.
  - `lines`: `"<n>[-<m>]"`, one line or a range of lines in the file's diff. It needs `file`.
  - `side`: `"old"` or `"new"`, the default, numbering the lines as `--side` does. It needs `lines`.
  - `text`: the note, in the Markdown subset below.
- `--background`: as in Opening.

Heres shows the first note, as `heres` or `heres diff` would show its commit, uncommitted changes or range, file and lines. The user steps through the set from a bar below the toolbar; each note shows as a card under its lines, at the top of the file's diff, or under the commit's details. A new set replaces the one the window shows.

Writing notes:

- One point per note, in a few sentences.
- For a tour, order the notes as the user should read them.
- Pin notes to lines the diff shows: changed lines and their context. A note on other lines shows at the top of the diff instead.
- A range note shows on the range the user opens with `heres diff` only when its ends are the same: `"base": "main", "commit": "HEAD", "mergeBase": true` matches `heres diff main...HEAD`.
- Notes stay at their line numbers. After editing lines that notes are on, post the set again.
- Limits: 100 notes, 2,000 characters each, and a 200-character title.
- The Markdown subset: paragraphs, bulleted or numbered lists one level deep, fenced code blocks, inline code, bold and italic. Headings, quotes, tables and links show as typed, so write no links.

## Reading the selection

Run `heres selection`. It prints `{"version": 1, "windows": [...]}`, the most recently focused window first. Use the first window unless the user names a repo. Each window has:

- `repo`: the repo's top level.
- `commit`: the selected commit's full hash, or null.
- `uncommitted`: true when the user is looking at the uncommitted changes or a range to the working tree. `commit` is then null, `parent` is the commit they're compared with: HEAD, a range's base, or `"empty"` before the first commit; `lines` number `old` in it and `new` in the working tree.
- `range`: true when the user is looking at a range's combined changes. `parent` is then the base, and `commit` the head, or null with `uncommitted` true for a range to the working tree.
- `parent`: the commit it is compared with, `"empty"` for a root commit, or null.
- `file`: the shown diff's `path`, and its `oldPath` before a rename or copy; or null.
- `note`: the note the user is on, from a set posted with `heres notes`: its `number`, the set's `count` and its `text`. It is present while the window shows that note's commit, uncommitted changes or range, and its file when it has one; null otherwise.
- `lines`: the diff lines the user selected, each with `kind` (`" "`, `"-"` or `"+"`), its `old` (parent) and `new` (commit) line numbers, null on the side that lacks it, and `text`. `truncated` is true when more were selected than listed, or when lines were left out to keep the output under 25,000 characters or to fit the prompt's context. Lines selected with `--lines` appear here like the user's own.

When more context is needed, or `truncated` is true, read it with git in `repo`: `git show <commit>`, `git diff <parent> <commit> -- <path>`. For the uncommitted changes, `git diff <parent> -- <path>`, or the file itself when it is untracked or `parent` is `"empty"`. For a range, `git log <parent>..<commit>` lists its commits and `git diff <parent> <commit> -- <path>` shows its diff; to the working tree, `git log <parent>..HEAD` and `git diff <parent> -- <path>`.

When the user has set up Heres' prompt hook, a selection they sent with ⌘↩ arrives with their next prompt, introduced as sent from Heres, in `heres selection`'s format. Use it as the selection they mean. Run `heres selection` only for what is selected now.

### Waiting for a Send

When the user will pick something in Heres for you, as in "wait while I select the lines", run `heres selection --wait`.

- Before running it, tell the user to press ⌘↩ (Edit ▸ Send Selection to Agent) when ready.
- It prints `{"version": 1, "windows": [...]}` with the one window that sent, with the same fields as `heres selection`, as they were when the user pressed Send.
- It can take minutes. Run it in the background when the shell tool reports back when the command ends, as Claude Code's `run_in_background` does.
- `--timeout <seconds>` sets when it gives up, from 1 to 3600 seconds; the default is 600.

## Addressing a review

The user reviews your work in Heres: they comment on diff lines or files of a commit, the uncommitted changes or a range, then press Send Review (⇧⌘↩). A review reaches you:

- with the user's prompt, when they have set up Heres' prompt hook, introduced as a review sent from Heres;
- from `heres review`, run from the repo's folder when the user refers to their review in Heres;
- or from `heres review --wait`.

When the user will review in Heres, as in "I'll review it in Heres", tell them to press Send Review (⇧⌘↩, Edit ▸ Send Review to Agent) when ready, and run `heres review --wait` from the repo's folder in the background, as for the selection's wait. It prints the review the user sends next, with the comments it carried. `--timeout` works as for `heres selection --wait`.

`heres review` prints `{"version": 1, "reviews": [...]}`: the reviews of the repo's windows, in any of its worktrees, the most recently focused first, each with every comment sent so far. It takes their latest Send, so it doesn't also arrive with the next prompt. The prompt and `--wait` give the same format with only the comments the Send carried. A prompt's review too long to include names `heres review` instead; run it. Each review has `repo`, the window's repo top level, `review`, its id, and `comments`, each with:

- `number`: the comment's number, from 1 in the order sent.
- `commit`, `uncommitted` and `base`: what it is on, as a note's place: a commit compared with its first parent, the uncommitted changes against HEAD, or a range from `base` to `commit` or to the working tree.
- `file`: a path relative to the repo's top level. `lines`: its `side` (`"old"` or `"new"`), `start` and `end`, numbered as `--side` numbers them; absent on a comment on the whole file.
- `diffLines`: the lines the user commented on, as they saw them, with `kind`, `old`, `new` and `text`, as `heres selection` reports lines. A review that arrives with the prompt may leave them out to fit.
- `text`: the comment, in the Markdown subset notes use.
- `reply`: the reply the comment was given, with its `text` and whether it was `addressed`; absent until then.

Fixing a review:

- Fix what each comment asks, and reply to it as soon as it is done, so the user sees your progress.
- Line numbers on the working tree are as of the comment, and the lines may have moved since. Find them by `diffLines`' text.
- Don't commit the work under review unless the user asks: comments on uncommitted lines go outdated once the lines are committed.

### Replying to comments

Run `heres review reply` from any folder. It reads the replies as JSON from stdin, or from a file given as its argument; pass them through a quoted heredoc, as for notes:

```sh
heres review reply <<'EOF'
{"review": "<the review's id>", "replies": [{"comment": 3, "text": "Renamed it to `total`.", "addressed": true}]}
EOF
```

- `review`: the `review` id of the review you received.
- `replies`: 1 to 100 replies, each to a different comment, with:
  - `comment`: the comment's `number`.
  - `text`: one short paragraph, in the Markdown subset notes use; at most 2,000 characters.
  - `addressed`: `true` when the code changed as the comment asks; `false`, with the answer in `text`, for a question, a disagreement or a change not made.

Heres shows each reply on its comment's card, without coming to the front. A later reply to the same comment replaces the earlier one. Reply only to comments in the review you received.

## Errors

- Exit 1: give the message back to the user as it is. "Heres isn't running." and "Heres quit." mean asking the user to open Heres. From `heres notes`, "doesn't name a commit" and "have no merge base" mean a revision in the input to fix, not a message to relay. From `heres review reply`, "isn't open in Heres" means the user closed the review: tell them instead of retrying; "isn't a comment sent" means a comment number to fix.
- Exit 2: a mistake in the call; fix it. From `heres notes` and `heres review reply`, the message names the place in the input to fix, such as `notes[2].lines` or `replies[1].text`.
- Exit 3: nothing was sent before the `--wait` timeout. Ask the user instead of waiting again unprompted.

## Limits

- Heres shows committed history, ranges of commits and the uncommitted changes, against HEAD or a range's base. `heres diff` writes nothing: it doesn't stage, discard or touch the index.
- Its only writes are the user's own Fetch and Pull, from its toolbar or menu, and Download, from its changed files in a partial clone. The `heres` command neither fetches, pulls nor downloads.
- Notes live in the window only: Heres writes nothing to the repo, and a set is gone once the user closes it or the window.
- A review lives in its window only: the user may close it; `heres review` then no longer lists it, and `heres review reply` refuses replies to it.
- Don't run `heres`, `heres diff` or `heres notes` unprompted, even with `--background`: an open replaces what the window shows, and can widen its branch scope and clear its search. Without `--background`, it also takes focus. Links are the unprompted way to point.
