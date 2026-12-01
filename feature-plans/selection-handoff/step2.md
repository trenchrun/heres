# Step 2: `heres selection --wait`

## Goal

`heres selection --wait [--timeout <seconds>]` blocks until the user sends a selection from any Heres window after the call starts. It takes that Send, so no other reader delivers it again, and prints the window as sent.

`heres selection` and `--wait` print compact JSON of at most 25,000 characters, which fits Claude Code's default Bash output limit of 30,000. The skill, the README and `CLAUDE.md` document both, along with step 1's Send command.

## Files affected

- `Sources/GitCore/SelectionSnapshot.swift`: `SelectionReport.prefix(lines:)`, and encoding a snapshot within a character limit.
- `Sources/heres-cli/CLI.swift`: parsing, the new command's run, exit 3, budgeted printing, the usage and help text.
- `Sources/heres-cli/SendWait.swift` (new): taking a Send through its delivered marker, and waiting for a Send.
- `Tests/GitCoreTests/SelectionSnapshotTests.swift`: trimming and budgeted encoding.
- `Tests/CLITests/CLITests.swift`: parsing tests, and printing tests.
- `Tests/CLITests/WaitTests.swift` (new): taking and waiting tests.
- `skills/heres/SKILL.md`: waiting for a Send, and exit 3.
- `README.md`: the Send command and `--wait`.
- `CLAUDE.md`: the `heres selection` command line and the `Sources/heres-cli` entry. Earlier plans' steps kept both current; its rules say to update decisions recorded there.

## Change surface

### Command line

```swift
enum CLICommand: Equatable {
    case open(OpenArguments, background: Bool)
    case link(OpenArguments)
    case selection
    case waitForSend(timeout: Int)
    case help
}
```

- `selection` alone parses to `.selection`, as today.
- `selection --wait` parses to `.waitForSend(timeout: 600)`. `selection --wait --timeout <seconds>` takes the given timeout, with the two options in either order.
- Usage errors, exit 2:
  - `--timeout` without `--wait`.
  - A timeout that isn't a whole number from 1 to 3600: "--timeout expects whole seconds from 1 to 3600".
  - A missing value, or a repeated option.
  - Any other argument after `selection`.
- The usage line reads `heres selection [--wait [--timeout <seconds>]]`.
- The help says that `--wait` waits for the next selection sent from Heres with Edit ▸ Send Selection to Agent (⌘↩) and prints it. It also says it gives up after `--timeout` seconds, 600 by default, with exit status 3.

### Taking a Send

```swift
extension CLI {
    /// Marks a Send delivered; true when this call is the first to, false when it was already delivered.
    static func takeSend(_ id: UUID, folder: URL) throws(CLIError) -> Bool
}

let taken = try CLI.takeSend(sent.id, folder: SelectionSnapshot.deliveredFolder(besides: SelectionSnapshot.fileURL))
```

- It creates the folder when missing, then the empty file `<folder>/<id.uuidString>` with `O_CREAT | O_EXCL`. An existing file returns false.
- Any other failure throws "The delivered folder <path> can't be written: <reason>".
- Step 3's hook takes Sends through it too.

### Waiting

```swift
extension CLI {
    /// Waits for a Send made after the call starts, takes it and returns its window as sent; nil when the timeout passes first.
    static func waitForSend(
        fileURL: URL, timeout: Duration, isAppRunning: @escaping @Sendable () -> Bool, pollInterval: Duration = .seconds(1)
    ) async throws(CLIError) -> WindowSelection?
}
```

The rule:
1. When `isAppRunning()` is false, throw "Heres isn't running."
2. Read the snapshot. A missing file reads as no windows, as in `printSelection`. The ids of every window's `sent` are the baseline: Sends made before the call.
3. Watch the state file's folder with a kqueue `DispatchSource` for write, delete and rename events. Then read the snapshot once more, so a Send made between steps 2 and 3 isn't missed.
   - A folder that can't be opened throws "The selection folder <path> can't be watched: <reason>".
4. On each folder event, and every `pollInterval`:
   1. When `isAppRunning()` is false, throw "Heres quit." This catches a crash, which leaves the file in place.
   2. Read the snapshot. An unreadable file throws the error `printSelection` throws.
   3. Go through the windows in file order, looking at each `sent` whose id isn't in the baseline. Take it with `takeSend`.
      - If this call took it, return `WindowSelection(repo:report:)` with the window's repo and the Send's report. The return carries the report as sent, not the window's current one, and no `commonDir` or `sent`.
      - If another reader already took it, add its id to the baseline and go on.
5. When the timeout passes, return nil.

### Printed output (GitCore)

```swift
extension SelectionReport {
    /// The report with only its first `count` lines, marked truncated when any were dropped.
    public func prefix(lines count: Int) -> SelectionReport
}

extension SelectionSnapshot {
    /// Compact JSON with sorted keys and plain slashes, within `limit` UTF-16 code units, dropping lines from the end of the last window first.
    public func json(within limit: Int) throws -> String
}

print(try snapshot.printed.json(within: CLI.outputLimit))
```

- **Trimming:** while the encoding is over `limit`, drop the last line of the last window that still has lines, and set that window's `truncated`, as `prefix(lines:)` does.
  - Windows are most recently focused first, so the window an agent uses keeps its lines longest.
  - With no lines left, the encoding is returned as it is.
