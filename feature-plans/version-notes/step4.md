# Step 4 — The Version notes switch and `keep_notes`

## Goal

Version notes joins the Agent region: off in Engineering mode, on in Product mode, with its Settings row and cost line. While a repository's mode has it on, Heres' MCP server lists `keep_notes`, which keeps a set as `heres notes --keep` does. The switch's instruction comes in step 5.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/Modes.swift` | `versionNotes` in the catalog, after `plainReplies`, a Product-only switch; the `modes` reply's `costs` gain `versionNotesInstruction` and `keepNotesTool` |
| `Sources/GitCore/AgentSettings.swift` | `AgentCosts.versionNotesInstruction = 700` and `AgentCosts.keepNotesTool = 2_000` |
| `Sources/heres-cli/AgentInstructions.swift` | A repository's resolved tools, made reachable for the MCP server; the unreadable modes file's message names Version notes |
| `Sources/heres-cli/MCPTools.swift` | `keep_notes`, in the places group |
| `Sources/heres-cli/MCPServer.swift` | At `initialize`, resolves the repository's tools for every client; lists `keep_notes` only with Version notes on |
| `web/js/modes-model.js` | The switch's name, description and cost line, and the two costs checked in the reply |
| `web/test/fixtures/modes.json` | Regenerated |
| `Tests/GitCoreTests/ModesTests.swift` | The catalog and the costs |
| `Tests/CLITests/MCPToolsTests.swift` | `keep_notes`' cap, decoding, result and failures; the places group's cap without it |
| `Tests/CLITests/MCPServerTests.swift` | Its listing by mode, client and setting |
| `Tests/CLITests/AgentInstructionsTests.swift` | The message |
| `web/test/modes-model.test.js` | The row and the cost line |
| `plugin/skills/heres/mcp.md` | `keep_notes` |
| `docs/mcp.md`, `docs/settings.md` | The tool; the switch |
| `CLAUDE.md` | The CLI's Architecture line: `keep_notes`, listed by the repository's mode |

## Change surface

### Catalog and costs

- `Tool(id: "versionNotes", region: .agent)` follows `plainReplies`. It joins `productOnlySwitches`, so it's on in Product mode and off in Engineering mode.
- **`modes.json`'s format is unchanged.** A stored `versionNotes` value is read by this version, and kept and ignored by older ones.
- **The `modes` reply's `costs`** gain `versionNotesInstruction: 700` and `keepNotesTool: 2000`.
- **`AgentInstructions.swift`'s message** for an unreadable modes file becomes "…; Task commits, Plain replies and Version notes are off until it's fixed."

### Settings

| | Text |
|---|---|
| Name | Version notes |
| Description | Asks agents to keep screenshots, examples and check results with each version, when a task changes what software shows or does beyond what Heres shows itself. |
| Cost line | Costs up to about 175 tokens at the start of each agent session in a repository in this mode, and up to about 500 for the keep_notes tool in MCP clients. Applies to new sessions. |

The cost line computes both counts from the costs, as Task commits' does: 700 ÷ 4 and 2,000 ÷ 4. The instruction it counts arrives in step 5.

### `keep_notes`

- **Name:** `keep_notes`. **Title:** "Keep notes with a version in Heres". **Group:** places.
- **Annotations:** `readOnlyHint` false, `destructiveHint` false, `idempotentHint` false, `openWorldHint` false.
- **Arguments:** `repo`, `title` and `notes`, as `show_notes` takes them, without `background`. Each note's properties:

  | Property | Schema and description |
  |---|---|
  | `commit` | required string: a revision, such as HEAD, that every note names |
  | `file`, `lines`, `side` | as `show_notes`' place properties |
  | `text` | required string, in the Markdown subset |
  | `image` | string: the absolute path of a PNG or JPEG of up to 10 MiB |

- **Its description says:**
  - it keeps notes with a commit, which Heres shows with that version for a user who can't run the software;
  - what to keep: a screenshot of each changed screen or email, an example such as a request and its response or a short conversation, and check results;
  - to call it after committing the task, as the session's instructions ask;
  - that every note is on the same commit;
  - the text: a few plain sentences in the Markdown subset, as `show_notes` lists it;
  - the limits: 100 notes, 2,000 characters each, and 20 images;
  - that Heres keeps every set and never changes what its window shows.

  The whole definition, as `tools/list` encodes it, stays within `AgentCosts.keepNotesTool`.
- **A call:**
  1. rejects unknown keys;
  2. decodes `title` and `notes` with `CLI.decodeNotes(_:keep: true)`;
  3. reads the images with `CLI.readImages(_:currentDirectory: nil)`, so a relative path is refused;
  4. opens the repository as `show_notes` does;
  5. returns `CLI.keepNotes`' line, such as "Kept 3 notes with a1b2c3d."

  `KeepFailure.input` and decoding mistakes are tool errors with the message, as `show_notes`' input mistakes are. `.other` is a tool error with its message. Prune warnings go to the server's log.

### Listing

- At `initialize`, the server resolves its default folder's repository tools once, for every client. A folder outside a repository, a git error or an unreadable modes file means no tools, logged as today.
- `keep_notes` is removed from the tools unless the places group is listed and those tools have `versionNotes` on. The removal works as the wait tools' removal does.
- Task commits' instruction keeps its rule: left out for Claude Code, and taken from the same resolved tools.
- The places group's size cap (`AgentCosts.mcpToolGroup`) is measured without `keep_notes`. `keep_notes` is measured against `AgentCosts.keepNotesTool`.

## Verification

- `swift test --filter ModesTests`: `versionNotes`' place in the catalog, off in Engineering's defaults and on in Product's, and the reply's two new costs.
- `swift test --filter MCPToolsTests`:
  - the definition within its cap, and the places group within its cap without it;
  - unknown keys, a relative `image`, `uncommitted`, and two commits refused with their messages;
  - a call on a temporary repository and state file keeps a set with an image and returns the line;
  - a folder with a history is a tool error.
- `swift test --filter MCPServerTests`:
  - `tools/list` with `keep_notes` for a Product-mode repository, both for `claude-code` and for another client;
  - without it in Engineering mode, with place tools off, outside a repository, and with an unreadable modes file, which is logged;
  - Task commits' instruction unchanged by client and mode.
- `swift test --filter AgentInstructionsTests`: the message.
- `swift run make-fixtures`: only `modes.json` changes.
- `node --test web/test/modes-model.test.js`: the row's name and description, the cost line from the costs, and a reply missing either cost rejected.
- **Mock-mode review** of `settings.html?mock`: the Version notes row under Plain replies, on in Product and off in Engineering, with its cost line, and Reset to Defaults.
- `swift test` and `node --test 'web/test/**/*.test.js'`.

## Left to later steps

- The session instruction from the hook and the MCP server, and the skill's `version-notes.md`: step 5.
