# Step 3: The session instruction

## Goal

In a repository whose mode has Task commits on, every new agent session learns that the user wants a commit after each task, with a plain subject and a body about what changed for the project's users. It also learns that the user wants nothing pushed unasked, and new branches and worktrees named plainly.

- **Claude Code** gets this from `heres hook` on `SessionStart`.
- **Other MCP clients** get it from the MCP server's instructions.
- **Engineering mode** adds nothing.

CLAUDE.md's hook rule and the docs say so.

## Files affected

| File | Change |
|---|---|
| `Sources/heres-cli/AgentInstructions.swift` | The session instruction and `sessionInstruction(commonDir:besides:report:)` |
| `Sources/heres-cli/Hook.swift` | `SessionStart`'s output |
| `Sources/heres-cli/MCPServer.swift` | `initialize` adds the instruction for clients other than Claude Code |
| `Sources/heres-cli/MCPTools.swift` | `mcpInstructions`' `taskCommits` |
| `Sources/heres-cli/CLI.swift` | `heres hook`'s help |
| `Tests/CLITests/AgentInstructionsTests.swift` | The instruction's cap and lookup |
| `Tests/CLITests/HookTests.swift` | `SessionStart` by source, mode and settings; an unreadable modes file |
| `Tests/CLITests/MCPServerTests.swift` | `initialize` by client and mode; an unreadable modes file |
| `Tests/CLITests/MCPToolsTests.swift` | The instruction's place in the instructions, and their cap with it |
| `docs/settings.md` | Task commits' session instruction |
| `docs/claude-code.md` | The hook on `SessionStart` |
| `docs/mcp.md` | The instruction in the server's instructions for other clients |
| `README.md` | Product mode asks agents to commit each task plainly |
| `CLAUDE.md` | The hook rule, the `heres hook` command, the CLI's Architecture line |

## Change surface

### The session instruction

> The user reviews this repository in Heres, their Git client, one version per task, so they want a commit after each task without being asked. Its subject, under 60 characters, says in plain words what changed, as the project's users would see it; its body says in one to three sentences what changed for those users, without code terms, then your usual trailers follow. They want nothing pushed unless they ask. New branches and worktrees get names of a few plain words, such as new-pricing-page.

- **Size:** 496 characters, about 124 tokens. It's at most `AgentCosts.sessionInstruction`, 600 characters or 150 tokens.
- **Wording:** facts about what the user wants, not imperatives, as Claude Code's documentation advises for hook context. It doesn't name the mode, so it stays true in Engineering mode with Task commits turned on.

```swift
/// Task commits' session instruction, when the repository with `commonDir` has it on; an unreadable modes file gives none and goes to `report`.
static func sessionInstruction(commonDir: String?, besides stateFile: URL, report: (CLIError) -> Void) -> String?
```

`report` gets the same failure as step 2's `reviewInstructions`.

### `heres hook` on `SessionStart`

1. The event is `SessionStart` with `source` `startup`, `clear` or `compact`. For `resume`, `fork` or any other source, the hook prints nothing and reads no modes file.
2. The hook records the status first, as for every event.
3. The common dir is the record's. Without a record, as with Agent status off, it's `repo(cwd)`'s. Outside a work tree, the hook prints nothing.
4. With Task commits on in that repository's mode, the output is the instruction. It needs neither Heres running, the Prompt hook nor Agent status:

```json
{"hookSpecificOutput":{"additionalContext":"The user reviews this repository in Heres, …","hookEventName":"SessionStart"}}
```

- **An unreadable modes file** sets `HookResult.modesFailure` with no output, so `heres hook` exits 1. Claude Code shows that as a non-blocking hook error. The status is still recorded.
- **A git failure** of the lookup fails the hook, as the prompt's lookup does.

### The MCP server's `initialize`

- **Claude Code.** When `params.clientInfo.name` is `claude-code`, the instructions are as today, and the server looks up no repository. Claude Code gets the instruction from the hook.
- **Other clients.** For another name, or without `clientInfo`, the server looks up its default folder's common dir with `CLI.commonDir(of:)`, then `sessionInstruction` for it.
  - Outside a work tree, or when the lookup fails, the server adds no instruction. A failure is logged.
  - An unreadable modes file is logged, and the server adds no instruction.
- The instruction holds for the server's life. A mode changed later applies to the next session.

```swift
/// The instructions for the groups listed, with links unprompted or only on request, and Task commits' instruction after the opening sentence.
static func mcpInstructions(groups: Set<MCPToolGroup>, links: Bool, taskCommits: Bool = false) -> String
```

