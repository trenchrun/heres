# Step 4 — Send Review to agents

## Goal

The user's review reaches the agent:
- the app gains its menu commands, and asks before unsent comments are discarded;
- `heres review` prints a repository's reviews, and `--wait` waits for the next Send Review;
- `heres hook` adds a Send Review to the next prompt;
- the skill teaches an agent to read and fix a review.

## Files affected

- `Sources/Heres/MainMenu.swift`: Edit ▸ Undo and Redo, Add Comment and Send Review to Agent; View ▸ Previous Comment and Next Comment.
- `Sources/Heres/Bridge.swift`: the command events `addComment`, `sendReview`, `previousComment` and `nextComment`.
- `Sources/Heres/RepoWindowController.swift`: the menu actions; `windowShouldClose` asks before discarding unsent comments; `unsentComments` for the app delegate.
- `Sources/Heres/AppDelegate.swift`: `applicationShouldTerminate` asks before discarding unsent comments.
- `Sources/heres-cli/CLI.swift`: the `review` command and its `--wait`; usage and help.
- `Sources/heres-cli/ReviewOutput.swift` (new): finds a repository's reviews in the state file, prints them, and takes their Sends.
- `Sources/heres-cli/SendWait.swift`: the wait, generalized to any Send it is told to take.
- `Sources/heres-cli/Hook.swift`: Send Reviews in the prompt's context.
- Tests:
  - `Tests/CLITests/CLITests.swift`;
  - `Tests/CLITests/ReviewOutputTests.swift` (new);
  - `Tests/CLITests/WaitTests.swift`;
  - `Tests/CLITests/HookTests.swift`.
- `skills/heres/SKILL.md`, `README.md`, `CLAUDE.md`.

## Change surface

### Menus and events

- **Edit menu:**
  - Undo (⌘Z, `undo:`) and Redo (⇧⌘Z, `redo:`) come first, then a separator. WKWebView answers both for its text fields.
  - Add Comment (⇧⌘K) and Send Review to Agent (⇧⌘↩) join Send Selection to Agent's group, after it.
- **View menu:** Previous Comment (⌥⌘[) and Next Comment (⌥⌘]), after Next Note.
- **Window controller:** its actions send `.addComment`, `.sendReview`, `.previousComment` and `.nextComment`. The page receives them as `{type: "command", name: …}`.

### Asking before unsent comments are discarded

- **Closing a window:** `windowShouldClose` returns true when `bridge.unsentComments` is 0. Otherwise it shows a sheet:
  - "Close this window and discard 2 unsent comments?"
  - "Discard and Close" closes the window. Cancel keeps it.
  - It returns false while the sheet shows.
- **Quitting:** `applicationShouldTerminate` returns `.terminateNow` when no window has unsent comments. Otherwise it asks once, modally:
  - "Quit Heres and discard unsent comments?", with the informative text naming each such repo and its count.
  - Quit returns `.terminateNow`, and Cancel `.terminateCancel`.

### `heres review [--wait [--timeout <seconds>]]`

```swift
case review
case waitForReview(timeout: Int)
```

- **Parsing** follows `parseSelection`: the same `--timeout` rules and messages, with "review takes only --wait and --timeout <seconds>".
- **Folders:** a folder named `review` opens as `./review`. `heres review reply` is step 5's.

```swift
/// The reviews of a repository's windows, matched by common dir, most recently focused first, with the comments `comments` picks.
static func reviews(in snapshot: SelectionSnapshot, commonDir: String, comments: (Review) -> [ReviewComment]) -> [ReviewEntry]
/// Prints `{"version": 1, "reviews": [...]}`, compact, with sorted keys and plain slashes, and not budgeted.
static func printReviews(_ entries: [ReviewEntry], to output: inout some TextOutputStream) throws(CLIError)
/// Takes the pending Send Review of each window printed; returns nothing, since printing never waits for it.
static func takeReviewSends(_ entries: [ReviewEntry], folder: URL) throws(CLIError)

struct ReviewEntry: Equatable, Encodable {   // {repo, review, comments}
    let repo: String
    let review: UUID
    let sentID: UUID?
    let comments: [ReviewComment]
}
```

- **Matching:** the repository is the current directory's, through the CLI's `Repo(".")`. Windows match when `RepoKey(root:)` of their `commonDir` equals that of the repo's common dir.
- **Comments:** each comment encodes in step 1's coded form. `sentID` isn't printed.
- **`heres review`** exits 1 with "Heres isn't running." when Heres isn't running, and with GitCore's message when the folder isn't in a work tree. Otherwise it prints every matching window's sent comments, then takes each printed window's pending Send. A window without a review isn't listed, and no review prints `{"version": 1, "reviews": []}`.
- **`--wait`:**
  - It skips the Send Reviews already in the file when it starts.
  - It takes the first new one from a matching window, and prints that window with only the comments its Send carried.
  - The timeout exits 3 with "No review was sent within <n> seconds." Heres quitting exits 1, as for `heres selection --wait`.

**The wait in `SendWait.swift`:**

