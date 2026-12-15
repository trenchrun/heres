# Step 2 — The message model

## Goal

The page can build the message that Copy as message puts on the clipboard. It decides which comments a copy takes, and turns them into Markdown for an agent's chat box, with the repository's review instructions. The window uses it in step 3.

## Files affected

- `Sources/GitCore/ReviewInstructions.swift` (new): the two review sentences, and a repository's instructions from its resolved tools, moved from the CLI.
- `Sources/GitCore/Modes.swift`: the window's `mode` reply gains `reviewInstructions`.
- `Sources/heres-cli/AgentInstructions.swift`: uses GitCore's sentences. Its `reviewInstructions(commonDir:besides:report:)` stays.
- `Tests/GitCoreTests/ReviewInstructionsTests.swift` (new): the sentences' caps and their joining, moved from `AgentInstructionsTests`.
- `Tests/CLITests/AgentInstructionsTests.swift`: loses the moved tests.
- `Tests/GitCoreTests/ModesTests.swift`: the reply's field.
- `web/js/tools.js`: `parseModeReply` checks and keeps `reviewInstructions`.
- `web/js/review-message.js` (new): which comments a copy takes, and the message.
- `web/test/review-message.test.js` (new), `web/test/tools.test.js`.
- `web/test/fixtures/modes.json`: re-recorded.
- `web/js/bridge.js`: only if the mock's `mode` reply drops fields it doesn't rebuild. It must pass `reviewInstructions` through from the recorded reply.

## Change surface

**The sentences in GitCore.** Their texts don't change. The CLI's callers keep calling `CLI.reviewInstructions(commonDir:besides:report:)`, which now uses this:

```swift
public enum ReviewInstructions {
    public static let plainReplies: String      // today's CLI.plainRepliesSentence
    public static let taskCommits: String       // today's CLI.taskCommitsReviewSentence
}

extension ResolvedTools {
    /// Plain replies' sentence, then Task commits', joined by a space, for the tools on; nil when neither is on.
    public var reviewInstructions: String? { get }
}
```

**The window's `mode` reply** gains one field. It is the repository's review instructions, as agents get them, or null:

```json
{ "mode": "product", "own": false, "choices": {…}, "on": […], "error": null,
  "reviewInstructions": "The user asks for replies in plain words, without code, file names or git terms. The user asks you to commit once every comment has its reply." }
```

- `parseModeReply` rejects a value that is neither a string nor null, naming `reviewInstructions`.
- The `Tools` typedef gains it.
- The mock passes the recorded value through. Its `on` and `off` parameters don't change it.

**Which comments a copy takes.** This is a decision, in `review-message.js`:

1. When the editor holds text, refuse with Send Review's notice for it.
2. When the review has drafts, number them as `numberDrafts` does. The copy takes those comments, and `numbered` is true.
3. Otherwise, it takes the sent comments without a reply, by number.
4. When there are none, refuse: "Write a comment to copy it as a message."

```js
/** The comments Copy as message takes, by the rule above: { review, comments, numbered }, or { refusal }. */
export function messageComments(review, editor)

/** The message for `comments`: { text, screenshots }, the screenshots' paths in the order the text names them. */
export function reviewMessage(comments, { instructions, subjects })
```

- `instructions` is the `mode` reply's `reviewInstructions`.
- `subjects` maps the commits the page has loaded to their subjects.

```js
const copy = messageComments(state.review, state.editor);
const { text, screenshots } = reviewMessage(copy.comments, { instructions: state.tools.reviewInstructions, subjects });
```

**The message.** This is a decision, in `review-message.js`. It speaks of the user in the third person, as the hook's delivery does.

1. **Opening:** "The user wrote these review comments in Heres, their Git client. Make the change each one asks for, then say by number what you did." Then a space and `instructions`, when not null.
2. **Each comment,** by number, after a blank line, in this order:
   1. **The heading line.** It starts with `**<n>.** `, then:
      - the file in backticks, when there is one;
      - then ", line <a>" or ", lines <a>–<b>", with " of the old version" when `lines.side` is `old`;
      - then ", in " and the place:
        - a commit: "commit `<7 characters>`", then " (“<subject>”)" when known;
        - the uncommitted changes: "the uncommitted changes";
        - a range: "commits `<base 7>..<commit 7>`";
        - the working tree against a base: "the working tree against `<base 7>`".
   2. "Page: `<page>`", when the comment has a page.
   3. "Element: `<element.path>`", when it has an element.
   4. "Removed text: “<quote>”" when `side` is `old`, else "Text: “<quote>”", when it has a quote.
   5. "Screenshot <k>", when it has a screenshot. `k` counts the message's screenshots from 1.
   6. Its `diffLines`, in a fenced `diff` block, each as its kind's character (`+`, `-` or a space) and its text. At most 20 lines are kept, followed by a line "…". The fence is longer than any run of backticks in the lines. There is no block without `diffLines`.
   7. Its text, each line after "> ".
3. **Closing,** when it names screenshots, after a blank line: "Screenshot 1 follows as an attachment." for one, else "Screenshots 1 to <n> follow as attachments, in that order."

An example, with a page comment and a line comment:

~~~markdown
The user wrote these review comments in Heres, their Git client. Make the change each one asks for, then say by number what you did. The user asks for replies in plain words, without code, file names or git terms.

**3.** `pricing.html`, lines 40–42, in commit `a1b2c3d` (“New pricing page”)
Page: `/pricing`
Element: `main > section.prices > h2`
Text: “Cats from $12 a month”
Screenshot 1
> Make it friendlier.

**4.** `styles.css`, line 12, in the uncommitted changes
```diff
-  color: #333;
+  color: #999;
```
> Too light to read.

Screenshot 1 follows as an attachment.
~~~

## Verification

Write the tests first.

- **Swift:** `swift test --filter ReviewInstructionsTests`, `--filter ModesTests` and `--filter AgentInstructionsTests`, then `swift test`.
  - The sentences keep their caps (`AgentCosts.reviewSentence`) and their order. These tests move from `AgentInstructionsTests` to `ReviewInstructionsTests` unchanged.
  - The `mode` reply carries the Product defaults' two sentences, null in Engineering's defaults, and Plain replies' alone when only it is on.
  - The CLI's review outputs are unchanged: `AgentInstructionsTests`' route tests still pass.
- **Fixtures:** `swift run make-fixtures`. Only `web/test/fixtures/modes.json` changes, gaining `reviewInstructions`.
- **Web:** `node --test web/test/review-message.test.js web/test/tools.test.js`, then `node --test 'web/test/**/*.test.js'`.
  - `parseModeReply` keeps a string or null and rejects a number.
  - `messageComments`:
    - drafts numbered after the sent comments;
    - no drafts, which takes the unreplied sent comments;
    - replied comments left out;
    - the editor's refusal;
    - the empty refusal.
  - `reviewMessage`:
    - one comment of each kind: a line comment on a commit with and without a known subject; a whole-file comment; the uncommitted changes; a range; the working tree against a base; old-side lines;
    - a prose quote on `old` and on `new`;
    - a page pin with element and screenshot;
    - instructions present and null;
    - a 25-line diff cut at 20 with "…";
    - a line holding three backticks, which gets a four-backtick fence;
    - multi-line text quoted line by line;
    - screenshot numbering and the closing for one and for several.
