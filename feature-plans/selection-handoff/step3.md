# Step 3: `heres hook`

## Goal

`heres hook` is a Claude Code `UserPromptSubmit` command hook. When a Heres window of the session's repository has a Send at most 30 minutes old that nobody has taken, it takes the Send and adds it to the prompt's context, trimmed to fit Claude Code's limit. The README shows how to add the hook. The skill says a Send may already be in the context.

## Files affected

- `Sources/heres-cli/CLI.swift`: the `hook` subcommand, its exit codes, and the help text.
- `Sources/heres-cli/Hook.swift` (new): reading the input, choosing and taking Sends, trimming, the hook's JSON.
- `Sources/RepoBuilder/RepoBuilder.swift`: `addWorktree(branch:)`.
- Tests: `Tests/CLITests/CLITests.swift` (parsing), `Tests/CLITests/HookTests.swift` (new), `Tests/GitCoreTests/GitClientTests.swift`.
- `skills/heres/SKILL.md`: Sends arriving with a prompt.
- `README.md`: the prompt hook and its setup.
- `CLAUDE.md`: the `heres hook` command line and the `Sources/heres-cli` entry.

## Change surface

### Command line

- `CLICommand` gains `case hook`.
- `hook` as the only argument parses to `.hook`. A folder named `hook` opens as `heres ./hook`.
- `hook` followed by anything is a usage error, but `run` exits 1 for it, not 2, because exit 2 blocks the user's prompt.
- The usage gains `heres hook`. The help says it is a Claude Code `UserPromptSubmit` hook that reads the hook's input on stdin. It adds a selection sent from Heres for the session's repository to the prompt, and points to the README for setup.

### The hook

```swift
extension CLI {
    /// The hook's stdout for Claude Code's `UserPromptSubmit` input, or nil to print nothing.
    static func hookOutput(
        input: Data, fileURL: URL, isAppRunning: Bool, now: Date, commonDir: (URL) async throws(GitError) -> String?
    ) async throws(CLIError) -> String?
}
```

`commonDir` returns the git common dir of the repo containing a folder, or nil when the folder isn't in a work tree. `run` passes one built on `GitClient.open(_:runner:)` that returns `repo.commonDir`, mapping `notARepository` and `bareRepository` to nil. Other git errors propagate.

The rule:
1. **Input.**
   - Decode `input` as a JSON object with `hook_event_name` equal to `"UserPromptSubmit"` and `cwd`, an absolute path. Other keys are ignored.
   - Malformed JSON, another event, or a missing or relative `cwd` throws "heres hook expects Claude Code's UserPromptSubmit hook input on stdin: <what's wrong>".
2. When Heres isn't running, return nil.
3. Read the snapshot. A missing file returns nil; an unreadable one throws the error `printSelection` throws.
4. **Pending Sends.** These are windows whose `sent` is at most 30 minutes old at `now`, and whose marker in `SelectionSnapshot.deliveredFolder(besides: fileURL)` doesn't exist. An `at` after `now` counts as new. With none, return nil without running git.
5. Resolve `commonDir(URL(fileURLWithPath: cwd))`. When it is nil, return nil.
6. **Matching windows.**
   - A pending window matches when its `commonDir` equals the session's.
   - Both paths are compared with symlinks and `.`/`..` segments resolved, as `RepoKey` resolves top levels.
   - A window without `commonDir`, written by an older app, never matches.
7. Take each matching Send with `takeSend` (step 2), in file order, keeping those this call took. With none taken, return nil.
8. **Context.**
   - One line: "The user sent this selection from Heres, the Git history viewer, with their prompt, in `heres selection`'s JSON format:".
   - Then a newline and `SelectionSnapshot(windows:)` with each taken window as sent: `WindowSelection(repo:report:)` with the Send's report.
9. **Budget.** The whole context is at most 9,000 UTF-16 code units.
   - The snapshot is encoded with step 2's `json(within:)`, with a limit of 9,000 minus the introductory line and its newline.
   - So it is compact, and it drops lines from the end of the last window first and marks that window `truncated`.
10. Return `{"hookSpecificOutput":{"hookEventName":"UserPromptSubmit","additionalContext":<context>}}`, encoded compact.