```swift
/// Waits for a Send that `pending` lists after the call starts, takes it and returns its value; nil when the timeout passes first.
static func waitToTake<Value: Sendable>(
    fileURL: URL, timeout: Duration, isAppRunning: @escaping @Sendable () -> Bool, pollInterval: Duration = .seconds(1),
    pending: @escaping @Sendable (SelectionSnapshot) -> [(id: UUID, value: Value)]
) async throws(CLIError) -> Value?
```

- `waitForSend` becomes a call to `waitToTake` that lists windows' `sent`. Its behaviour and tests don't change.
- `--wait` lists matching windows' `review.sent`.

### The hook

- **Pending Send Reviews:** besides Sends, the hook takes them when they are at most 30 minutes old (`sendLifetime`), untaken, and from windows matching the session's common dir. They are taken through the same delivered markers.
- **The review's introduction:** "The user sent this review from Heres, the Git history viewer, with their prompt. Fix what each comment asks, as the heres skill describes. In `heres review`'s JSON format:"
- **The context** has a review part and a selection part, in that order, joined by a blank line. Each part has its own introduction. The order of choice is the decision:
  1. **The selection part's smallest form:** its introduction and the taken Sends' snapshot with every line dropped, or nothing without Sends.
  2. **The review part:** the first of these whose length, plus the smallest selection part and the separator, is within `hookContextLimit` (9,000):
     1. the introduction and the taken reviews' JSON, with only the comments their Sends carried;
     2. the same without `diffLines`;
     3. a pointer: "The user sent a review from Heres with <n> comments, too long to include here. Run `heres review` in <repo> to read it, then fix what each comment asks, as the heres skill describes."
  3. **The selection part** is then encoded with `json(within:)` in what is left.
- Exit codes and output shape don't change.

### Skill and docs

- **`SKILL.md`** gains a section, "Addressing a review":
  - **When a review arrives:** with the prompt, introduced as a review from Heres; from `heres review`, run when the user refers to their review in Heres; or from `heres review --wait`.
  - **Waiting:** when the user will review in Heres, tell them to press Send Review (⇧⌘↩) when ready, and run `heres review --wait` in the background, as for the selection's wait.
  - **The fields:**
    - `review`: the id;
    - each comment's `number`;
    - its place, as a note's: `commit`, `uncommitted` or `base`, then `file` and `lines` with their `side`;
    - `diffLines`: the lines the user saw, as `heres selection` reports lines;
    - `text`;
    - and `reply`, once given.
  - **How to fix:**
    - Fix what each comment asks.
    - Line numbers on the working tree are as of the comment, so find the lines by `diffLines`' text.
    - Don't commit the work under review unless asked: comments on uncommitted lines go outdated once the lines are committed.
  - **Limits:** a review lives in its window only, and the user may close it.
- **`README.md`:** `heres review` in Usage, the Send Review and Add Comment commands, and the prompt hook delivering reviews too.
- **`CLAUDE.md`:**
  - **Commands:** after `heres selection --wait`, add "Print the reviews sent from the current directory's repo, or wait for the next Send Review (⇧⌘↩): `heres review [--wait [--timeout <seconds>]]`".
  - **Commands:** the `heres hook` line reads "…which adds a Send or a Send Review for the session's repository to the prompt".
  - **Architecture:** the `Sources/heres-cli` bullet adds "`heres review` prints a repository's reviews from the state file and takes their Sends, and `--wait` waits for one".

## Verification

Tests first, following the `tdd` skill. Run `swift test`.

- **`CLITests`:**
  - `review`, `review --wait`, and `--timeout` rules and messages;
  - extra arguments rejected;
  - `./review` opens a folder;
  - the usage and help mention `heres review`.
- **`ReviewOutputTests`:**
  - matching by common dir across two worktrees' windows, and another repository left out;
  - windows without a review left out;
  - the printed JSON;
  - taking marks pending Sends, and a second `heres review` prints them again but takes nothing new.
- **`WaitTests`:**
  - `waitForSend`'s existing tests pass unchanged;
  - the wait for a review skips a Send Review present at the start, takes a new one from a matching window, ignores another repository's, and returns only the Send's comments.
- **`HookTests`:**
  - a Send Review delivered once and introduced as a review;
  - expired and other-repository ones left out;
  - each of the three review forms chosen at the right size;
  - a review beside a Send, with the Send's lines dropped to fit;
  - the context never past 9,000 characters.

**Launches,** each asked for first, of `scripts/build.sh` then `open build/Heres.app` on a scratch repo with uncommitted changes:
- **Shortcuts:** ⇧⌘K, ⇧⌘↩, ⌥⌘[ and ⌥⌘] with focus in the log, the diff, the search field and the comment editor. Undo and Redo in the editor and the search field. A shortcut a field swallows is handled by the page, as ⌘↩ is.
- **Delivery:**
  - A Send Review returns a running `heres review --wait` with its comments.
  - Fed a hook input from the repo, the built command adds a review once.
  - `heres review` prints the review.
- **Asking:** with a draft, ⌘W asks, and Cancel keeps the window. ⌘Q asks and names the repo. Without drafts, neither asks.

Finally, review the skill text for accuracy against the built command.
