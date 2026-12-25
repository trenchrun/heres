# Step 1: Reading reply lines

## Goal

GitCore finds the commits that hold a review's lines, and a pure module reads them. Nothing shows in the window yet.

## Files affected

- `Sources/GitCore/GitCommand.swift`: the `commitReplies` command.
- `Sources/GitCore/GitRequest.swift`, `GitClient.swift`, `BridgeRequest.swift`: the request, its run and its decoding.
- `Sources/GitCore/Values.swift`: `ReviewCode`.
- `Sources/make-fixtures/main.swift`: refuses the request.
- `web/js/reply-lines.js`, new.
- Tests: `GitCommandTests`, `GitClientTests`, `BridgeRequestTests`, `ValuesTests`; `reply-lines.test.js` (new).

## Change surface

**Request.** `commitReplies {code, since}` → `{log}`.

- `code`: exactly 4 characters of `0-9a-f`. `since`: whole seconds, 0 or more. Unknown keys are refused.
- Not recorded in fixtures: `make-fixtures` refuses it, since the code is random.

**Command.** `git log -z -E -i --since=<since> --grep=^heres-reply:[[:space:]]*<code>- --format=%H%x00%ct%x00%B --branches --remotes [HEAD] --`

- HEAD only when it resolves. With no ref and an unborn HEAD, the log is empty.
- `-E` is passed so the user's `grep.patternType` doesn't change the pattern.
- `refs/heres/` and tags aren't read.

**Swift.**

```swift
case commitReplies(code: ReviewCode, since: Int)
```

`ReviewCode` is a validated value type, as `CommitHash` is.

**`reply-lines.js`.**

| Function | Input | Output |
|---|---|---|
| `reviewCode` | a review id | its first 4 characters in lowercase |
| `parseCommitReplies` | the reply | commits `{hash, time, message}`; throws naming what was expected |
| `replyLines` | a message | `{lines: [{code, number, text}], rest}`: every review's lines, and the message without them |
| `newReplies` | a review, commits, the hashes already applied | `{batches, hashes}`: batches as `applyReplies` takes them, oldest commit first, all `addressed` |

```js
const { batches, hashes } = newReplies(review, parseCommitReplies(reply), applied);
```

Rules for a line:

1. It starts at the beginning of a line with `Heres-Reply:` in any case, then `<4 hex>-<number>`, then text.
2. Following lines that start with a space or a tab, and aren't blank, continue it, joined by one space.
3. A line without text, or with a number of 0 or over 9 digits, isn't a reply and stays in the message.
4. A text over 2,000 UTF-16 code units is cut as `cutText` cuts.
5. The last line for a comment wins within a commit.
6. `rest` has no trailing blank lines and no run of blank lines where lines were removed. Other trailers stay.

## Verified by

- `swift test --filter` the suites above:
  - the command's arguments, transports disallowed, no writing subcommand;
  - on a real repository: a line among trailers, one above a blank line, one in lowercase, another review's code, a commit older than `since`, one only on a remote branch, an unborn HEAD;
  - invalid codes and times refused.
- `node --test web/test/reply-lines.test.js`: each rule above, malformed output, a commit applied once, and an unknown number passed on.

## Left to later steps

Asking agents for the lines: step 2. Making the request and showing the replies: step 3.
