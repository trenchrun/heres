# Step 2: Slash commands

## Goal

The plugin adds `/heres:review`, `/heres:walkthrough`, `/heres:worktrees` and `/heres:this`. They are plugin skills that only the user invokes, so they cost no context until typed. Each is a short prompt that uses Heres' MCP tools or the `heres` command, and points to the `heres` skill's reference file for the details.

## Files affected

- `plugin/skills/review/SKILL.md` (new): `/heres:review`.
- `plugin/skills/walkthrough/SKILL.md` (new): `/heres:walkthrough`.
- `plugin/skills/worktrees/SKILL.md` (new): `/heres:worktrees`.
- `plugin/skills/this/SKILL.md` (new): `/heres:this`.
- `Sources/GitCore/AgentSettings.swift`: `AgentCosts.pluginCommand`, the commands' cap.
- `Tests/CLITests/PluginTests.swift`: the commands' frontmatter, caps and pointers.

## Change surface

### `AgentCosts`

```swift
/// The most bytes of each slash command's SKILL.md in the plugin.
public static let pluginCommand = 1_500
```

### The commands' frontmatter

Each `SKILL.md` opens with frontmatter, one key per line:
- `name`: the folder's name.
- `description`: one plain line, shown in the `/` menu.
- `disable-model-invocation: true`.
- `argument-hint`, where the command takes arguments: `[focus]` for `review`, `[what]` for `walkthrough` and `<request>` for `this`. `worktrees` has none.

### The commands' bodies

What the bodies have in common:
- **`$ARGUMENTS`:** each body uses it.
- **Tools or commands:** each names Heres' MCP tool for each action, to use when the tool is listed, with the `heres` command as the fallback.
- **Details:** each points to the `heres` skill's reference file as `${CLAUDE_PLUGIN_ROOT}/skills/heres/<file>`, which Claude Code substitutes in plugin skills. It doesn't repeat that file.
- **Errors:** each leaves them to the skill's core (`SKILL.md`'s Errors).
- **Opening Heres:** the user's invoking the command is the request that lets `walkthrough` show notes, which opens Heres.

| Command | Contract | Points to |
|---|---|---|
| `review` | 1. Use the review a Send just brought with the prompt, if any. Otherwise read the comments still without a reply (`read_reviews`, else `heres review`). 2. With none, tell the user to press ⇧⌘↩ in Heres to send their review, then wait for it (`wait_for_review`, else `heres review --wait`). 3. Fix what each comment asks, limited to `$ARGUMENTS` when given, such as a file or comment numbers. Reply to each as it's done (`reply_to_review`, else `heres review reply`), marking it addressed or answered. 4. Don't commit unless asked | `reviews.md`, `mcp.md` |
| `walkthrough` | 1. What to walk through: `$ARGUMENTS`, such as a commit, a range, a file or the uncommitted changes. Without it, the current branch's work since its base, uncommitted changes included, with the base from the worktree overview (`read_worktrees`, else `heres worktrees`). 2. Read the changes, and write a note set in order: a title, then up to 100 notes, each on a place with a file and lines where it helps, explaining the change. 3. Show it (`show_notes`, else `heres notes`). 4. Tell the user to step through it with ⌘[ and ⌘] | `notes.md`, `opening.md`, `mcp.md` |
| `worktrees` | 1. Read the overview (`read_worktrees`, else `heres worktrees`), with `all` or `--all` only when `$ARGUMENTS` asks about paths. 2. Summarize each worktree: its branch, its work against the base, uncommitted changes, last activity and merged state. Then say which worktrees overlap and on which files, and which can be cleaned up and why. 3. Give cleanup hints as commands for the user, and run one only when asked | `SKILL.md` (Worktrees), `mcp.md` |
| `this` | 1. Read the selection (`read_selection`, else `heres selection`). 2. If its `repo` isn't the session's repository, say which repository it's from before going on. 3. Do `$ARGUMENTS` with it. Without arguments, explain what is selected. 4. Cite uncommitted lines as plain text | `selection.md`, `mcp.md` |

## Verification

### Tests to add (`PluginTests`)

- `plugin/skills/` holds exactly `review`, `walkthrough`, `worktrees` and `this`. It holds no `heres`: `build.sh` adds that one.
- **Frontmatter:**
  - The keys are exactly `name`, `description`, `disable-model-invocation` and, for the three that take arguments, `argument-hint`.
  - `name` equals the folder, and `disable-model-invocation` is `true`.
  - The description is a non-empty plain YAML value, by `SkillTests`' rule.
- **Size:** each `SKILL.md` is at most `AgentCosts.pluginCommand` bytes.
- **Body:** each body contains `$ARGUMENTS`.
- **Pointers:** each `${CLAUDE_PLUGIN_ROOT}/skills/heres/<file>` a body names exists in `skills/heres`.

### Commands

1. `swift test --filter PluginTests`, then `swift test`.
2. `scripts/build.sh`, then `claude plugin validate --strict build/Heres.app/Contents/Resources/plugin`.
3. **Asked first, without Heres running:** set up a scratch git repo in the scratchpad with a commit and a linked worktree on a branch with one more commit.
   - Run `claude -p --plugin-dir <absolute path to the built plugin> "/heres:worktrees"` there, allowing the overview's tool or `Bash(heres worktrees:*)`. It summarizes both worktrees, and says the linked one is ahead of the base.
   - Run `/heres:this explain it` the same way, allowing `read_selection` or `Bash(heres selection:*)`. It gets "Heres isn't running." and asks the user to open Heres.
   - If print mode doesn't expand plugin commands, run both in an interactive session.
4. Review the four commands' text against the contracts above, and against the skill files they point to.

## Left to later steps

- `/heres:review` and `/heres:walkthrough` against a running Heres: step 3's attended session.
- The commands in the README: step 3.
