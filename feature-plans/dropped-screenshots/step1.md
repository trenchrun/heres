# Step 1 — Pictures for agents

## Goal

A review comment can carry `picture`, a picture the user added with an optional marked area. GitCore checks it, every agent-facing review output prints it, `read_screenshot` returns it, and the MCP texts, the skill and the docs tell agents to look at it.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/Review.swift` | `ReviewPicture` and `PictureRect`; `picture` on `ReviewComment`, with its rules, its keys and its coded form |
| `Sources/heres-cli/MCPScreenshot.swift` | `screenshotJPEG` reads a comment's picture when asked |
| `Sources/heres-cli/MCPTools.swift` | `read_reviews`' description, `read_screenshot`'s description, schema and call, and the reviews part of the instructions |
| `plugin/skills/heres/rendered.md` | `picture`, and reading it |
| `plugin/skills/heres/SKILL.md` | The reviews row points to `rendered.md` for comments with a picture |
| `Tests/GitCoreTests/ReviewTests.swift` | The field's rules, refusals and round trips |
| `Tests/CLITests/MCPScreenshotTests.swift` | Reading a picture, and its refusals |
| `Tests/CLITests/MCPToolsTests.swift` | `read_screenshot`'s arguments; the reviews group's instructions name `picture` |
| `Tests/CLITests/ReviewOutputTests.swift` | `picture` in the full and the compact form |
| `Tests/CLITests/HookTests.swift` | A review with pictures within the hook's budget |
| `docs/cli.md` | `picture` among the review's fields |
| `docs/mcp.md` | `picture`, and `read_screenshot`'s `picture` |
| `docs/claude-code.md` | Reading a picture may ask for permission, as a screenshot does |
| `CLAUDE.md` | Architecture's heres-cli line: `read_screenshot` returns a comment's screenshot or picture |

## Change surface

### The model (`Review.swift`)

```swift
/// A picture the user added to a comment: a PNG in Heres' screenshots folder, outlined where they marked it, and the marked area.
public struct ReviewPicture: Sendable, Equatable {
    /// The most pixels of a picture's sides, and of a mark's right and bottom edges.
    public static let maxSide = AgentCosts.screenshotWidth
    public let path: String
    public let rect: PictureRect?
    public init(path: String, rect: PictureRect?) throws(GitError)
}

