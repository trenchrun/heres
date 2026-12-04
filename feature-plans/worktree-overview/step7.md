# Step 7 — MCP `read_worktrees`

## Goal

`heres mcp` serves the worktree overview as the tool `read_worktrees`, in a tool group of its own that the setting `mcpWorktreeTools` switches, on by default. The Settings page shows the switch with its cost.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/AgentSettings.swift` | The key `mcpWorktreeTools`, default true |
| `Sources/GitCore/SettingsRequest.swift` | The key among the toggles and in the `settings` reply |
| `Sources/heres-cli/MCPTools.swift` | `MCPToolGroup.worktrees`, the tool, its call, and its part of the instructions |
| `web/js/settings-model.js` | The toggle and its row in the MCP server section |
| `web/test/fixtures/settings.json` | Regenerated |
| `skills/heres/mcp.md` | `heres worktrees [--all]` → `read_worktrees` in the table |
| `Tests/GitCoreTests/AgentSettingsTests.swift`, `Tests/GitCoreTests/SettingsRequestTests.swift` | The key's default, decoding and writing |
| `Tests/CLITests/MCPToolsTests.swift` | The call, the group's cap |
| `Tests/CLITests/MCPServerTests.swift` | Listed or not per switch, the instructions' part |
| `web/test/settings-model.test.js` | The row |
| `README.md` | The tool in the MCP tools table, the setting |
| `CLAUDE.md` | The `heres mcp` command line and the CLI's Architecture line name the worktree tool |

## Change surface

### Setting

- `AgentSettings.mcpWorktreeTools: Bool`, default `true`. A missing key means the default, and older files read unchanged. A non-boolean is an error naming the file and the key, as the other toggles are (`AgentSettings.swift:84`).
- `SettingsRequest` accepts it in `setSettings`, and the `settings` reply carries it (`SettingsRequest.swift:7`, `:48`).

### Tool

| Tool | Mirrors | Arguments | Returns |
|---|---|---|---|
| `read_worktrees` | `heres worktrees [--all]` | `repo` (a folder in the repository, as the other tools take it), `all` (boolean, default false) | `worktreesOutput` (step 6), within the size limit read at the call |

- `title` "Read worktrees from Heres", group `.worktrees`.
- The description says when to use it: the user asks what their worktrees hold, which overlap, or which can be removed. It also says that hints are commands to run only when the user asks.
- Errors are tool results with `isError` and the CLI's message, as `read_reviews`' are.
- `MCPToolGroup.listed(by:)` (`MCPTools.swift:56`) maps `.worktrees` to `settings.mcpWorktreeTools`.
- **The instructions'** worktrees part, listed only with the group on, says the same in one sentence. The whole stays within `AgentCosts.mcpInstructions`.
- The group's tool definitions stay within `AgentCosts.mcpToolGroup`.

### Settings page

- `settings-model.js` adds `mcpWorktreeTools` to `TOGGLES` (`settings-model.js:3`).
- The row "Worktree tools", built with `mcpToolsRow`, describes "The read_worktrees tool." and shows the group's cost, as the other tool groups do.

**Example:**

```js
mcpToolsRow('mcpWorktreeTools', 'Worktree tools', settings, costs, 'The read_worktrees tool.'),
```

## Verification

- **`AgentSettingsTests`, `SettingsRequestTests`:**
  - the default;
  - a file without the key;
  - `setSettings` writing it and keeping unknown keys;
  - a string value rejected, naming `mcpWorktreeTools`.
- **`MCPToolsTests`:**
  - `read_worktrees` on a temporary repo with a linked worktree returns the compact JSON;
  - `all: true` returns the full form;
  - `repo` outside a repository is an `isError` result;
  - the group's definitions are within `mcpToolGroup`.
- **`MCPServerTests`:**
  - `tools/list` holds `read_worktrees` with the switch on and not with it off;
  - the instructions mention it only with it on, and stay within `mcpInstructions`.
- **`settings-model.test.js`:** the row, its value and its saving text, on the regenerated `settings.json`.
- **Fixtures:** `swift run make-fixtures` regenerates `settings.json` with the key.
- **Mock mode:** `settings.html?mock` in Safari shows the row in the MCP server section.
- **Commands:** `swift test --filter MCPToolsTests`, `swift test --filter MCPServerTests`, `node --test web/test/settings-model.test.js`, then `swift test` and `node --test 'web/test/**/*.test.js'`.
