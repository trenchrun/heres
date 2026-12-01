# Step 5: `heres diff`, the skill and docs

## Goal

`heres diff` opens the current directory's repo on its uncommitted changes, with a file and lines when given. The skill teaches agents the command and the `uncommitted` field, and the README and `CLAUDE.md` describe the feature.

## Files affected

- `Sources/heres-cli/CLI.swift`: the `diff` subcommand, its usage and help.
- `Tests/CLITests/CLITests.swift`: parsing, errors and help.
- `skills/heres/SKILL.md`: a section on `heres diff`, the `uncommitted` field, and its description and Limits.
- `README.md`: what it does, usage, the mode, the LFS note.
- `CLAUDE.md`: the `heres diff` line in Commands, and the heres-cli line in Architecture.

## Change surface

### CLI

```swift
enum CLICommand: Equatable {
    // existing cases…
    case diff(DiffArguments, background: Bool)
}

/// The arguments of `heres diff`, as typed.
struct DiffArguments: Equatable {
    let file: String?
    let lines: LineRange?
}
```

- **Parsing:** `diff` as the first argument takes `--file <path>`, `--lines <n>[-<m>]`, `--side old|new`, `--background` and `-h`/`--help`. The rules and messages match `heres`':
  - each option at most once;
  - `--lines` requires `--file`, and `--side` requires `--lines`;
  - the same `--lines` and `--side` syntax errors;
  - an unknown option is an error.
- **Arguments:** any other argument is a usage error (exit 2): "unexpected argument `<arg>`: heres diff opens the repository of the current folder".
- **Target:** the repo containing the current directory, opened with `GitClient.open`. `--file` goes through the existing `repoPath`, so a deleted file or a path from a subfolder works. The `OpenTarget` has `uncommitted: true`, and the handoff is `open`'s, with `activates` false for `--background`.
- **Errors:** outside a repository, the existing `notARepository` message, exit 1.
- **Unchanged:** `heres ./diff` opens a folder named `diff`, and `heres link` stays commit-only.
- **Usage:** gains `heres diff [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background]`.
- **Help:** gains a paragraph: it opens the current folder's repository on its uncommitted changes, against HEAD, with `--side old` numbering lines in HEAD; and a folder named `diff` opens as `./diff`.

### Skill

- **Description:** also loads the skill to show uncommitted changes in Heres when the user asks.
- **New section, after Opening: run `heres diff`…** only when the user asks to see uncommitted or in-progress changes in Heres, from the repo's folder:
  - its options, with `--background` used as in Opening;
  - `new` lines numbered in the working tree, `old` in HEAD;
  - the window's notices.
- **Linking:** uncommitted changes get no links. Cite in-progress lines as plain `path:40-58`, since they move as the file changes.
- **Reading the selection:**
  - `uncommitted`: true when the user is looking at the uncommitted changes. `commit` is then null and `parent` is the HEAD commit they're compared with, or `"empty"`.
  - For more context: `git diff <parent> -- <path>`, or the file itself when it is untracked.
- **Limits:** the "committed history only" line becomes a statement that Heres shows committed history and the uncommitted changes against HEAD, and that `heres diff` doesn't write.

### README

- **What it does:** shows the uncommitted changes (staged, unstaged and untracked, against HEAD) in a mode of their own, refreshed live.
- **Usage:**
  - the `heres diff` line;
  - a bullet on the mode: the Uncommitted toggle and ⌘U, what turns it off, and Follow HEAD;
  - a sentence on filters: reading the uncommitted changes runs your clean filters, as `git status` does. With Git LFS, diffs turn its filter off, and status may store a changed file whose size didn't change in `.git/lfs/objects`. Heres never writes `.git/index`.
- **`heres selection`'s bullet:** mentions the `uncommitted` field.

### `CLAUDE.md`

- **Commands:** gains "Open the uncommitted changes from a terminal: `heres diff [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background]`", in the style of the `heres` line.
- **Architecture, heres-cli line:** mentions that `heres diff` hands the app an uncommitted target.

## Verification

- `swift test --filter CLITests`, tests first:
  - **Parses:** `diff`; `diff --file a --lines 3-5 --side old`; `diff --background`; `diff -h`.
  - **Rejected:** `diff --lines 3` (needs `--file`); `diff --file a --side old` (needs `--lines`); `diff x` (unexpected argument); `diff --commit HEAD` (unknown option); a repeated option.
  - **Unchanged:** `./diff` still parses as opening a path.
  - **Usage and help:** the usage and help text include the new line and paragraph.
- `swift test` passes in full.
- `scripts/build.sh`, then a launch, asked first: in a scratch repo with an edited file, `build/Heres.app/Contents/Helpers/heres diff --file <file> --lines 2-3` opens Heres in the mode with the lines selected. Outside a repo, it exits 1 with the message; `heres diff --side old` exits 2 with the usage.
- Skill review: the description, the new section and the field match the CLI's behaviour; no `heres link` for uncommitted changes.
- README and `CLAUDE.md` read correctly against the built command's `--help`.
