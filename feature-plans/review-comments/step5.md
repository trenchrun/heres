# Step 5 — Replies from agents

## Goal

The agent answers each comment with `heres review reply`. The replies reach the review's window without bringing Heres forward, and the cards show them as step 3 draws them. This closes the loop.

## Files affected

- `Sources/heres-cli/RepliesInput.swift` (new): decodes `heres review reply`'s input and checks it against the state file.
- `Sources/heres-cli/CLI.swift`: the `review reply` command (parsing, running, usage and help) and posting the replies.
- `Sources/Heres/AppDelegate.swift`: the `replies` route, the alert when the review's window is closed, and removing `replies/` at quit.
- `Sources/Heres/RepoWindowController.swift`: `showReplies(_:)`.
- `Tests/CLITests/RepliesInputTests.swift` (new), `Tests/CLITests/CLITests.swift`.
- `skills/heres/SKILL.md`, `README.md`, `CLAUDE.md`.

## Change surface

### `heres review reply [<file> | -]`

```swift
/// nil and "-" read stdin.
case reviewReply(file: String?)
```

- **Parsing:** `review reply` takes at most one argument, a file or `-`.
  - A second argument is the usage error "review reply takes one file, or - for stdin".
  - Any option other than `-h`/`--help` is a usage error. `heres review reply` doesn't take `--background`: it never brings Heres forward.

```swift
/// `heres review reply`'s input as typed, every field checked.
struct RepliesInput: Equatable {
    let review: UUID
    let replies: [ReviewReplies.Reply]
}

extension CLI {
    /// Decodes the input; throws naming the place of the first mistake, such as `replies[1].text`.
    static func decodeReplies(_ data: Data) throws(NotesInputError) -> RepliesInput
    /// Finds the window holding the review and checks each reply names a comment it sent; returns the window's repo.
    static func checkReplies(_ input: RepliesInput, in snapshot: SelectionSnapshot) throws(CLIError) -> String
}
```

**The input:**
- It is read as `heres notes` reads its input, through `readNotesInput`, with its 1 MiB limit and its terminal check. That check's message names `heres review reply`.
- `{"review": "<id>", "replies": [{"comment": <number>, "text": "…", "addressed": true | false}]}`:
  - `review` is a UUID string, in either case.
  - It has 1 to 100 replies, to distinct comments.
  - `comment` is a whole number, at least 1.
  - `text` follows `Note.checkText`.
  - `addressed` is a boolean and required.
  - Unknown keys are rejected at both levels.
- Mistakes exit 2, prefixed with the file name or "stdin", without the usage, as `heres notes`' are.

**The checks:** each of these exits 1.
- Heres isn't running: "Heres isn't running."
- No window's `review.id` is the input's: "The review <id> isn't open in Heres; the user may have closed it."
- A reply names a number the review hasn't sent: "replies[<i>].comment: <n> isn't a comment sent in review <id>."

**The handoff:**
1. It builds `ReviewReplies` and writes it to `ReviewReplies.folder(besides: SelectionSnapshot.fileURL)`.
2. It opens `OpenTarget(folder: <the window's repo>, commit: nil, file: nil, replies: id, background: true)`'s URL, with `activates: false`.
3. When the open fails, it discards the file and exits 1, as `postNotes` does.

### App

```swift
/// Hands an agent's replies to the page, without showing the window.
func showReplies(_ replies: ReviewReplies)
```

- **`AppDelegate.open(_:)`** handles a target with `replies` before it opens any client:
  1. It takes the file with `ReviewReplies.take`. A failure shows the alert "Heres can't show your agent's replies." with the error.
  2. It finds the window by `RepoKey(root: target.folder.path)` and calls `showReplies`. That neither activates Heres, orders the window, nor navigates.
  3. With no window for that repo, it shows the same alert with "The review's window is closed."
- **`showReplies`** calls step 1's `bridge.queueReplies`.
- **At quit,** `applicationWillTerminate` removes the `replies/` folder with `ReviewReplies.removeFolder`, as it does `notes/`, logging a failure.

### Skill and docs

- **`SKILL.md`:** "Addressing a review" gains replying:
  - Reply to each comment as soon as it is done, so the user sees progress, through a quoted heredoc, as for notes:
    ```sh
    heres review reply <<'EOF'
    {"review": "<the review's id>", "replies": [{"comment": 3, "text": "Renamed it to `total`.", "addressed": true}]}
    EOF
    ```
  - Set `addressed` to true when the code changed as asked. Set it to false, with the answer in `text`, for a question, a disagreement, or a change not made.
  - Use one short paragraph, in notes' Markdown subset. A later reply to the same comment replaces the earlier one.
  - Reply only to comments in the review you received.
  - Errors gain:
    - exit 2 names the place in the input to fix;
    - "isn't open in Heres" means the user closed the review, so tell them instead of retrying;
    - "isn't a comment sent" means the number is wrong.
- **`README.md`:** `heres review reply` in Usage, and the reply flow in a sentence.
- **`CLAUDE.md`:**
  - **Commands:** after the `heres review` line, add "Reply to a review's comments: `heres review reply [<file> | -]`, reading `{"review", "replies": [{"comment", "text", "addressed"}]}` as JSON from the file or stdin; the window shows each reply on its comment, without coming to the front".
  - **Architecture:** the `Sources/heres-cli` bullet adds "`heres review reply` checks replies against the state file, writes them to Application Support and hands the app a `heres://open` URL naming them".

## Verification

Tests first, following the `tdd` skill.

- `swift test`:
  - **`RepliesInputTests`:**
    - each rule, accepted at its limit and rejected past it, with its place named;
    - unknown keys, and a lowercase review id accepted;
    - against a state file: Heres' window found, the review missing, a number not sent, and the window's repo returned.
  - **`CLITests`:**
    - `review reply` with no argument, a file, `-`, two arguments and an option;
    - the help names it.
- `swift run heres-cli review reply` on bad input from stdin (invalid JSON, a missing `addressed`, an unknown key): each exits 2 with its place.

**Launches,** each asked for first, of `scripts/build.sh` and `open build/Heres.app` on a scratch repo:
- **Delivery:** send a review of two comments, then from a terminal in front of Heres reply to each with `heres review reply`. The cards show Addressed and Answered, the reply notice appears, and Terminal stays in front. `heres review` then prints both replies.
- **A closed review:** close the review and reply again. The command exits 1 with "isn't open in Heres".
- **A closed window:** with a replies file written by hand into `replies/`, and the window closed, open its `heres://open?repo=…&replies=<UUID>` URL. The alert appears and no window opens.
- **Quit:** after quitting, `replies/` is gone.

Finally, review the skill text against the built command.
