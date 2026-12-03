# Step 1 — Lean reads and the settings file in the CLI

## Goal

`heres selection` and `heres review` print the least by default, with `--all` for the rest. The agent settings file exists in GitCore, and the CLI follows it: the size limit, quoted lines and the prompt-hook switch apply to the reads, the waits and the hook.

## Files affected

- `Sources/GitCore/AgentSettings.swift` (new): `AgentSettings` (the model, its file, read and merged write) and `AgentCosts` (the limits).
- `Sources/heres-cli/CLI.swift`: `--all` for `selection` and `review`, the window picker, settings read on each read and wait, the size limit in place of `outputLimit`, help and usage.
- `Sources/heres-cli/ReviewOutput.swift`: the unreplied comments, the reviews' budget, and leaving out reviews with no comments to print.
- `Sources/heres-cli/Hook.swift`: the prompt-hook switch, the hook's limit as the smaller of `AgentCosts.hookLimit` and the size limit, and quoted lines. `hookContextLimit` moves to `AgentCosts.hookLimit`.
- `Tests/GitCoreTests/AgentSettingsTests.swift` (new): the file's contract.
- `Tests/CLITests/CLITests.swift`: parsing, help, the window picker and the selection's size limit.
- `Tests/CLITests/ReviewOutputTests.swift`: unreplied comments, the budget, and taking only printed reviews' Sends.
- `Tests/CLITests/HookTests.swift`: the switch, the limit and quoted lines.
- `skills/heres/SKILL.md`: "Reading the selection" and "Addressing a review" describe the defaults, `--all`, and comments without `diffLines`.
- `README.md`: Usage's selection and review lines.
- `CLAUDE.md`: the `heres selection` and `heres review` command lines, and the GitCore and `heres-cli` architecture lines.

## Change surface

### The settings file

`settings.json` sits beside the state file:

```json
{"version": 1, "links": true, "promptHook": true, "sizeLimit": 25000, "quotedLines": true}
```

- **Reading:**
  - A missing file reads as nil, and callers use `.defaults`.
  - A missing key reads as its default. Unknown keys are ignored.
- **Errors:** each names the file and the key, as `GitError.invalidRequest(field: "<key> in <path>", reason:)`. They cover:
  - a file that isn't a JSON object;
  - a missing `version` or one other than 1;
  - a value of the wrong type;
  - a `sizeLimit` not in `AgentCosts.sizeLimits`.
- **Writing:**
  - It merges the changes over the stored object and keeps stored unknown keys.
  - It checks the result before writing. It writes all four keys and `version` atomically, creating the folder.
  - A change with an unknown key, or an invalid value, throws and writes nothing.
  - A stored file that isn't a JSON object can't be merged into, and throws. `reset` replaces it.
- **`reset`** writes the defaults alone, dropping unknown keys.

### GitCore

```swift
/// The agent settings the app writes and the CLI reads: unprompted links, the prompt hook, the size limit and quoted lines.
public struct AgentSettings: Sendable, Equatable {
    public static let version = 1
    public static let defaults: AgentSettings
    public var links: Bool
    public var promptHook: Bool
    public var sizeLimit: Int
    public var quotedLines: Bool

    /// `settings.json` beside the state file.
    public static func fileURL(besides stateFile: URL) -> URL
    /// The stored settings, nil when the file is missing.
    public static func read(from url: URL) throws(GitError) -> AgentSettings?
    /// Merges `changes` into the file, keeping unknown stored keys, and returns the settings written.
    @discardableResult public static func write(_ changes: [String: JSONValue], to url: URL) throws(GitError) -> AgentSettings
    /// Writes the defaults alone and returns them.
    @discardableResult public static func reset(_ url: URL) throws(GitError) -> AgentSettings
}

/// The limits and caps Heres' agent features keep to, in characters, for the CLI, the tests and the Settings page.
public enum AgentCosts {
    public static let charactersPerToken = 4
    public static let hookLimit = 9_000
    public static let sizeLimits = [25_000, 12_000, 6_000]
    public static let maxQuotedLines = SelectionReport.maxLines
}
```

`defaults` is links on, prompt hook on, `sizeLimit` 25,000 and quoted lines on.

### The CLI

- **Commands:** `CLICommand.selection` becomes `.selection(all: Bool)`, and `.review` becomes `.review(all: Bool)`.
- **Parsing:**
  - `selection` and `review` take `--all`.
  - `--all` given twice, or with `--wait` or `--timeout`, is a usage error. Each message names `--all`.
  - `review reply` is unchanged.
- **Reading the settings:** each `selection`, `review`, wait and `hook` reads the settings file. A read error is exit 1, naming the file and key.

```swift
/// The settings beside the state file, the defaults when it is missing; throws naming the file and key when it is invalid.
static func readSettings(besides stateFile: URL) throws(CLIError) -> AgentSettings
```

- **The window picker.** `commonDir` is the current directory's common dir, nil outside a repository.

```swift
/// The windows `heres selection` prints: all, or the most recently focused of `commonDir`'s repository, else of any.
static func selectedWindows(_ snapshot: SelectionSnapshot, commonDir: String?, all: Bool) -> SelectionSnapshot

let shown = selectedWindows(try readSnapshot(fileURL: SelectionSnapshot.fileURL), commonDir: try await commonDir(of: cwd), all: all)
```

  1. With `all`, every window, in file order.
  2. Otherwise, the first window, in file order (most recently focused first), whose `commonDir` matches by `RepoKey`.
  3. Otherwise, the first window.
  4. With no windows, none.

