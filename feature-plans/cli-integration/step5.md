# Step 5: `gitview selection` and the global skill

## Goal

Agents can read the user's selection with `gitview selection`, and every Claude Code session knows how to use the CLI through a global `gitview` skill that `install.sh` links.

## Files affected

- `Sources/gitview-cli/CLI.swift`: the `selection` subcommand.
- `Tests/CLITests/CLITests.swift`: parsing and output of `selection`.
- `skills/gitview/SKILL.md` (new): the global skill.
- `scripts/install.sh`: links the skill into the Claude config dirs.
- `README.md`, `CLAUDE.md`: `gitview selection` in Commands, `skills/gitview/` in Architecture, and the skill link in the install line.

## Change surface

### CLI

- `CLICommand.selection`, parsed from a first argument `selection` with nothing after it. Extra arguments are a usage error (exit 2). A folder named `selection` opens as `./selection`.
- `selection` behaviour:
  1. No running app with bundle id `local.gitview` → exit 1, "gitview isn't running." No file is read, so a crash's stale file isn't reported.
  2. No state file → print the empty snapshot `{"version":1,"windows":[]}`.
  3. A file that fails `SelectionSnapshot` decoding → exit 1 naming the file and the problem.
  4. Otherwise print the snapshot as JSON on stdout, pretty-printed with sorted keys and unescaped slashes. Exit 0.

```swift
/// Prints the open windows' selection as JSON, or throws when gitview isn't running or the state file is unreadable.
static func printSelection(fileURL: URL, isAppRunning: Bool, to output: inout some TextOutputStream) throws(CLIError)
```

### Skill (`skills/gitview/SKILL.md`)

- **Frontmatter:**
  - `name: gitview`.
  - A `description` with the use case first, under ~300 characters: show a commit or file in the gitview app when the user asks, or read what the user has selected in gitview when they refer to "this commit", "these lines" or what they're looking at.
  - No `disable-model-invocation`.
- **Body,** kept short. It covers:
  - **Opening.** Run `gitview [--commit <rev>] [--file <path>] [path]` only when the user asks to see something in gitview. It brings gitview to the front. `<rev>` is any git revision. `--file` is relative to the current directory and needs `--commit`.
  - **Reading the selection.** Run `gitview selection`. Use the first window, the one most recently focused, unless the user names a repo. Its `lines` carry kind, old and new line numbers and text. When more context is needed, read it with git: `git show <commit>`, `git diff <parent> <commit> -- <path>`.
  - **Errors.** Exit 1 messages go back to the user as they are, and "gitview isn't running" means asking the user to open it. Exit 2 means a mistake in the call.
  - **Limits.** gitview is read-only and shows committed history only. Don't open it unprompted or repeatedly.

### `install.sh`

- After the CLI link, for each Claude config dir among `$HOME/.claude` and `$CLAUDE_CONFIG_DIR` (when set and different) that exists:
  - create `skills/` when missing;
  - link `skills/gitview` → `<repo>/skills/gitview`;
  - refuse, with exit 1, when `skills/gitview` exists and isn't a link.
- Print each link made.
- A missing config dir is skipped with a message.

## Verification

- `swift test --filter CLITests`, then `swift test`:
  - `selection` parsing and extra-argument usage error;
  - `printSelection` with the app not running, no file, a version-2 file, and a valid file (sorted, pretty, unescaped slashes).
- Launch check (ask first): with a window open and lines selected, `build/gitview.app/Contents/Helpers/gitview selection` prints them. After quitting, it exits 1 with "gitview isn't running."
- Skill review: the description triggers on "show HEAD~1 in gitview" and "explain the lines I selected in gitview", and the body says to open gitview only on request.
- Run by the user at the end of the plan: `scripts/install.sh`. Then, in a new Claude Code session in another repo, ask "what am I looking at in gitview?": the session uses the skill and runs `gitview selection`.