- **Cost:** the result is the same as dropping lines one at a time. Work it out by measuring lines, not by re-encoding the whole snapshot for every dropped line: with many windows that's up to thousands of encodings.
- **The CLI's budget:** `static let outputLimit = 25_000` in `CLI`. `printSelection` prints `snapshot.printed.json(within: outputLimit)` and a newline, in place of today's pretty encoding.
- Step 3's hook uses `json(within:)` with its own budget.

### Running it

- **A window returned:** print `SelectionSnapshot(windows: [window])` as `printSelection` prints, and exit 0.
- **nil:** print "heres: No selection was sent within <n> seconds." on stderr, and exit 3.
- **An error:** exit 1, as the other commands do.
- `isAppRunning` checks `NSRunningApplication` for `AppIdentity.bundleID`, as `selection` does.

### Skill (`skills/heres/SKILL.md`)

- **Description:** also loads the skill to wait for a selection the user will send from Heres.
- **Waiting for a Send,** a new part of Reading the selection:
  - Use `heres selection --wait` when the user will pick something in Heres for you, for example "wait while I select the lines".
  - Before running it, tell the user to press ⌘↩ (Edit ▸ Send Selection to Agent) when ready.
  - It prints `{"version": 1, "windows": [...]}` with the one window that sent, with the same fields as `heres selection`, as they were when the user pressed Send.
  - It can take minutes. Run it in the background when the shell tool reports back when the command ends, as Claude Code's `run_in_background` does.
  - `--timeout <seconds>` gives up sooner, 600 seconds by default.
- **`truncated`:** it is also set when lines were left out to keep the output under 25,000 characters. Read the rest with git, as the section already says.
- **Errors:** exit 3 means nothing was sent before the timeout. Ask the user instead of waiting again unprompted. "Heres quit." is handled like "Heres isn't running.".

### Docs

- **`README.md`:**
  - The usage block gains `heres selection [--wait [--timeout <seconds>]]`.
  - A bullet says that Edit ▸ Send Selection to Agent (⌘↩) sends the window's selection to an agent waiting with `heres selection --wait`. The wait prints it once, takes no Send made before it started, and gives up after the timeout with exit status 3.
  - The `heres selection` bullet says that both print compact JSON. A long selection leaves out its last lines to stay under 25,000 characters, and sets `truncated`.
- **`CLAUDE.md`:**
  - The selection command line gains `heres selection --wait [--timeout <seconds>]`: waits for the next selection the user sends (⌘↩) and prints it.
  - The `Sources/heres-cli` entry says that `--wait` waits for a Send in the state file and marks it delivered.

## Verification

**Tests to add,** in Swift Testing, on temporary folders. A test writes snapshots as the app does: encoded `SelectionSnapshot`s, written atomically. Each wait test runs under a second, with a timeout of at most 500 ms and a `pollInterval` of 50 ms.
- **Parsing:**
  - `--wait` defaults to 600, and `--timeout` works on either side of `--wait`.
  - These are usage errors: `--timeout` without `--wait`, `0`, `3601`, `x`, a missing value, and `--wait` given twice.
- **`takeSend`:** the first call returns true and the second false, and it creates a missing folder.
- **`waitForSend`:**
  - A Send written after the wait starts is returned with the Send's report, not the window's current one. Afterwards, `takeSend` for its id returns false.
  - A Send that is in the file when the wait starts is ignored: the wait returns nil at its timeout.
  - A new Send that is already taken is skipped, and a later Send is returned.
  - With the app not running at the start, it throws "Heres isn't running.".
  - When `isAppRunning` turns false during the wait, it throws "Heres quit.".
  - A missing state folder throws the error naming the folder.
- **`SelectionSnapshotTests`:**
  - `prefix(lines:)` with fewer lines than the report has keeps the first ones and is truncated. With at least as many, the report is unchanged.
  - Under its limit, `json(within:)` gives the whole compact encoding.
  - Over its limit, it fits within the limit. The last window loses lines before the first one does, the kept lines stay in order, and a trimmed window is marked `truncated`.
  - A snapshot over its limit even with no lines left is returned with every line dropped.
- **`PrintSelectionTests`:**
  - A valid file prints as compact JSON on one line, with sorted keys and plain slashes.
  - A 400-line selection with long lines prints within 25,000 characters, its first lines kept and `truncated` set.

**Tests retired:** `PrintSelectionTests.aValidFilePrintsPrettyWithSortedKeysAndPlainSlashes`. It checks the pretty format, which this step redesigns as compact output; the compact-format test above replaces it.

**Commands:** `swift test`.

**Launch,** asked first: `scripts/build.sh debug`, then `build/Heres.app` on this repo. Run the build's own command, `build/Heres.app/Contents/Helpers/heres`, from this repo. Quit Heres afterwards.
1. Run `selection --wait` in the background. The user selects diff lines and presses ⌘↩: it prints that window with those lines and exits 0. Run it again: that Send isn't returned again, and it waits.
2. Quit Heres during a wait: it exits 1 with "Heres quit." within about a second.
3. With Heres running and nothing sent, `selection --wait --timeout 2` exits 3 after 2 seconds.
4. Select a long diff's lines (several hundred). `selection` prints one line of at most 25,000 characters, with `truncated` true and `repo` and `parent` present.

**Skill review:** compare `skills/heres/SKILL.md` with the summary's Scope items for `--wait`.
