# Step 3: Send Review to a session

## Goal

Send Review sends comments on a cloud version to the session that made it, and says so before and after.

## Files affected

- `Sources/GitCore/Modes.swift`: the `cloudSend` switch, after `reviews`.
- `web/js/tools.js`, `web/js/modes-model.js`: its name, "Cloud sessions", its description, and that a folder's history hides it.
- `web/js/cloud-sessions.js`: the button's label.
- `web/js/main.js`: reading sessions, and sending each destination.
- `web/js/review-view.js`: the button's label and tooltip, and the card's badge.
- `web/js/words.js`: the texts in both vocabularies.
- `web/js/bridge.js`: the mock's answers.
- `Sources/RepoBuilder/WebsiteRepo.swift`: a `Claude-Session` line on both gallery commits.
- Fixtures: `website.json`, `modes.json`.
- Tests: `ModesTests`, `tools.test.js`, `cloud-sessions.test.js`, `bridge.test.js`.
- `docs/settings.md`, `docs/development.md`.

## Change surface

**The switch.** On in both modes. It acts only with Reviews on. Description: "Send Review gives comments on a version that a Claude cloud session made to that session, through your claude command. It uses your Claude plan, as a message you type there does."

**Reading sessions.** When the review has drafts on versions not read yet, the page asks for each with the existing `commit` request, and keeps the answers for the window's life. `finished` comes from the main branch and the online one, whichever tools are on.

**The button:**

```js
/** The Send button's text and tooltip for the destinations. */
export function sendLabel(destinations, words)
```

| State | Text | Tooltip |
|---|---|---|
| no drafts | Send Review, disabled | — |
| sessions being read | Send 2 comments, disabled | — |
| only agents on this Mac | Send 2 comments | — |
| one session | Send 2 comments to Claude (cloud); in git terms, to Cloud Session | — |
| several destinations | Send 3 comments | 2 to Claude (cloud), 1 to agents on this Mac |
| sending | the same text, disabled | — |

A session that can't be read shows the notice "Heres couldn't check where your comments go: {error}". Pressing Send then reads again, and sends nothing unless that succeeds. ⇧⌘↩ and the menus follow the same rules: nothing goes to a session before the label could name it.

**Sending.** As the summary's Sending says. For a session: number the group, build the message with `cloud`, `sendToCloud`, then carry the numbered comments with their `session` and store them with `setReview`. For agents on this Mac: `sendReview` as today, `sent` naming only that group.

- Drafts edited or deleted meanwhile are handled as `carryNumbered` does today.
- If storing fails after a send, the comments stay sent, and the notice says agents on this Mac may still read them.
- Replies are read from commits as after Copy as message.

**After it:**

| Result | Notice | Action |
|---|---|---|
| sent to a session | "Sent 2 comments to Claude (cloud). Get latest shows its changes once Claude has pushed them." In git terms, "Fetch shows its commits". | Open Session |
| the same, with automatic screenshots left out | adds "Screenshots weren't sent." | Open Session |
| sent to agents on this Mac | today's | today's |
| both | the session's, then "1 comment went to agents on this Mac." | Open Session |
| any failure | "Your comments couldn't be sent to Claude (cloud): {error}", as a failure | — |

**The card.** The badge of a comment with `session` and no reply reads "Sent to Claude (cloud)", in git terms "Sent to cloud session".

**Mock.** `claudeCommand` finds one, `sendToCloud` succeeds, and `heres.lastCloudSend` keeps its params. `openCloudSession` keeps its session in `heres.lastAction`.

**Left to step 4:** comments with the user's pictures are sent without them here, and every failure shows alike.

## Verified by

- `swift test --filter ModesTests`: the catalog and each mode's defaults.
- `node --test`, on the four test files: every row of the button's table, the switch hidden in a folder's history, and the mock.
- `swift run make-fixtures`: only the gallery commits, what names them, and the catalog change.
- Mock-mode review:
  - `?mock=website&mode=product`: a comment on the gallery draft, then another on a main version; the label, the tooltip, the cards and the notice. `heres.lastCloudSend` holds the message, and `heres.lastReviewSent` only the other comment.
  - `?mock=website`: the same in git terms.
  - `settings.html?mock`: the switch.