/// An area of a picture, in its pixels.
public struct PictureRect: Sendable, Equatable {
    public let x: Int, y: Int, width: Int, height: Int
    public init(x: Int, y: Int, width: Int, height: Int) throws(GitError)
}
```

- `ReviewComment` gains `public let picture: ReviewPicture?` and an `init` parameter `picture: ReviewPicture? = nil`. No rule ties it to the other fields: any comment can have one.
- **Rules,** each an `invalidRequest` naming the field as the coded form does (`picture.path`, `picture.rect.x`):
  - `path`: absolute, ending in `.png`, at most `ReviewComment.maxScreenshotPath` characters, with the messages `screenshot` uses. The check is shared with `screenshot`, under the field's name.
  - `rect`: whole numbers; `x` and `y` from 0; `width` and `height` from 1; `x + width` and `y + height` at most `maxSide`.
- **Coded form:** `"picture": {"path": "…", "rect": {"x": 40, "y": 610, "width": 300, "height": 80}}`, `rect` absent without a mark. It comes after `screenshot`. Unknown keys in `picture` and `rect` are refused, as in `element`.

Example call site:

```swift
let picture = try ReviewPicture(path: shot.path, rect: PictureRect(x: 40, y: 610, width: 300, height: 80))
```

### Agent outputs

- `heres review`, the hook and the MCP review tools print `picture` through the coded form. The compact form keeps it whole: it is short and the comment's meaning depends on it.
- `ReviewOutput.swift` doesn't change.

### `read_screenshot`

```swift
static func screenshotJPEG(review id: UUID, comment number: Int, picture: Bool = false, stateFile: URL, isAppRunning: Bool) throws(CLIError) -> Data
```

- With `picture`, it reads `comment.picture.path` through the same folder check: a `<UUID>.png` directly in the screenshots folder, opened without following links. It encodes the JPEG within `AgentCosts.mcpScreenshotBytes` as for a screenshot.
- Its messages name the image read: "Comment 3 has no picture.", "Comment 3's picture is gone: Heres deletes pictures when their review or window closes.", "Comment 3's picture isn't in Heres' screenshots folder, so it isn't read."
- **The tool:**
  - The schema gains `picture`: `boolean("true returns the picture the user added instead of the screenshot.")`, not required.
  - The unknown-key message reads "which takes review, comment and picture".
  - The result's text is "Comment 3's picture:" before the image.
  - The description: "Returns what the user saw when they wrote a review comment: its screenshot, or with picture, the picture they added, as a JPEG image. Call it for each comment with a screenshot or a picture when you can't read its file, before fixing that comment."

### The MCP texts

- **`read_reviews`' description,** after `screenshot`: "picture, a picture the user added, such as a phone screenshot, with path, a PNG, and rect, the area they marked in its pixels, outlined in red on it: look at it as at screenshot;"
- **The instructions' reviews part:** "look at each `screenshot` and `picture`: read the file, or call `read_screenshot`." The instructions with every group on stay within `AgentCosts.mcpInstructions`. They are at 1,977 UTF-16 code units, and this adds 16. If they don't fit, the existing reviews sentence gets shorter, not the cap.
- The reviews group stays within `AgentCosts.mcpToolGroup`.

### The skill

- **`rendered.md`:**
  - The opening paragraph gains a sentence: any comment, not only rendered ones, may carry `picture`.
  - The field list gains: "`picture`: a picture the user added, such as a screenshot from their phone or the Simulator: `path`, a PNG in Heres' screenshots folder, and `rect`, the area they marked, `{x, y, width, height}` in its pixels, outlined in red on the picture. Absent without a mark."
  - Acting on it gains: "Read `picture` as you read `screenshot`: it often shows what Heres can't, such as an app's screen. The outlined area is what the comment is about."
  - The file stays under `AgentCosts.skillReference` (3,032 bytes now).
- **`SKILL.md`:** the review row's "`rendered.md` for comments with a `quote` or a `page`" gains "or a `picture`". The file stays under `AgentCosts.skillCore` (3,907 bytes now).

### Docs

- `docs/cli.md`, the `heres review` paragraph: "Any comment may also carry `picture`, a picture you added: `path`, a PNG in the screenshots folder, outlined in red where you marked an area, and `rect`, that area in its pixels."
- `docs/mcp.md`:
  - the `read_screenshot` row: "Returns a review comment's screenshot, or the picture the user added, as a JPEG image."
  - the fields paragraph names `picture` on any comment, and `read_screenshot` with `picture`.
- `docs/claude-code.md`: the screenshots paragraph adds that a comment's `picture` is in the same folder, so reading it asks the same way.

## Verification

Tests first (`tdd` skill), then `swift test`.

- **`ReviewTests`:**
  - a picture with and without a mark round-trips through the coded form, after `screenshot`;
  - each refusal names its field: a relative path, no `.png`, a path too long, a negative `x`, a zero `width`, a mark past 1,200 on either axis, a fractional number, an unknown key in `picture` and in `rect`;
  - a picture on a file comment, on a line comment and beside a `screenshot`.
- **`ReviewOutputTests`:** `picture` printed in the full form and kept in the compact form.
- **`HookTests`:** the budget test's largest comments carry a picture with a mark, and the hook's context stays within `AgentCosts.hookLimit`.
- **`MCPScreenshotTests`:**
  - `picture: true` returns the picture's JPEG, and without it the screenshot;
  - a comment without a picture;
  - a picture outside the folder, behind a link, or gone, each with its message.
- **`MCPToolsTests`:**
  - `read_screenshot` takes `picture`, refuses a non-boolean, and names it in the unknown-key message;
  - the reviews group's instructions contain `` `picture` ``;
  - the existing caps on the instructions and the group hold.
- **`SkillTests`:** the existing caps hold for `rendered.md` and `SKILL.md`.
