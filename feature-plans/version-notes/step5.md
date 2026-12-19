# Step 5 — The session instruction

## Goal

With Version notes on, every new agent session in the repository is asked to keep screenshots, examples and check results with a task's commit. Claude Code gets the instruction from the hook. Other MCP clients get it from the server's instructions. The skill teaches `heres notes --keep`, and the docs describe the finished feature.

## Files affected

| File | Change |
|---|---|
| `Sources/heres-cli/AgentInstructions.swift` | Version notes' instruction; the session instructions of a repository's tools, Task commits' first |
| `Sources/heres-cli/MCPTools.swift` | `mcpInstructions` takes the session instructions instead of `taskCommits` |
| `Sources/heres-cli/MCPServer.swift` | Passes the session instructions for clients other than Claude Code |
| `Tests/CLITests/AgentInstructionsTests.swift` | The text's cap; the order and joining |
| `Tests/CLITests/HookTests.swift` | `SessionStart` with each instruction, both, and neither |
| `Tests/CLITests/MCPServerTests.swift` | The instructions by client and mode, and their total size |
| `Tests/GitCoreTests/SkillTests.swift` | `version-notes.md` in the references' list |
| `plugin/skills/heres/version-notes.md` | New reference |
| `plugin/skills/heres/SKILL.md` | The table row; the exception to "never post notes unprompted" |
| `docs/claude-code.md`, `docs/mcp.md` | The instruction, from the hook and in the server's instructions |
| `README.md` | Version notes in Product mode |
| `docs/modes-roadmap.md` | Software that isn't a website |
| `CLAUDE.md` | The `heres hook` command line |

## Change surface

### The instruction

`CLI.versionNotesSessionInstruction` is this text, a decision of the plan (581 characters, capped by `AgentCosts.versionNotesInstruction`):

> The user reviews each version in Heres, which shows changed files, documents, images and static web pages but can't run the software. When a task changes what an app's screens, an email, a bot's messages or a server's responses show or do, keep notes with the task's commit once it's made, with Heres' keep_notes tool or `heres notes --keep` as the heres skill's version-notes.md says: a screenshot of each changed screen or email, an example such as a request and its response or a short conversation, and the results of checks you ran, each with a sentence or two in plain words.

```swift
extension CLI {
    /// The session instructions of the tools on: Task commits', then Version notes'.
    static func sessionInstructions(_ tools: ResolvedTools) -> [String]
}
```

- **`sessionInstruction(commonDir:besides:report:)`** keeps its signature. It returns `sessionInstructions` joined by a blank line, or nil when there are none.
  - The hook's `SessionStart` takes it unchanged: it adds the instructions for `startup`, `clear` and `compact`, and nothing for `resume` and `fork`.
  - An unreadable modes file is reported as step 4 words it, and gives no instruction.
- **`mcpInstructions(groups:links:sessionInstructions:waits:)`.** `sessionInstructions: [String] = []` replaces `taskCommits: Bool`. Each instruction is its own line after the opening sentence, in order.
- **The MCP server** passes `sessionInstructions` of the tools step 4 resolves for clients other than `claude-code`, and none for Claude Code.

### The skill

- **`version-notes.md`,** within `AgentCosts.skillReference`. It's for agents, so it may use code terms. It covers:
  - **When:** the session's instructions ask for kept notes. It's after committing a task that changes what an app's screens, an email, a bot's messages or a server's responses show or do. Not for web pages of a static site, documents or images, which Heres shows itself.
  - **The command:** `heres notes --keep`, with a quoted heredoc. The example has three notes on `HEAD`:
    - a screenshot with a sentence;
    - an example on a file and lines, as a fenced code block;
    - a checks note.
  - **Fields:** those of `notes.md` for a note on a commit, plus `image`.
    - Every note is on the same commit.
    - `uncommitted`, `base` and `mergeBase` are refused.
    - `image` is a path from the current directory, or absolute.
  - **Images:**
    - PNG or JPEG, up to 10 MiB, at most 20 per set;
    - the iOS Simulator: `xcrun simctl io booted screenshot <file>.png`;
    - an Android emulator: `adb exec-out screencap -p > <file>.png`;
    - an HTML email: `qlmanage -t -s 1200 -o <folder> <email>.html`, which writes `<email>.html.png`.
  - **Writing:**
    - plain words for someone who doesn't program;
    - one point per note;
    - examples as fenced code blocks;
    - checks as their results in a sentence.
  - **What Heres does:** it keeps every set beside the version, and never changes what the window shows. Over MCP, `keep_notes` does the same with absolute image paths.
  - **Errors:** exit 2 names the place to fix, such as `notes[1].image`. Exit 1 covers a revision naming no commit, a folder without git, and a set that couldn't be written.
- **`SKILL.md`,** within `AgentCosts.skillCore`:
  - the Commands table gains the row "The session asks you to keep notes with a version | `heres notes --keep` | `version-notes.md`";
  - "Never open Heres or post notes unprompted" gains ", except notes kept with a version when the session asks for them".

  Wording elsewhere in the file is tightened if the cap needs it. The description is unchanged, since the instruction names the file.

### Docs

- **`docs/claude-code.md` and `docs/mcp.md`:** what Version notes asks at session start, where it loads, and that it applies to new sessions.
- **README:** in Product mode, agents keep screenshots, examples and check results with each version, and Heres shows them on the version's card.
- **`docs/modes-roadmap.md`,** in Software that isn't a website:
  - the How it looks row: screenshots the agent keeps with a version, such as with `xcrun simctl io booted screenshot`; HTML emails as PNGs the agent renders with `qlmanage`;
  - the bullet on notes: kept with their commit in Heres' Application Support folder, until the mailbox relay carries them.
- **`CLAUDE.md`'s `heres hook` line:** "adds Task commits' and Version notes' instructions when the repository's mode turns them on".

## Verification

- `swift test --filter AgentInstructionsTests`:
  - the text within its cap;
  - `sessionInstructions` for neither, each, and both in order;
  - `sessionInstruction`'s blank-line join.
- `swift test --filter HookTests`:
  - `SessionStart` in a Product-mode repository gives both instructions;
  - with only Version notes on, it gives its instruction;
  - in Engineering mode it gives no output;
  - on `resume` it gives no output;
  - an unreadable modes file is reported with exit 1.
- `swift test --filter MCPServerTests`:
  - other clients get both instructions in order in Product mode, and none in Engineering mode;
  - `claude-code` gets none;
  - the instructions with every group and both instructions stay under 4,096 characters.
- `swift test --filter SkillTests`: `version-notes.md` and `SKILL.md` within their caps.
- `scripts/build.sh debug`: the plugin bundles the new reference.
- `swift test` and `node --test 'web/test/**/*.test.js'`.
- **Launch, asked first** (`--launch` approves it). Use a scratch repository holding a small server whose renewal email is an HTML template:
  1. In Product mode, start a Claude Code session there with `claude --plugin-dir build/Heres.app/Contents/Resources/plugin`.
  2. Ask it to make the email's subject friendlier. It should commit, render the email with `qlmanage` and keep a set with the PNG. Heres shows the marker and the card.
  3. Repeat in Engineering mode. The session should keep no notes.
  4. Afterwards, set the repository back to the default mode, and delete its folder under `version-notes/`.
