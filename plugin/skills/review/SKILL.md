---
name: review
description: Address the review sent from Heres, fixing what each comment asks and replying to it.
disable-model-invocation: true
argument-hint: [focus]
---

Address the user's review from Heres. Focus, if given: $ARGUMENTS

Use Heres' MCP tools when they're listed, else the `heres` command. Read `${CLAUDE_PLUGIN_ROOT}/skills/heres/reviews.md` first, and `${CLAUDE_PLUGIN_ROOT}/skills/heres/mcp.md` for the tools. On an error, follow Errors in `${CLAUDE_PLUGIN_ROOT}/skills/heres/SKILL.md`.

1. If a review sent from Heres came with this prompt, use it. Otherwise read the comments still without a reply: `read_reviews`, else `heres review`.
2. With none, tell the user to press ⇧⌘↩ in Heres to send their review, then wait for it: `wait_for_review`, else `heres review --wait` in the background.
3. Fix what each comment asks, only those the focus names when given, such as a file or comment numbers. Reply to each as soon as it's done: `reply_to_review`, else `heres review reply`, with `addressed` true when the code changed as asked, or false with the answer.
4. Don't commit unless the user asks.
