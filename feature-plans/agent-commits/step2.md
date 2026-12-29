# Step 2: Review instructions

## Goal

Every review an agent reads carries `instructions` from the review sentences of the tools on in its repository's mode. In a Product repository, that asks for replies in plain words, and a commit once every comment has its reply. A repository in Engineering mode gets today's output, byte for byte. `heres review`, the prompt hook and the MCP review tools read `modes.json` for it, and never write it.

## Files affected

| File | Change |
|---|---|
| `Sources/heres-cli/AgentInstructions.swift` | New: the review sentences, `readModes`, `reviewInstructions` |
| `Sources/heres-cli/ReviewOutput.swift` | `instructions` in `reviewsJSON` and `printReviews` |
| `Sources/heres-cli/CLI.swift` | `heres review` and its wait pass the instructions and report an unreadable modes file; the hook case reports `modesFailure`; `heres review`'s help |
| `Sources/heres-cli/Hook.swift` | A delivered review's instructions; `HookResult.modesFailure` |
| `Sources/heres-cli/MCPTools.swift` | `read_reviews`, `wait_for_review` and `take_send` pass the instructions and log an unreadable modes file |
| `Tests/CLITests/AgentInstructionsTests.swift` | New: the sentences' caps, `reviewInstructions`, `readModes` |
| `Tests/CLITests/ReviewOutputTests.swift` | The field in the JSON and within the limit |
| `Tests/CLITests/HookTests.swift` | A Send Review by mode; an unreadable modes file |
| `Tests/CLITests/MCPToolsTests.swift` | The three tools by mode; an unreadable modes file |
| `Tests/CLITests/WaitTests.swift` | `StateFolder.writeModes` |
| `docs/settings.md` | The two tools' review instructions; the CLI reads `modes.json` |
| `docs/cli.md` | `instructions` in `heres review`'s output |
| `docs/mcp.md` | The tools' output follows the repository's mode too |
| `docs/claude-code.md` | A delivered review carries its instructions |
| `plugin/skills/heres/reviews.md` | The `instructions` field |

## Change surface

### The review sentences

| Tool | Sentence | Characters |
|---|---|---|
| `plainReplies` | The user asks for replies in plain words, without code, file names or git terms. | 80 |
| `taskCommits` | The user asks you to commit once every comment has its reply. | 61 |

- Each is at most `AgentCosts.reviewSentence`, 100 characters, or 25 tokens.
- With both tools on, `instructions` is the Plain replies sentence, a space, then the Task commits sentence: 142 characters.
- "Don't commit the work under review unless the user asks" stays in the skill and the MCP server's instructions. With Task commits on, the review's own sentence is that ask.

### `AgentInstructions.swift`

```swift
/// The modes file beside the state file, none chosen when it's missing; throws naming the key and the file when it's invalid.
static func readModes(besides stateFile: URL) throws(CLIError) -> ModeSettings

/// A review's instructions for the tools on: Plain replies' sentence, then Task commits', joined by a space; nil when neither is on.
static func reviewInstructions(_ tools: ResolvedTools) -> String?

/// The review instructions of the repository with `commonDir`, none for nil; an unreadable modes file gives none and goes to `report`.
static func reviewInstructions(commonDir: String?, besides stateFile: URL, report: (CLIError) -> Void) -> String?

let instructions = CLI.reviewInstructions(commonDir: commonDir, besides: environment.stateFile, report: { environment.log($0.message) })
```

- **The failure `report` receives:** the file's error, then "; Task commits and Plain replies are off until it's fixed".
- **Nil `commonDir`:** nothing is read. This is a `take_send` window without a common dir.

### The reviews JSON

With instructions, as compact JSON with sorted keys:

```json
{"instructions":"The user asks for replies in plain words, without code, file names or git terms. The user asks you to commit once every comment has its reply.","reviews":[...],"version":1}
```

- The field is left out when the instructions are nil or the list of reviews is empty, so output without it is today's.
- `version` stays 1: the field is optional, and readers ignore keys they don't know.
- **The limit.** The field counts toward it. Quoted lines are dropped first, as today, and the field is never dropped.

```swift
static func reviewsJSON(_ entries: [ReviewEntry], instructions: String? = nil, quotingLines: Bool = true) throws(CLIError) -> String
static func reviewsJSON(_ entries: [ReviewEntry], instructions: String?, within limit: Int, quotingLines: Bool) throws(CLIError) -> String
static func printReviews(
    _ entries: [ReviewEntry], instructions: String?, within limit: Int = AgentSettings.defaults.sizeLimit, quotingLines: Bool = true,
    to output: inout some TextOutputStream) throws(CLIError)
```

