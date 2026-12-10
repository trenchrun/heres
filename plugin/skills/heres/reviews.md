# Reviews

The user comments on diff lines or files of a commit, the uncommitted changes or a range in Heres, then presses Send Review (⇧⌘↩). A review reaches you:

- with the user's prompt, introduced as a review sent from Heres, through Heres' prompt hook;
- from `heres review`, run from the repo's folder when the user refers to their review in Heres;
- or from `heres review --wait`.

When the user will review in Heres, as in "I'll review it in Heres", tell them to press Send Review (Edit ▸ Send Review to Agent) when ready, and run `heres review --wait` from the repo's folder in the background, as with Claude Code's `run_in_background`. It prints the review the user sends next, with the comments it carried. `--timeout <seconds>`, from 1 to 3600, sets when it gives up; the default is 600.

## What a review holds

`heres review` prints `{"version": 1, "reviews": [...]}`: the reviews of the repo's worktrees, most recently shown first, each with its comments still without a reply, from any Send; a review without any is left out. `--all` lists every comment sent, with its reply. Both take the latest Send of each review they print, so it doesn't arrive with the next prompt. The prompt and `--wait` give this format with the comments the Send carried. A review too long for the prompt names `heres review` instead; run it.

`instructions`, if present, is what the user asks of the replies and commits: follow it.

Each review has `repo`, its worktree's top level, `review`, its id, and `comments`, each with:

- `number`: from 1 in the order sent.
- `commit`, `uncommitted` and `base`: what it is on, a commit compared with its first parent, the uncommitted changes against HEAD, or a range from `base` to `commit` or to the working tree.
- `file`: a path relative to the repo's top level. `lines`: its `side` (`"old"` or `"new"`), `start` and `end`; absent on a comment on the whole file.
- `diffLines`: the lines commented on, as the user saw them, with `kind`, `old`, `new` and `text`, as `heres selection` reports lines. Absent when left out to fit the user's size limit, or with quoted lines turned off.
- `text`: the comment, in Markdown.
- `reply`: the reply given, with its `text` and whether it was `addressed`; absent until then.

## Fixing a review

- Fix what each comment asks, and reply to it as soon as it is done, so the user sees your progress.
- Line numbers on the working tree are as of the comment; the lines may have moved since. Find them by `diffLines`' text, or read them at `lines` when it is absent.
- Don't commit the work under review unless the user asks: comments on uncommitted lines go outdated once the lines are committed.

## Replying

Run `heres review reply` from any folder. It reads JSON from stdin, or from a file given as its argument; pass it through a quoted heredoc:

```sh
heres review reply <<'EOF'
{"review": "<the review's id>", "replies": [{"comment": 3, "text": "Renamed it to `total`.", "addressed": true}]}
EOF
```

- `review`: the received review's `review` id.
- `replies`: 1 to 100 replies, each to a different comment, with:
  - `comment`: the comment's `number`.
  - `text`: one short paragraph, at most 2,000 characters, in Markdown without links or headings.
  - `addressed`: `true` when the code changed as the comment asks; `false`, with the answer in `text`, for a question, a disagreement or a change not made.

Heres shows each reply on its comment's card, without coming to the front. A later reply to the same comment replaces the earlier one. Reply only to comments in the review you received.

A review lives in its window only: once the user closes it, `heres review` no longer lists it and `heres review reply` refuses replies to it.

## Errors of `heres review reply`

- Exit 1 with "isn't open in Heres": the user closed the review; tell them instead of retrying. With "isn't a comment sent": a comment number to fix.
- Exit 2: the message names the place in the input to fix, such as `replies[1].text`.