- **`heres selection`:**
  - It checks that Heres is running before it runs git.
  - It resolves the common dir as the hook does: not a repository, or a bare one, is nil, and another git error is exit 1.
  - It prints within `sizeLimit` through `SelectionSnapshot.json(within:)`.
  - `heres selection --wait` prints within `sizeLimit` too.
- **`heres review`:**
  - It prints `reviews(in:commonDir:comments:)` with `\.unrepliedComments`, and with `--all`, `\.comments`.
  - `reviews(in:…)` leaves out every review whose picked comments are empty.
  - `takeReviewSends` takes the Sends of the reviews printed.
  - `heres review --wait` is unchanged apart from the budget below.

```swift
extension Review {
    /// The sent comments without a reply, from any Send.
    var unrepliedComments: [ReviewComment]
}

/// The reviews in `heres review`'s format: with quoted lines when `quotingLines` and they fit `limit`, else without; never dropping comments.
static func reviewsJSON(_ entries: [ReviewEntry], within limit: Int, quotingLines: Bool) throws(CLIError) -> String
```

  A review set that is over `limit` even without quoted lines prints whole.

- **`heres hook`:**
  - `hookOutput` gains `settings: AgentSettings = .defaults`.
  - With `promptHook` off, it returns nil once the input is checked. It reads no state file, runs no git and takes nothing.
  - Its limit is `min(AgentCosts.hookLimit, settings.sizeLimit)`, used wherever `hookContextLimit` was.
  - With `quotedLines` off, a review's part starts from the form without quoted lines. It then falls back to the pointer as today.
- **Help and usage:**

  ```
  heres selection [--all | --wait [--timeout <seconds>]]
  heres review [--all | --wait [--timeout <seconds>]]
  ```

  - `heres selection`'s help describes one window, the current folder's repository's most recently focused window, or any repository's when none is open, with `--all` for every window.
  - `heres review`'s help describes comments still without a reply, with `--all` for every sent comment and its reply.
- **Docs:**
  - The skill's "Reading the selection" says the output holds that one window, that `repo` names which, and that `--all` is for a window the user names in another repository.
  - The skill's "Addressing a review" says `heres review` lists comments still without a reply, `--all` lists them all, and `diffLines` may be absent: to fit, or when the user turned quoted lines off.
  - The README's Usage and `CLAUDE.md`'s command lines say the same.
  - `CLAUDE.md`'s GitCore line adds "reads and writes the agent settings file". The `heres-cli` line says the reads, the waits and the hook follow it.

## Verification

- **`swift test --filter AgentSettingsTests`:**
  - A missing file reads as nil.
  - `{"version": 1}` reads as the defaults, and each key overrides its default.
  - An unknown key is ignored.
  - Each error names its key and the file's path:
    - not JSON;
    - an array;
    - no `version`;
    - `version` 2;
    - each key with the wrong type;
    - `sizeLimit` 7.
  - Writing:
    - creates the folder;
    - merges one key and keeps the others and an unknown stored key;
    - rejects an unknown change key or `sizeLimit` 7, leaving the file's bytes unchanged.
  - A stored key that is invalid is fixed by a change to it.
  - A stored file that isn't an object makes `write` throw and `reset` succeed.
  - `reset` drops unknown keys.
  - `fileURL(besides:)` is `settings.json` in the state file's folder.
- **`swift test --filter CLITests`:**
  - Parsing:
    - `selection --all` and `review --all` parse.
    - These are usage errors naming `--all`: `selection --all --wait`, `review --all --timeout 5` and `selection --all --all`.
    - The usage and help list `--all`.
  - `selectedWindows`:
    - a match in the second window wins over another repository's first;
    - a match through a symlinked common dir;
    - no match picks the first window;
    - nil `commonDir` picks the first window;
    - `all` keeps every window in order;
    - no windows prints an empty list.
  - The existing 400-line selection test runs at 25,000. A 6,000 limit keeps the first lines within 6,000 characters.
  - `readSettings` turns a broken file into a `CLIError` naming the key.
- **`swift test --filter ReviewOutputTests`:**
  - The unreplied comments:
    - replied comments are left out, whether `addressed` or not;
    - an unreplied comment from an earlier Send is kept;
    - a review with every comment replied is left out;
    - only printed reviews' Sends are taken.
  - `reviewsJSON(within:quotingLines:)`:
    - quoted lines are kept when they fit;
    - they are dropped past the limit;
    - they are dropped when `quotingLines` is false;
    - a set over the limit without them prints whole.
- **`swift test --filter HookTests`:**
  - With `promptHook` off, a pending Send gives nil, its delivered marker stays absent and the `commonDir` closure is never called.
  - At `sizeLimit` 6,000, a large Send is within 6,000 characters.
  - At 25,000, the hook still caps at 9,000, and the existing tests pass unchanged.
  - With `quotedLines` off, a review that would fit with its lines is added without `diffLines`.
- **The whole suite:** `swift test`.
- **Without launching Heres,** `swift run heres-cli selection --all --wait` prints the usage error.

## Left to later steps

- The Settings window, the only writer of the file in normal use, is steps 3 and 4.
- The README's description of the settings is step 4.
- Restructuring the skill into a core and reference files is step 2. This step edits the current `SKILL.md`'s paragraphs in place.