The budgeted forms take `instructions` without a default, so every route that hands a review to an agent passes it.

### The routes

| Route | Common dir | Modes read | An unreadable modes file |
|---|---|---|---|
| `heres review`, `--all` | `reviewCommonDir` of the current folder | When printing | `heres: <failure>` on stderr; the reviews still print; exit 0 |
| `heres review --wait` | Same | After the review arrives | Same |
| The prompt hook's Send Review | The session's, as it routes Sends | Only when it delivers a review | `HookResult.modesFailure`, which `heres hook` prints on stderr; the review is still delivered |
| `read_reviews`, `wait_for_review` | The tool's `repo`, or the default folder | When returning, after a wait | `environment.log`; the reviews are still returned |
| `take_send` of a Send Review | The window's `commonDir` | When returning | Same |

- The prompt hook's introduction is unchanged: it already names `heres review`'s format. Its pointer to `heres review`, for a review too long for the prompt, carries no instructions: `heres review` prints them.
- A selection Send and every other hook event read no modes file.

### `HookResult`

```swift
struct HookResult: Equatable {
    let output: String?
    let recordingFailure: CLIError?
    /// The modes file's failure, when a review was delivered without its instructions.
    var modesFailure: CLIError? = nil
}
```

`heres hook` prints each failure on stderr. It exits 1 when there's no output and either failure is present, and 0 otherwise.

### Help and docs

- **`heres review`'s help** adds: "When the repository's mode turns on Task commits or Plain replies, instructions says what the user asks of the replies and commits." Its lines stay within the help's width.
- **`docs/settings.md`, Modes:**
  - a bullet for Task commits and Plain replies and what each review then asks;
  - the sentence "the `heres` command doesn't read it" becomes: `heres review`, the prompt hook and the MCP review tools read it for these two tools, and an unreadable file turns them off, with the failure reported.
- **`docs/cli.md`:** the `heres review` output bullet names `instructions`.
- **`docs/mcp.md`:** "Their output is the CLI's, within the same settings" adds "and the repository's mode".
- **`docs/claude-code.md`:** the hook's delivery paragraph says a review arrives with the instructions its repository's mode turns on.
- **The skill's `reviews.md`:**
  - "What a review holds" names `instructions`: what the user asks of the replies and commits, to follow.
  - The file stays within its cap of 4,000 bytes (it has 3,947), by tightening that section's wording.
- **The MCP review tools' descriptions don't change.** Like `version`, the top-level field isn't listed, and its text says what it asks.

## Verification

- **`swift test --filter AgentInstructionsTests`:**
  - each sentence within `AgentCosts.reviewSentence`;
  - `reviewInstructions` with both tools, each alone, and neither;
  - for a commonDir: Product's defaults give both, Engineering's give nil, and a nil commonDir gives nil without reading;
  - a missing file gives nil without a report;
  - a file with `"version": 2` gives nil, and reports once with the suffix above;
  - `readModes` naming the key and the file of an invalid one.
- **`swift test --filter ReviewOutputTests`:**
  - the field first under sorted keys;
  - no field for nil or for no reviews;
  - a review that fits the limit with quoted lines without the field, but not with it, drops its quoted lines;
  - a review over the limit without quoted lines keeps the field.
- **`swift test --filter HookTests`:**
  - a Send Review of a repository in Product mode, where the state folder's `modes.json` sets `defaultMode` to Product: its context is the introduction and the JSON with both sentences;
  - the same with Engineering as the default: the context is today's;
  - with an unreadable modes file: the review is delivered without the field, and `modesFailure` is set;
  - a selection Send and a `Stop` beside an unreadable modes file: no `modesFailure`.
- **`swift test --filter MCPReviewToolsTests` and `swift test --filter MCPTakeSendTests`:**
  - `read_reviews` and `wait_for_review` with Product as the default: the field with both sentences;
  - the same with Engineering: none;
  - `take_send` of a Send Review from a Product repository's window: the field;
  - from a window without a common dir: none;
  - an unreadable modes file: the reviews without the field, and the failure in the log, captured through `MCPEnvironment.log`.
- **`swift test --filter SkillTests`:** `reviews.md` within its cap.
- **`swift test`.** `heres review`'s dispatch in `CLI.swift` composes the functions tested above. Step 3's run exercises it end to end.