Running it:
- `run` reads all of stdin, prints the output when there is one, and exits 0.
- An error prints "heres: <message>" on stderr and exits 1. Claude Code shows it as a non-blocking hook error and the prompt goes ahead.

### RepoBuilder

```swift
/// Adds a linked worktree on a new branch, in a folder beside the repo, and returns its top level.
public func addWorktree(branch: String) throws -> URL

let linked = try builder.addWorktree(branch: "side")
```

### Skill (`skills/heres/SKILL.md`)

- **Reading the selection:**
  - When the user has set up Heres' prompt hook, a selection they sent with ⌘↩ arrives with their next prompt, introduced as sent from Heres, in `heres selection`'s format.
  - Use it as the selection they mean. Run `heres selection` only for what is selected now.
- **`truncated`:** also covers lines trimmed to fit the prompt's context. Read the rest with git, as the section already says.

### Docs

- **`README.md`** gains a "Prompt hook" part after the Usage bullets:
  - **What it does:** with the hook, a selection you send reaches the next prompt you submit in a Claude Code session working in that repository, in any of its worktrees, unless an agent waiting with `heres selection --wait` took it first. Each Send arrives once, and expires after 30 minutes.
  - **Setup:** merge this into `~/.claude/settings.json`, or `$CLAUDE_CONFIG_DIR/settings.json`. `heres` must be on the PATH Claude Code runs with; otherwise give its full path, such as `~/.local/bin/heres`.

    ```json
    {
      "hooks": {
        "UserPromptSubmit": [
          { "hooks": [{ "type": "command", "command": "heres hook" }] }
        ]
      }
    }
    ```
- **`CLAUDE.md`:**
  - The Commands list gains `heres hook`: the Claude Code `UserPromptSubmit` hook, which adds a Send for the session's repository to the prompt.
  - The `Sources/heres-cli` entry says that `heres hook` delivers Sends to Claude Code prompts.

## Verification

**Tests to add:**
- **`HookTests`,** on temporary state folders, with an injected `commonDir` and a fixed `now`:
  - A new, untaken Send of a window in the session's repository prints the hook's JSON. Its `additionalContext` is the introductory line, then the window as sent: compare the decoded snapshot. Running it again returns nil.
  - A window whose common dir is reached through a symlink matches.
  - A window of another repository isn't delivered, and `takeSend` for its id still returns true.
  - A Send exactly 30 minutes old is delivered; one 30 minutes and 1 second old returns nil.
  - Each of these returns nil: Heres not running, no state file, and a session folder outside a work tree (`commonDir` returns nil).
  - A window without `commonDir` never matches.
  - Two matching windows are both delivered, in file order.
  - A Send whose JSON is over the budget gives a context of at most 9,000 UTF-16 code units. It keeps its first lines in order and is marked `truncated`.
  - Each of these throws the input error: malformed JSON, another `hook_event_name`, a missing `cwd`, and a relative `cwd`.
- **Parsing** (`CLITests`):
  - `hook` parses to `.hook`, and `./hook` opens a folder.
  - `CLI.run(["hook", "x"])` returns 1.
- **`GitClientTests`:** a linked worktree opens with its own top level, and with the main checkout's common dir.

**Commands:** `swift test`.

**Launch,** asked first: `scripts/build.sh debug`. Run the build's own command, `build/Heres.app/Contents/Helpers/heres`. Quit Heres afterwards.
1. Open this repo in `build/Heres.app` and press ⌘↩. Then pipe `{"hook_event_name":"UserPromptSubmit","cwd":"<this repo>","session_id":"check","prompt":"x"}` into `heres hook`: it prints the hook's JSON with the selection. Piping it again prints nothing.
2. In the scratchpad, build a repo with a linked worktree, open the main checkout in Heres, and press ⌘↩. The hook input with the worktree's folder as `cwd` prints the Send.
3. Optional, by the user: add the README's entry to their Claude Code settings. In a session in this repo, press ⌘↩ in Heres, then submit a prompt: the agent has the selection.

**Skill and README review:** compare them with the summary's Scope items for the hook and its setup.
