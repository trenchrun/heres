# Step 4: When Heres can't send

## Goal

Every comment for a session has a way there, or back to agents on this Mac, and a real session confirms the whole path. The roadmaps say where the relay went.

## Files affected

- `web/js/cloud-sessions.js`: how a group is delivered, and what a failure leads to.
- `web/js/main.js`: copying and opening, refused sessions, and the failures' actions.
- `web/js/words.js`: the texts.
- `web/js/bridge.js`: the mock's failures.
- Tests: `cloud-sessions.test.js`, `bridge.test.js`.
- `docs/claude-code.md`, `docs/cli.md`, `docs/development.md`, README.
- `docs/modes-roadmap.md`, `docs/roadmap.md`.

## Change surface

```js
/** How a session's comments go: 'copy' without a claude command or with a picture the user added, else 'send'. */
export function delivery(comments, { found })

/** What a failed send leads to: 'refuse' the session, 'check' it, or 'copy' the message instead. */
export function afterFailure(code)
```

`found` is `claudeCommand`'s reply, asked each time the drafts gain a session as destination.

**Copy and Open Session.** The button's text when the only destination is delivered by copying. It numbers the comments, copies the message as Copy as Message writes it, attachments included, with the sentence asking for a commit and a push, stores the comments with their `session`, and opens the session.

- Notice: "Copied 2 comments. Paste them into the session that opened." Its action is Copy Screenshots, Copy Pictures or Copy Images when the message has attachments.
- If copying fails, the comments stay drafts and nothing opens. If opening fails, they stay copied, and the notice says to open the session on claude.ai.
- With several destinations, those that can be sent go first. Then one group is copied, since the clipboard holds one message. Any other such group stays in drafts, and the notice says "Send again for the next session."

**Failures:**

| Code | Notice, as a failure | Action | Then |
|---|---|---|---|
| `cloudSessionGone` | "Claude's session can't take your comments: {error}. Send again to give them to agents on this Mac." | — | the session is refused for the window's life, and the label changes |
| `cloudSendUnknown` | "{error} Check the session before you send again." | Open Session | drafts stay |
| `claudeNotFound`, `cloudSendFailed` | "Your comments couldn't be sent to Claude (cloud): {error}" | Copy and Open Session | drafts stay until the action runs |

When several groups fail, the notice joins their texts and keeps the first one's action.

**Mock.** `?claudeCommand=missing` finds none. `?cloudSend=gone`, `unknown` or `failed` makes the send fail that way, with Claude Code's own texts.

**Docs.**

- `docs/claude-code.md`, Cloud sessions: step 3 becomes Send Review, with Copy and Open Session for the other cases. It needs `claude` signed in with `claude auth login` to the account that has the session. The closing sentence no longer says a Send doesn't reach these sessions.
- `docs/cli.md`: Send Review's destinations. README: the cloud paragraph.
- `docs/modes-roadmap.md`: row 9 is `cloud-comments`; the relay leaves the four needs and Cloud sessions; its table gains the summary's tested facts; notes and screenshots stay on the Mac until Heres Mobile's relay carries them.
- `docs/roadmap.md`: the relay serves phones alone, and the Linux host's item gains the hooks and the setup script. Its Open list gains what the research found:
  - cloud hooks run only on a prompt or a session's start, and not from the repository in a project's threads or in sessions with several repositories;
  - a session reaches only allowed domains by default, `*.amazonaws.com` among them and `*.workers.dev` not;
  - an environment's variables and setup script are readable by everyone who uses it;
  - CryptoKit isn't on Linux, so encryption there needs a decision under the no-dependencies rule.

## Verified by

- `node --test`, on both test files: `delivery` and `afterFailure` for each case, and the mock's failures.
- Mock-mode review of `?mock=website&mode=product` with `&claudeCommand=missing`, with a picture added to a comment, and with each `&cloudSend=` value: label, notice, action, and whether the comments are drafts after. Once in git terms.
- `scripts/build.sh debug`.
- **The cloud test,** asked first. It needs one launch of the app, the user's Claude account, and a clone of `heres-cloud-test`. It adds a commit to that repository's draft.
  1. Fetch, comment twice on the opening hours draft, and press Send Review. Check the label and the notice.
  2. Check that `heres review` in the clone prints neither comment, and `--all` both.
  3. Fetch once the session has pushed. Both comments read Addressed, and the version's card lists the replies.
  4. Add a picture to a new comment. Check that Copy and Open Session opens the right session with the message on the clipboard. Pasting it is optional.

  Results go into the roadmap's table. If the session doesn't push or reply, the message's sentence is reworded and tried once more; if it still fails, the run reports it.