- **Order:** the opening sentence, the instruction, then the groups' parts, one per line.
- **Size.** `AgentCosts.mcpInstructions` stays the cap without the instruction. With it, the cap is `mcpInstructions + sessionInstruction`, 2,600 characters.

### Help and docs

- **`heres hook`'s help** adds: "On SessionStart, it adds Task commits' instruction when the session's repository's mode turns it on."
- **`docs/settings.md`:** the Task commits bullet adds the session instruction. Claude Code takes it from the hook, and other MCP clients from the server's instructions. It applies to new sessions.
- **`docs/claude-code.md`, Claude Code hooks:**
  - on `SessionStart` (start, `/clear` and compaction, not resume), the hook adds Task commits' instruction when the repository's mode turns it on, without Heres running;
  - a Claude Code session with only the MCP server added doesn't get it.
- **`docs/mcp.md`:** the server's instructions carry Task commits' instruction for clients other than Claude Code, from the folder it starts in.
- **`README.md`:** the Product mode bullet adds that agents commit each task with a summary in plain words.
- **`CLAUDE.md`:**
  - **The rule** becomes: "a hook adds nothing to a session except to deliver what the user sent, and, at session start, the instructions of the agent tools the repository's mode turns on". The user approved this change.
  - **The `heres hook` command** adds: on `SessionStart`, Task commits' instruction when the repository's mode turns it on.
  - **The `heres-cli` Architecture line:** "The reads, the waits and the hook follow the agent settings file" adds "and the repository's mode for the agent tools".

## Verification

- **`swift test --filter AgentInstructionsTests`:**
  - the instruction within `AgentCosts.sessionInstruction`;
  - `sessionInstruction` for Product's defaults (the text), for Engineering's (nil) and for a nil common dir (nil);
  - an unreadable file gives nil, with one report.
- **`swift test --filter HookTests`:**
  - `startup`, `clear` and `compact` in a repository in Product mode: exactly the output above;
  - `resume` and `fork`: no output;
  - Engineering as the default: no output;
  - with Agent status off: the output, from one lookup;
  - with Heres not running and the Prompt hook off: the output;
  - outside a work tree: no output;
  - an unreadable modes file: no output, `modesFailure` set, and the record written.
- **`swift test --filter MCPServerSettingsTests`.** The tests run on a repository built in a temporary folder as the default folder, with the state folder's `modes.json`:
  - `clientInfo.name` `cursor` with Product as the default: `mcpInstructions(groups: all, links: true, taskCommits: true)`;
  - `claude-code` with Product: as today;
  - no `clientInfo` with Product: with the instruction;
  - Engineering: as today;
  - a default folder outside a repository: as today;
  - an unreadable modes file: as today, with the failure logged.
- **`swift test --filter MCPInstructionsTests` and `swift test --filter MCPCapsTests`:**
  - the instruction right after the opening sentence;
  - without `taskCommits`, the instructions as today;
  - with every group on and the instruction, within 2,600 characters, for links on and off.
- **`swift test`**, then **`scripts/build.sh debug`**.
- **The `clientInfo` capture**, without the app:
  - Run `claude -p "Reply OK." --strict-mcp-config --mcp-config <file>` from a scratch folder. The config's one server runs `sh -c 'tee <log> | <checkout>/build/Heres.app/Contents/Helpers/heres mcp'`.
  - The logged `initialize` must name `claude-code`. If it names something else, change the constant and its tests to that name before going on.
- **Launch, asked first.** Both runs use a scratch repository in the scratchpad. Claude Code's hooks must run the build's `heres`: `hook.sh` runs `heres` from PATH, so put `build/Heres.app/Contents/Helpers` first in PATH. With the Heres plugin installed from the marketplace, PATH alone does this. Without it, also pass `--plugin-dir build/Heres.app/Contents/Resources/plugin`.
  1. Open `build/Heres.app` on the scratch repository and give it Product mode.
  2. Run `claude -p` with a small task there, such as adding a page title. The task ends in one new commit. Its subject is in plain words, under 60 characters. Its body is one to three sentences on what changed for users, followed by the `Co-Authored-By` trailer. Nothing is pushed. The timeline shows the version with that subject.
  3. **At the gate,** the user sends a review with one comment on that version. Then `claude -p "Address my review in Heres"`, run there, replies in plain words and commits once the comment has its reply. This exercises `heres review` end to end.
  4. Give the repository Engineering mode, and run item 2's task again. No instruction is added, and the agent commits only as it would today.

## Left to other steps

- The instructions in a cloud repository's CLAUDE.md, and Copy as message: `agents-outside-cli`.
- How replies come back from cloud sessions: `draft-status`.
