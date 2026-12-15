# Step 3 — Copy as message, Copy Screenshots and Tell Claude

## Goal

The user copies their comments as a message to paste into any agent's chat, then the comments' screenshots to paste after it. After Send Review, Heres offers the sentence that makes an MCP agent read the review: "Check my Heres comments".

## Files affected

- `Sources/GitCore/BridgeRequest.swift`: `copyScreenshots`.
- `Sources/Heres/Bridge.swift`: answers `copyScreenshots` from the window's ledger.
- `Sources/Heres/Screenshots.swift`: the ledger's read without forgetting, and writing files to the pasteboard.
- `Sources/Heres/MainMenu.swift`: Edit ▸ Copy Review as Message, after Send Review to Agent, with the Reviews tool.
- `Sources/Heres/RepoWindowController.swift`: its action, which sends the page the `copyMessage` command.
- `web/js/main.js`: the copy flow, Copy Screenshots, and Send Review's notice.
- `web/js/review-view.js`: the review bar's Copy as Message button.
- `web/js/tools.js`: `copyMessage` needs `reviews`, as `sendReview` does.
- `web/js/words.js`: the notices, in both vocabularies.
- `web/js/bridge.js`: the mock answers `copyScreenshots` and keeps `globalThis.heres.lastCopiedScreenshots`.
- `Tests/GitCoreTests/BridgeRequestTests.swift`, `Tests/AppTests/ScreenshotsTests.swift`, `web/test/tools.test.js`, `web/test/words.test.js`.
- `docs/cli.md`: Copy as message, Copy Screenshots and Tell Claude, in the window's reviews.
- `CLAUDE.md`: Architecture's Heres line gains the review's message and screenshots copied to the pasteboard.

## Change surface

**`copyScreenshots`,** a bridge request:

| | Shape |
|---|---|
| Request | `{paths: [string]}`: 1 to 100 absolute paths ending in `.png`, each within `ReviewComment.maxScreenshotPath` |
| Reply | `{count}`: how many files went on the clipboard |
| Error | `screenshotsGone`: "The screenshots are gone: Heres deletes them when their review or window closes." The clipboard is unchanged |

- **What it copies:** only paths in this window's screenshot ledger whose files exist, in the request's order. They go on the general pasteboard as file URLs, one item each, replacing its contents, as Finder copies files.
- **Refusal:** with none left to copy, it refuses with `screenshotsGone`.

```swift
extension ScreenshotLedger {
    /// The requested paths this ledger holds, in the requested order, without forgetting them.
    func held(_ requested: [String]) -> [String]
}

extension Screenshots {
    /// Replaces the pasteboard's contents with the files' URLs, one item each, in order.
    @MainActor static func copy(_ paths: [String], to pasteboard: NSPasteboard)
}
```

**The `copyMessage` command.** Edit ▸ Copy Review as Message has no key equivalent, and is enabled while the Reviews tool is on. It sends the page `{type: "command", name: "copyMessage"}`, as Send Review to Agent sends `sendReview`.

**The review bar.** It gains Copy as Message beside Send:

- It shows while the bar shows, and isn't confirming a close.
- It is enabled when the review has drafts, or sent comments without a reply.

```js
createReviewBar(root, { onStep, onShowCurrent, onSend, onCopy, onClose, onDiscard, onKeep })
bar.show({ position, count, counts, drafts, copyable, confirming })
```

**The copy flow.** It runs from the button or the command:

1. Take `messageComments(state.review, state.editor)` from step 2. A refusal shows as the notice.
2. When `numbered`, store the numbered review with `setReview`: its sent comments and the remaining drafts' count. No Send is made, so neither the hook nor a wait delivers them.
   - A failure shows "Your comments couldn't be numbered: <error>" and copies nothing.
   - Drafts written meanwhile keep their state, as with Send Review.
3. Build `reviewMessage` with the `mode` reply's `reviewInstructions`, and the subjects of the loaded commits. Copy its text with `copyText`. A failure shows "The message couldn't be copied: <error>".
4. Show the copied notice. When the message names screenshots, its action is Copy Screenshots, which sends `copyScreenshots` with the message's paths.

Send Review and the copy flow don't run at the same time: each refuses while the other runs, as Send Review refuses a second Send.

**The notices.** These texts are decisions:

| Key | Git terms | Plain words | Action |
|---|---|---|---|
| `reviewSent` | Review sent. Without Heres' hook, tell your agent: “Check my Heres comments” | Comments sent. Tell Claude: “Check my Heres comments” | Copy: copies `Check my Heres comments` |
| `messageCopied` | Copied {count} comments as a message. Paste it where you talk to your agent. | The same | Copy Screenshots, when the message names screenshots |
| `messageCopiedOne` | Copied 1 comment as a message. Paste it where you talk to your agent. | The same | Copy Screenshots, when the message names a screenshot |
| `screenshotsCopied` | Copied {count} screenshots. Paste them after the message. | The same | — |
| `screenshotCopied` | Copied 1 screenshot. Paste it after the message. | The same | — |

- `review-message.js` exports the sentence as `CHECK_COMMENTS`. The notices fill it in, so it matches `read_reviews`' description from step 1.
- Send Review's notice replaces today's "Review sent to your agent." in both modes.

## Verification

Write the tests first.

- **Swift:** `swift test --filter BridgeRequestTests` and `--filter ScreenshotsTests`, then `swift test`.
  - `copyScreenshots` decodes 1 to 100 paths, and refuses none, 101, a relative path, a path not ending in `.png`, and one over the length limit, each naming `paths`.
  - The ledger's `held` keeps the requested order, leaves out paths it doesn't hold, and forgets nothing: a later `take` still returns them.
  - `Screenshots.copy` on a named, temporary pasteboard leaves one file URL item per path, in order.
- **Web:** `node --test web/test/tools.test.js web/test/words.test.js`, then `node --test 'web/test/**/*.test.js'`.
  - `copyMessage` is hidden with Reviews off, like `sendReview`.
  - Each new notice key exists in both vocabularies.
- **Build:** `scripts/build.sh debug`.
- **Mock-mode review:**
  - `?mock=website&mode=product`: pin an element and write a comment, then use Copy as Message.
    - `globalThis.heres.lastCopied` holds the message with "Screenshot 1", and the notice offers Copy Screenshots.
    - Copy Screenshots fills `lastCopiedScreenshots`.
    - A second Copy as Message without new drafts copies the same comment again.
    - Send Review then shows the plain-words notice, and its Copy fills `lastCopied` with the sentence.
  - `?mock`: the git-terms notice after Send Review, and Copy as Message on line comments with diff blocks.
- **Launch, asked first:** a scratch repository with a Markdown file, Rendered Markdown and Screenshots on.
  - A comment on selected text, then Copy as Message: `pbpaste` prints the message.
  - Copy Screenshots: `osascript -e 'clipboard info'` lists a file URL type.
  - Send Review's Copy: `pbpaste` prints `Check my Heres comments`.

Pasting into Claude's apps and claude.ai is checked in step 6.
