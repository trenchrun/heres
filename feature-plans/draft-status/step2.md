# Step 2: Asking for reply lines

## Goal

Copy as message asks the agent for a `Heres-Reply` line in the commit that addresses a comment, and its commit sentence no longer contradicts that.

## Files affected

- `Sources/GitCore/ReviewInstructions.swift`, `Modes.swift`: `messageInstructions`, in the `mode` reply in place of `reviewInstructions`.
- `web/js/tools.js`, `web/js/main.js`: the renamed field, and the review's id passed to the message.
- `web/js/review-message.js`: the paragraph.
- Tests: `ReviewInstructionsTests`, `ModesTests`, `review-message.test.js`, `tools.test.js`.
- The fixtures that record a `mode` reply.
- `docs/cli.md`: what the message asks for.

## Change surface

```swift
public var messageInstructions: String?
```

It holds Plain replies' existing sentence, then for Task commits "The user asks you to commit the changes.", for the tools on; nil when neither is. `ResolvedTools.reviewInstructions` stays as it is for the CLI, the hook and the MCP server.

**The message.** `reviewMessage` also takes the review's id. After the opening and the instructions, it adds a paragraph:

> When a commit makes the change a comment asks for, add a line for that comment at the end of its message, before your usual trailers and without a blank line between them: `Heres-Reply: 1f3a-3 <what you changed, in one plain sentence>`, where 3 is the comment's number.

The code and the example number are the copied review's and the first copied comment's.

## Verified by

- `swift test --filter` on the two suites: the sentences by tool, the new one within `AgentCosts.reviewSentence`, the reply's field, and the CLI's instructions unchanged.
- `node --test` on the two test files: the paragraph's code and number, with and without instructions, after a numbered copy and a repeated one.
- `swift run make-fixtures`: only the `mode` replies change.
