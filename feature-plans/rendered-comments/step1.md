# Step 1 — Rendered comments for agents

## Goal

A review's comment can carry what the user saw in a rendered view: a quote, its side, a website page, an element and a screenshot. GitCore validates and codes these fields. The state file keeps them, and every route that delivers reviews to agents prints them. The skill and the MCP texts tell agents what the fields mean and how to find the passage. Nothing in the window makes such comments yet. Steps 4 and 7 do.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/Review.swift` | `ReviewElement`; `ReviewComment` gains `quote`, `side`, `page`, `element` and `screenshot`, with their rules, limits and coded form |
| `Sources/heres-cli/ReviewOutput.swift` | The compact form leaves out `element.html` as well as `diffLines` |
| `Sources/heres-cli/MCPTools.swift` | `read_reviews`' description and the server's reviews instructions name the new fields |
| `plugin/skills/heres/rendered.md` | New reference: the fields and how to act on them |
| `plugin/skills/heres/SKILL.md` | The reviews row of the reference table names `rendered.md` |
| `Tests/GitCoreTests/ReviewTests.swift` | The fields' rules, refusals and round trips |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | `setReview` and `sendReview` carrying the fields, and refusing bad ones by field |
| `Tests/GitCoreTests/SelectionSnapshotTests.swift` | A state file with a rendered comment reads back equal |
| `Tests/GitCoreTests/SkillTests.swift` | `rendered.md` joins the references checked against `AgentCosts.skillReference` |
| `Tests/CLITests/ReviewOutputTests.swift` | Printed and compact forms with rendered comments |
| `Tests/CLITests/HookTests.swift` | A review of rendered comments at their limits delivered within the hook's budget |
| `Tests/CLITests/MCPToolsTests.swift` | The reviews group and instructions under their caps, as the existing tests check |
| `docs/cli.md`, `docs/mcp.md` | The new fields, and the compact form leaving out `element.html` |

## Change surface

### Persisted data and the coded form

The coded form is what `setReview`, `sendReview`, the state file's `review`, `heres review`, the hook and the MCP tools carry. A comment gains these keys, each optional:

| Key | Value | Rule |
|---|---|---|
| `quote` | string | 1 to 1,000 UTF-16 code units, not blank as `Note.checkText` has it |
| `side` | `"old"` or `"new"` | Required when `quote`, `element` or `page` is present, and refused otherwise. Equal to `lines.side` when `lines` is present |
| `page` | string | Starts with `/`, at most `BridgeRequest.previewAddressLimit` characters |
| `element` | `{"path": string, "html": string}` | Each 1 to 500 UTF-16 code units, not blank. Requires `page`. Unknown keys refused |
| `screenshot` | string | An absolute path ending in `.png`, at most 1,024 characters |

- `lines` without `diffLines` is accepted when `page` is present. Without `page`, the existing rule holds: `lines` and `diffLines` come together.
- Refusals name the field after the existing prefix, such as `comments[2].element.path`.
- Older files are comments without the new keys, and they read as before.
- Encoding leaves out absent keys, as it does today.

```swift
/// A comment's element on a website page: a CSS selector and the start of its HTML.
public struct ReviewElement: Sendable, Equatable {
    public let path: String
    public let html: String
    public init(path: String, html: String) throws(GitError)
}

public struct ReviewComment {
    // existing: number, anchor, diffLines, text, reply
    public let quote: String?
    public let side: LineRange.Side?
    public let page: String?
    public let element: ReviewElement?
    public let screenshot: String?
}

let comment = try ReviewComment(
    number: 3, anchor: anchor, diffLines: [], text: "Make this friendlier", reply: nil,
    quote: "Care for every paw, at every age", side: .new, page: "/", element: try ReviewElement(path: "main > h1", html: "<h1>Care for every paw…"),
    screenshot: "/Users/me/Library/Application Support/Heres/screenshots/1C0F….png"
)
```

The new initializer parameters default to nil, so today's call sites stay as they are.

The limits are public constants on `ReviewComment` (`maxQuote` 1,000, `maxElementField` 500, `maxScreenshotPath` 1,024), for the page's checks and the tests.

### Agent output

- **The full form** prints every present key.
- **The compact form** is used when the review doesn't fit the size limit, and when quoted lines are off. It leaves out `diffLines` and `element.html`, and keeps `element.path`. The hook's three forms keep their order: full, compact, pointer.
- **`rendered.md`**, at most `AgentCosts.skillReference` bytes, says:
  - `quote`: the text as the user read it, whitespace runs as one space. A quote ending in "…" was cut. Find the passage by its words, which Markdown formatting or HTML tags may separate in the file.
  - `side`: `new` is the version after the change; `old` is the version before it, the text a change removed, or the Before page.
  - `page`: the website address, and `file` the HTML file that serves it. `lines` on a page comment are the lines of the element's tag, when Heres found them.
  - `element`: `path`, a CSS selector, and `html`, the start of the element's HTML. `html` is absent in the compact form.
  - "Undo this change." asks to restore what the version had before, at the quote. "Keep this change." asks to leave it as it is.
  - `screenshot`: read it before fixing the comment. It's a PNG of what the user saw. In Claude Code, reading it may ask the user for permission, since it sits in Heres' folder.
- **`SKILL.md`'s reviews row** points to `reviews.md`, and to `rendered.md` for comments with a quote or a page.
- **`read_reviews`' description** adds `quote`, `side`, `page`, `element` and `screenshot` in one clause each. **The reviews instructions** add: "find rendered comments by `quote`'s text, and read each `screenshot`." Both stay within `AgentCosts.mcpToolGroup` and `AgentCosts.mcpInstructions`.

## Verification

- `swift test`:
  - **ReviewTests:**
    - each new key's bounds: 1 and 1,000 for a quote, 500 for an element's fields, 1,024 for a screenshot;
    - a blank quote refused;
    - `side` missing with a quote, and present on a comment without a quote, element or page;
    - `side` differing from `lines.side`;
    - an element without `page`;
    - a page that doesn't start with `/`;
    - a relative screenshot path, and one not ending in `.png`;
    - `lines` without `diffLines` accepted only with `page`;
    - unknown keys in `element`;
    - round trips of each shape;
    - a comment without the new keys encoding exactly as today.
  - **BridgeRequestTests:** `setReview` with rendered comments decodes them; a bad `element.path` names `review.comments[0].element.path`.
  - **SelectionSnapshotTests:** a state file with a page comment and a prose comment round-trips.
  - **ReviewOutputTests:** the full form prints the keys; the compact form drops `diffLines` and `element.html` and keeps the rest.
  - **HookTests:** ten comments at every limit deliver in the compact form within `AgentCosts.hookLimit`, or as the pointer when that doesn't fit.
  - **SkillTests and MCPToolsTests:** the caps, including `rendered.md`.
- Review `rendered.md` against the fields above: every key named, no other.

## Left for later

- The page creating these fields: steps 3, 4, 5 and 7. `reviewParams` already passes any field besides `key`, so the page needs no change here.
- The screenshots themselves: step 2.
