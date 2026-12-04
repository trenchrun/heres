# Step 6 — `heres worktrees`

## Goal

`heres worktrees [--all]` prints the current directory's repository's worktree overview as JSON, so that an agent can see what each worktree holds, which share files, and which can be removed. It's computed by GitCore without the app, compact by default, and within the size limit.

## Files affected

| File | Change |
|---|---|
| `Sources/heres-cli/CLI.swift` | `CLICommand.worktrees(all:)`, parsing, help, running |
| `Sources/heres-cli/WorktreesOutput.swift` (new) | The compact and full JSON forms, within the size limit |
| `Tests/CLITests/CLITests.swift` | Parsing, usage errors, help, a run on a temporary repo |
| `Tests/CLITests/WorktreesOutputTests.swift` (new) | Both forms, and cutting to the size limit |
| `skills/heres/SKILL.md` | Its description and core mention `heres worktrees` |
| `README.md` | The command |
| `CLAUDE.md` | The command in Commands; `heres worktrees` in the CLI's Architecture line |

## Change surface

### Command

- `heres worktrees [--all]`, run in the current directory's repository:
  - `GitClient.open` on the current directory;
  - `worktreeOverview(full: true)`;
  - prints the output and a newline;
  - exit 0.
- **Errors** follow the other reads (`CLI.swift:51`, `:56`): an unknown option or an extra argument is a usage error with exit 2; outside a repository, or in a bare one, git's message with exit 1.
- A folder named `worktrees` opens as `heres ./worktrees`, as `diff` does.
- The help gains the command, in the style of `heres selection`'s entry.
- The size limit is `AgentSettings`' `sizeLimit`, read as `heres selection` reads it.

### Output

```swift
/// The overview as `heres worktrees` prints it: compact, or every field with `all`, cut to fit `limit` characters.
func worktreesOutput(_ overview: WorktreeOverview, all: Bool, within limit: Int) -> String
```

**Compact:**

```json
{"version": 1, "base": "origin/main", "worktrees": [
  {"path": "/r/.claude/worktrees/a", "branch": "worktree-a", "ahead": 3, "behind": 2, "files": 30, "uncommitted": 0,
   "lastActivity": "2026-12-02T18:40:00Z", "merged": true,
   "overlaps": [{"path": "/r/.claude/worktrees/b", "paths": ["README.md"]}], "hints": ["git -C '/r/.git' worktree remove '/r/.claude/worktrees/a'"]}]}
```

- `base` is the base's name, or null.
- `branch` is the short name, or `"detached"`.
- `ahead`, `behind`, `files` and `merged` are present only with a comparison. `merged` is true for either kind.
- `locked`, `prunable` (true), `overlaps`, `hints` and `error` are present only when set.

**Full (`--all`):**
- the overview's `json` (step 2) with `"version": 1` added;
- `lastActivity` in ISO 8601;
- `hints` as `{kind, command}`;
- every field present, null when unset.

**Size limit:**
1. While the output is longer than the limit, cut the longest remaining path list, a comparison's `paths` or an overlap's `paths`, to half its length (at least one path). Record the cut paths' count beside it: `pathCount` for a comparison's total, `more` for an overlap's.
2. With no list left to cut, leave out worktrees from the end, adding `"omitted": <n>` at the top level.


**Example:**

```swift
print(worktreesOutput(try await client.worktreeOverview(full: true), all: all, within: settings.sizeLimit))
```

### Skill

- **Description:** appends "or compare the repository's worktrees: what each holds, overlaps and which can be removed". It stays within 500 characters.
- **Core `SKILL.md`:** a short section on when to run `heres worktrees` (the user asks about their worktrees, overlaps between parallel agents, or cleanup), `--all` for paths and hashes, and that hints are commands to run only when the user asks. It stays within 4,000 bytes.

## Verification

- **`CLITests`:**
  - `worktrees` and `worktrees --all` parse;
  - `worktrees --wait` and `worktrees extra` are usage errors with exit 2;
  - `./worktrees` opens a folder;
  - the help lists the command;
  - a run in a temporary repo with a dirty linked worktree prints compact JSON naming it, exit 0;
  - a run outside a repository exits 1 with git's message.
- **`WorktreesOutputTests`,** on constructed overviews:
  - the compact form leaves out unset fields;
  - the full form's every field, and the ISO 8601 time;
  - with no base;
  - a prunable entry;
  - an error entry;
  - cutting:
    - a large `paths` list is halved until the output fits, with `pathCount`;
    - an overlap list gets `more`;
    - many worktrees end with `omitted`;
    - every output at each of `AgentCosts.sizeLimits` stays within its limit.
- **Skill caps:** the existing skill tests (`swift test --filter SkillTests`).
- **Commands:** `swift test --filter CLITests`, `swift test --filter WorktreesOutputTests`, then `swift test`.
