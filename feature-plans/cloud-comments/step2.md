# Step 2: Who gets each comment

## Goal

The page's modules decide where each draft goes and write a session's message. A comment sent to a session is stored as such, and agents on this Mac don't get it.

## Files affected

- `web/js/cloud-sessions.js`, new: reads sessions and routes drafts.
- `web/js/draft-status.js`: exports `reachedFrom`.
- `web/js/review.js`: numbers chosen drafts; `reviewParams` carries `session`.
- `web/js/review-message.js`: the message for a session.
- `Sources/GitCore/Review.swift`: `ReviewComment.session`.
- `Sources/heres-cli/ReviewOutput.swift`: `unrepliedComments` leaves sent-to-session comments out.
- Tests: `cloud-sessions.test.js` (new), `review.test.js`, `review-message.test.js`, `ReviewTests`, `ReviewOutputTests`, `MCPToolsTests`.
- `docs/cli.md`, `docs/mcp.md`, `CLAUDE.md` (who gets comments).

## Change surface

```js
/** The cloud session that made a version, from `parseCommit`'s result; null for none. */
export function sessionOf(commit)

/** The versions of the drafts whose session isn't known yet, each once. */
export function versionsToRead(review, sessions)

/** Where the drafts go: [{ session: string|null, keys: number[] }], sessions first, null for agents on this Mac. */
export function destinations(review, { sessions, finished, refused, on })
```

- `sessions` maps a version to its session or null, `finished` holds the versions a main branch has, `refused` the sessions that can't take comments, and `on` is the switch.
- `destinations` orders sessions by their first draft, and keeps the drafts' order in each.

```js
const [first] = destinations(state.review, { sessions, finished, refused, on: active('cloudSend') });
```

**Reading a session,** a decision:

1. The author's email is `noreply@anthropic.com`, ignoring case.
2. The last message line that is `Claude-Session:` and an address `https://claude.ai/code/session_…`, with nothing after it but a query or spaces. The key ignores case.
3. The id passes `CloudSession`'s rule. Otherwise null.

**Numbering.** `numberDrafts(review, keys)` numbers only those drafts, after the highest number, and returns what it does today. Without `keys` it numbers all.

**The stored comment.** `session` is optional, a string `CloudSession` accepts. The page sets it on a comment it sent to a session, and `reviewParams` includes it. The coded form prints it, so `heres review --all` and `read_reviews` with every comment show it.

**Who reads what:**

| Reader | A comment sent to a session |
|---|---|
| the hook, a wait, a channel notice | not there: a Send names only the local comments |
| `heres review`, `read_reviews` | left out |
| both with `--all` or its MCP form | there, with `session` |
| `reply_to_review`, `heres review reply` | still takes a reply |

**The message.** `reviewMessage(comments, { review, instructions, subjects, cloud })`. With `cloud`:

- no comment line and no closing line names a screenshot or picture, and `attachments` is empty;
- after the opening and the mode's instructions comes "Commit the changes and push your branch: the user sees them in Heres from there."

Without it, the text is today's, unchanged.

## Verified by

- `node --test web/test/cloud-sessions.test.js`: a real cloud commit's message; a local session's author; no line, two lines, a malformed id and another host; each routing rule, a range, uncommitted changes, two sessions with local drafts, and the switch off.
- `node --test web/test/review.test.js web/test/review-message.test.js`: chosen drafts numbered after sent ones; the message with and without `cloud`, for comments with a screenshot and a picture. Existing tests stay as they are.
- `swift test`, filters `ReviewTests`, `ReviewOutputTests` and `MCPToolsTests`: the coded form both ways, an invalid `session`, and each reader in the table.
