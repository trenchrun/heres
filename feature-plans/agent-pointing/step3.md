# Step 3: The app's handoff, the skill and docs

## Goal

The app takes step 1's lines and background flag from `heres://open` URLs. Lines reach the page through `takeNavigation` (step 2), and a background target updates Heres without activating it. The skill teaches agents to cite history as links, and the README and `CLAUDE.md` show the new commands.

## Files affected

- `Sources/Heres/Bridge.swift`: the pending navigation carries lines; the `takeNavigation` reply.
- `Sources/Heres/RepoWindowController.swift`: `navigate` takes lines; `open` shows a new window in the background.
- `Sources/Heres/AppDelegate.swift`: passes lines and background; skips activation and reordering in the background.
- `skills/heres/SKILL.md`: links, lines, background, when to open, the description.
- `README.md`: the command's usage.
- `CLAUDE.md`: the Commands lines for opening and linking, and `heres link` in the `Sources/heres-cli` entry. These are decisions recorded there, which its rules say to keep current.

## Change surface

### Bridge

- `queueNavigation(commit: CommitHash, file: RepoPath?, lines: LineRange?)` replaces any pending navigation, then sends `navigate`, as today.
- The `takeNavigation` reply is step 2's contract: `{ commit, file?, lines?: { side, start, end } }`, with `side` as `LineRange.Side`'s raw value and `start` and `end` as JSON numbers.

### Window controller

```swift
/// Shows a commit, the file's diff when given, and lines in it when given, in the page.
func navigate(commit: CommitHash, file: RepoPath?, lines: LineRange?)

/// Shows the window and starts watching the repo's git dirs; in the background, without making the window key.
func open(background: Bool)
```

`open(background: true)` doesn't make the window key and doesn't cover the window the user is in. It goes behind Heres' key window when Heres is active, and in front of Heres' other windows when Heres is inactive, which leaves it behind the active app. The automatic-refresh sheet still attaches to it when FSEvents fails.

### App delegate

- `application(_:open:)` hands the whole `OpenTarget` to the private open path. File URLs and the Open panel open in the foreground as today.
- **Foreground** (`background` false): unchanged. The window shows, Heres activates, and the commit, file and lines are navigated.
- **Background:**
  - Never calls `NSApp.activate()`.
  - An existing window isn't reordered or made key; only its page navigates.
  - A new window opens with `open(background: true)`.
  - Heres launched by a background open (the CLI sets `activates` false in step 1) stays in the background.
- Both: the folder is noted in Open Recent.
- `showFailure` still activates Heres and runs its alert: a failure is never silent, background or not.

### Skill (`skills/heres/SKILL.md`)

- **Description:** also loads the skill when the agent points the user at specific commits, files or diff lines in a repo, besides the existing open and selection triggers.
- **Opening:**
  - The synopsis gains `--lines <n>[-<m>]`, `--side old|new` and `--background`. `new` lines are the commit's and `old` the parent's (the first parent).
  - Run `heres` only when the user asks. Use `--background` when the user asked Heres to follow along without interrupting them.
  - The window shows a notice when lines aren't in the diff, which shows changed lines and their context.
- **Linking** (new section):
  - `heres link` takes the same arguments except `--background`, and prints a `heres://open` URL. It doesn't need Heres running.
  - Cite commits, files and lines the user should look at as Markdown links, `[label](url)`, unprompted, never inside backticks or code blocks. Labels are short: a short hash, a path, `path:40-58`.
  - Link what the user should look at, not every mention. Chain several `heres link` calls in one shell command.
  - Clicking a link brings Heres to the front on the target. The URL holds this machine's repo path.
- **Reading the selection:** lines selected with `--lines` appear in `lines` like the user's own.
- **Limits:** don't run `heres` unprompted, even with `--background`: an open replaces what the window shows, and can widen the branch scope and clear the search. Links are the unprompted way to point.

### Docs

- `README.md`: the usage block gains the new options and `heres link`. Bullets cover `--lines` and `--side`, `--background`, and `heres link`.
- `CLAUDE.md`: the open command reads `heres [--commit <rev>] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background] [path]`, with a line for `heres link`. The `Sources/heres-cli` entry says that `heres link` prints the URL.

## Verification

- `swift test` and `node --test 'web/test/**/*.test.js'`.
- `scripts/build.sh debug`. The checks below run the build's own command, `build/Heres.app/Contents/Helpers/heres`, which opens the build's app, in this repo.
- Launch checks, each asked first. Quit Heres afterwards.
  1. **Foreground lines:** `--commit HEAD~1 --file <a file it changes> --lines <a range in one hunk>`. Heres comes to the front with the lines selected and centred. `heres selection` lists them.
  2. **Background, window open:** with Heres showing this repo and the terminal in front, run `--background` with another commit, file and lines. The terminal stays in front and keeps focus. Switching to Heres shows the new target with its lines.
  3. **Background, Heres active:** with another repo's Heres window key, run a background open of this repo (from a delayed command while the user keeps Heres in front). The key window stays key and uncovered.
  4. **Background, no window:** close this repo's window and run `--background`: its window opens behind the terminal. Quit Heres and run it again: Heres launches without coming to the front.
  5. **A clicked link:** `link --commit HEAD~1 --file <file> --lines <range>`. Write the URL as a Markdown link in a reply and have the user click it in the terminal (cmux, Ghostty). Heres comes to the front on the target. Note which terminal was checked.
- Skill review: `skills/heres/SKILL.md` against the skill items in the summary's Scope.
- After merging, `scripts/install.sh`, run by the user, updates the installed app and command.
