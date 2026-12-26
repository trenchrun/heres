# Cloud comments: plan summary

## Goal

Send Review reaches Claude's cloud sessions. Comments on a version that a cloud session made go straight into that session, which makes the changes and pushes them. The replies come back in its commits, as they do since [`draft-status`](../draft-status/summary.md). Nothing needs setting up on claude.ai or in the repository.

This is step 9 of [the roadmap's Modes](../../docs/modes-roadmap.md#order), in place of `mailbox-relay`. It builds on:

- [`draft-status`](../draft-status/summary.md): cloud drafts on the timeline, and replies read from commits;
- [`agents-outside-cli`](../agents-outside-cli/summary.md): Copy as message, whose text is what a session gets;
- [`setup-without-terminal`](../setup-without-terminal/summary.md): finding and running the user's `claude`.

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **Which comments go to a session.** A comment goes to the cloud session that made its version when all of these hold:
  1. The version's author is `noreply@anthropic.com`, as in cloud sessions. A local session's commits have the user as author.
  2. Its message has a line `Claude-Session: https://claude.ai/code/session_…`. The last one counts.
  3. Neither the main branch nor the online main branch has the version. A finished draft's session is done.

  A range counts as its newer version. Every other comment, those on uncommitted changes included, goes to agents on this Mac as today.
- **Send Review.** One button and ⇧⌘↩, for both destinations. Its label names where the comments go:

  | The drafts are for | Plain words | Git terms |
  |---|---|---|
  | agents on this Mac | Send 2 comments | Send 2 comments |
  | one cloud session | Send 2 comments to Claude (cloud) | Send 2 comments to Cloud Session |
  | several destinations | Send 3 comments, with a tooltip counting each | the same |

  - Agents on this Mac don't get the comments sent to a session: not from the hook, a wait, `heres review` or `read_reviews`. `--all` still prints them.
  - A comment sent to a session says so on its card.
  - The footer then says what was sent and how its changes arrive, and offers Open Session.
- **When Heres can't send:**
  - **Without the `claude` command, or when a comment has a picture the user added:** the button reads Copy and Open Session. It copies the message and opens the session in the browser, leaving one paste. The footer offers to copy the pictures too.
  - **The session is gone, archived or someone else's:** the footer says so, the comments stay drafts, and the next Send Review gives them to agents on this Mac.
  - **Any other failure,** such as signed out or offline: the comments stay drafts, and the footer shows Claude Code's reason and offers Copy and Open Session.
- **A new tool,** `cloudSend`, "Cloud sessions", a switch in Agent after Reviews. On in both modes. Off, every comment goes to agents on this Mac. It needs Reviews on, and is hidden in a folder's history.
- **Mock mode:** the `website` set's cloud draft names its session, and parameters show each failure.
- **Docs:** `docs/settings.md`, `docs/cli.md`, `docs/mcp.md`, `docs/claude-code.md`, `docs/development.md`, README, both roadmaps, and `CLAUDE.md`.
- **The roadmaps.** Step 9 becomes `cloud-comments`. The relay, the Linux `heres`, the hooks and the setup script move to Heres Mobile, with what this plan's research found about them.

Approving this plan approves these `CLAUDE.md` edits, all in Architecture:

- the app also runs the user's `claude` to send a message to a cloud session, only from Send Review;
- through it, comments reach Anthropic, beside the hosts Heres contacts itself;
- `Sources/Heres` sends comments to a cloud session and opens it in the browser;
- `heres review`, the hook and the MCP server leave out comments sent to a cloud session.

## Out of scope

- The mailbox relay, a Linux `heres`, and hooks or a setup script for cloud sessions.
- Sending pictures or screenshots into a session: the command takes text only.
- Signing in to Claude Code from Heres, and using the desktop app's own copy of `claude`.
- A cloud session's status, screenshots and examples in Heres.
- Fetching by itself after a send. The user presses Get latest or Fetch.
- Send Selection (⌘↩) to a cloud session, and starting a new one.
- Cloud agents other than Claude's, which keep Copy as Message.

## Approach

- **GitCore** gains a validated session id, three app requests, the comment's stored `session`, and the switch. It gains no git command: the page reads a version's author and message with the existing `commit` request.
- **`ClaudeCode`** in the app sends the message through the user's `claude`, on stdin.
- **Pure modules:** `cloud-sessions.js`, new, reads the session, routes the drafts and tells failures apart. `review.js` numbers some drafts at a time. `review-message.js` writes the message without attachments.
- **`main.js`** sends each destination's comments in turn and shows the result.

### The command

```
claude -p --cloud <session id> --output-format json
```

The message goes on stdin, never as an argument. It runs from the home folder with a 60-second limit. Heres relies on:

| Outcome | Output |
|---|---|
| sent | exit 0; stdout holds `{"ok":true,"session_id","url"}` |
| not sent | exit 1; stdout holds `{"ok":false,"session_id","error"}` |
| Claude Code isn't set up for it | exit 1; the reason on stderr, nothing on stdout |

### Bridge contract

| Request | Params | Reply |
|---|---|---|
| `claudeCommand` | none | `{found: boolean}`: whether a `claude` is in a place Heres looks, without running it |
| `sendToCloud` | `{session, message}` | `{}`, or a failure: `claudeNotFound`, `cloudSessionGone`, `cloudSendUnknown` or `cloudSendFailed` |
| `openCloudSession` | `{session}` | `{}` once the browser opens `https://claude.ai/code/<session>` |
| `setReview`, `sendReview` | a comment may have `session` | as today |

### Sending

A decision, implemented in `cloud-sessions.js` and `main.js`:

1. The drafts are grouped by destination: sessions in the order of their first comment, then agents on this Mac.
2. Each group in turn is numbered after the comments already sent, and sent. A group that fails goes back to drafts, and the next is still tried.
3. A session's comments are stored with their `session` once Claude Code says they were sent, through `setReview`, which makes no Send for local agents.
4. Send Review stays disabled until every group is done.

### The message

Copy as message's text, with two changes for a session:

- It names no attachments. Comments keep their page, element, quote and lines.
- After the mode's instructions it adds: "Commit the changes and push your branch: the user sees them in Heres from there."

## Dependencies

None added. Swift 6 language mode (tools 6.0), Node 22 or later, macOS 14 and git 2.36 or later at runtime, unchanged.

**Claude Code** (`code.claude.com/docs`, December 2026, and tests on 2.1.358):

- `claude -p --cloud <session id>` queues a message into an existing session and exits. It needs a claude.ai sign-in, and takes up to 10 MB on stdin.
- Claude adds the `Claude-Session` line to a cloud session's commits by default. A repository can turn it off with `attribution.sessionUrl`. All five cloud commits checked, in two repositories, had it.
- **Tested end to end** on `heres-cloud-test`: a message in Copy as message's form, sent to a session idle for 19 hours, was accepted in under a second. The session committed the change 9 seconds later with the right `Heres-Reply` line, and had pushed it within half a minute.
- An unknown session fails as the table above says. A message that starts with `--` is read as text.

**Why not the relay for this step:** a cloud session's hooks run only when the user sends a prompt, so they would still have to open the session. Hooks from the repository don't run in a project's threads or in sessions with several repositories. The relay also needs hosting, a Linux build, encryption without CryptoKit or a package, and settings on claude.ai.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| The oldest Claude Code with this command | Not checked in advance: its documentation names no version. An older one fails with its own message, and Copy and Open Session follows | Reports of a confusing failure |
| A send that takes over 60 seconds | "It may have arrived": the comments stay drafts, and the footer offers Open Session to check before sending again | Claude Code offering a way to ask |
| Threads of a claude.ai project | Treated as any session: their commits should have the same line. Not tested | A thread refusing messages |
| Automatic screenshots left out of a message | Left out, and the footer says so: the element, quote and page say where. Only pictures the user added make Heres copy instead | Agents missing what a comment means |
| A session the user has moved on from, with its draft still open | Gets the comments: it has the context, and the label says where they go | — |
| Two people's cloud drafts in one repository | A teammate's session answers "not found", so its comments go to agents on this Mac from then on in that window | — |

## Risk and rollback

- **Read-only guarantee:** unchanged. No new git command, and nothing writes to a repository. The session changes and pushes its own branch, as when the user types to it.
- **What leaves the Mac.** The comments, with the lines and text they quote, go to Anthropic through the user's own `claude` and account. They go only from the button, whose label says so, and use the user's Claude plan as typing would.
- **Untrusted input.** A `Claude-Session` line comes from the repository, so anyone who can push there can write one.
  - Heres takes only `session_` and 10 to 64 letters and digits, passes it as one argument without a shell, and builds the address it opens itself.
  - Such a line can only name a session the user's account can open. At worst, a comment and the text it quotes reach another session of theirs.
- **Changed behavior.** Comments on an unfinished cloud version stop reaching agents on this Mac. The label, `docs/settings.md` and the switch cover it.
- **What could break:**
  - **Local Send Review.** Numbering some drafts at a time touches its path. Its existing tests stay as they are, and a review without cloud versions must send exactly what it sends today.
  - **Double work,** when an agent on this Mac also reads a comment sent to a session. Tests cover each reader.
  - **Claude Code changing its output.** Any output Heres doesn't expect counts as a failure and keeps the drafts.
- **Stored data:** the switch in `modes.json`, which older versions keep and ignore, and `session` in the state file, which the app rewrites at each launch and which its own `heres` command reads.
- **Rollback:** turn the switch off, revert the steps' commits on `modes`, or don't merge `modes`. A message already sent stays in its session.

## Step index

Expected size: about 1,200 lines including tests, without the recorded fixtures.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Sending through `claude`: the session id, the command with its message on stdin, and the three requests; README, `CLAUDE.md` | — | `swift test` (ids, each outcome of the command, a long message on stdin, the requests' limits); `scripts/build.sh debug` |
| 2 | Who gets each comment: `cloud-sessions.js`, numbering some drafts, the session's message, and the stored `session` that local agents' reads leave out; `docs/cli.md`, `docs/mcp.md`, `CLAUDE.md` | — | `node --test` (routing, numbering, the message); `swift test` (the stored form, and each reader) |
| 3 | Send Review to a session: the switch, the label, the card and the result; `docs/settings.md`, `docs/development.md` | 1, 2 | `swift test` (the catalog); `node --test` (labels, the mock); `swift run make-fixtures`; mock-mode review of `?mock=website&mode=product`, `?mock=website` and `settings.html?mock` |
| 4 | When Heres can't send: Copy and Open Session, sessions that are gone, and the other failures; `docs/claude-code.md`, `docs/cli.md`, `docs/development.md`, README, both roadmaps | 3 | `node --test` (which delivery, which failure); mock-mode review of each failure; asked first, with the app and the `heres-cloud-test` repository: a review sent, answered and shown after a fetch |
