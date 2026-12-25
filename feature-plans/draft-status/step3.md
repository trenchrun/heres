# Step 3: Replies in the window

## Goal

A reply line shows as the reply on its comment while the review is open, and on its version's card always.

## Files affected

- `web/js/main.js`: the request after each load, and applying the replies.
- `web/js/timeline.js`: `cardDetails` gains `replies`.
- `web/js/details-view.js`: the card's block.
- `web/js/words.js`: its texts.
- `web/js/bridge.js`: the mock's answer.
- The stylesheet that holds the card's details.
- Tests: `timeline.test.js`, `bridge.test.js`.
- `docs/cli.md` (where replies show), `docs/development.md`, `CLAUDE.md` (GitCore's line: it reads the commits that hold a review's reply lines).

## Change surface

**When the page asks.**

- After a load that succeeds, and after Copy as message numbers comments, while the review has a sent comment without a reply.
- `since` is 24 hours before the review's first comment was numbered, by Send Review or Copy as message. The page keeps that time with the review, outside `reviewParams`.
- A superseded read is dropped, as `latest` does. Replies for a review closed meanwhile are dropped without a notice.

**Applying.** Through `applyReplies` and `repliesNotice`, as agents' replies are, so the notice and the card's Addressed mark are the existing ones. With Reviews off, they join the existing offer. Applied hashes are kept with the review and forgotten with it.

**Failure.** The notice "Your agent's replies couldn't be read: {error}", as `takeReplies` shows. The same failure isn't repeated on each load.

**The card.** `cardDetails` returns `description` without reply lines, and `replies: [{number, text}]` in the message's order, whatever their review.

| State | Shows |
|---|---|
| no reply lines | the card as today |
| reply lines | under the description, "Replies to your comments", then "Comment 3: Made the heading friendlier" per line |
| only reply lines in the body | the block, without an empty description |

The heading is the same in git terms: "Replies to review comments". The commit pane keeps the message as written.

**Mock.** `?commitReplies` makes the mock answer `commitReplies` with one commit whose lines answer comments 1 and 2 with the code asked for. Without it, the log is empty.

## Verified by

- `node --test web/test/timeline.test.js web/test/bridge.test.js`: the card's fields for each state, and the mock's answer.
- Mock-mode review, `?mock=website&mode=product&commitReplies`: write two comments, Copy as Message, then reload the history with Get Latest; both read Addressed, with one notice. The same with `?mock&commitReplies` in Engineering mode.
- The card's block is reviewed once step 4 records a commit with a reply line, in step 6's review.
