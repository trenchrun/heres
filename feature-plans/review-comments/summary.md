# Review comments — plan summary

## Goal

The user reviews an agent's work in Heres and sends the review back. They comment on diff lines or files, and Send Review sends the new comments as one batch. The agent fixes what each comment asks and replies to each, marking it addressed. Replies appear on the comments' cards while the diff refreshes.

## Scope

- **A review:**
  - One per window. It starts with the first comment and lasts until the user closes it or the window closes. It is kept only in the window and the state file, which is deleted at quit.
  - It holds up to 100 comments. A new `heres notes` set leaves it as it is, and so does opening a target.
- **A comment** is on what the window shows, as a note is (`NoteAnchor`): a commit compared with its first parent, the uncommitted changes, or a range. It is always on a file in it, and optionally on lines in the file's diff. It holds:
  - its text, in the Markdown subset notes use: 1 to 2,000 UTF-16 code units, not blank;
  - with lines, the selected diff lines as `heres selection` reports them (`kind`, `old`, `new`, `text`), at most 400;
  - once sent, its number and the agent's latest reply. Numbers count from 1 in the order sent. A reply has text and whether the comment was addressed.
- **Writing a comment:**
  - Edit ▸ Add Comment (⇧⌘K), or the Comment button in the diff header, opens an editor:
    - under the selected lines, which must all be in one hunk;
    - or at the top of the diff for a comment on the file, when no lines are selected.
  - The lines' side:
    - in the split layout, the side of the column holding the selection;
    - in the unified layout, `new` when any selected line has a new line number, else `old`.
    - The lines run from the first to the last of that side's numbers.
  - A notice refuses it when:
    - no file is shown;
    - the selected lines span hunks, or number over 400;
    - a commit is shown against a parent other than its first;
    - the review holds 100 comments;
    - or another editor holds text.
  - **The editor:** Save (⌘↩) and Cancel. Esc cancels when the text is empty or unchanged. One editor is open at a time, and it keeps its text, focus and caret when the diff redraws.
  - A saved comment is a draft. Drafts can be edited or deleted until they are sent. Sent comments are fixed.
- **Cards:**
  - Comments show as cards beside notes, placed by the same rules: under their last line, at the top of the diff, or in the details pane for a file the shown changes don't list.
  - A card shows:
    - "Comment 3", or "Draft" before it is sent;
    - where it is, such as "Lines 40–42" or "File";
    - its text;
    - its state: Draft, Sent, Addressed, or Answered (replied to without being addressed);
    - and an Outdated badge beside the state when its lines changed.
  - The agent's reply shows under the text.
  - The selected lines are quoted in the card when it isn't under them.
- **Following lines,** each time a comment's diff is drawn. Comments on a commit or a commit range never move, since their diffs don't change.
  1. **In place:** the comment's side, at its line numbers, shows its quoted lines' text.
  2. **Moved:** otherwise, the card goes to a run of consecutive lines in one hunk with the same text on the same side. The run starting nearest to the comment's first line wins, the earlier one on a tie. The card's label shows the current numbers.
  3. **Outdated:** otherwise, the card goes at the top of the diff, labelled Outdated, with its quoted lines.

  The comment keeps the lines it was written on. The agent receives those.
- **The review bar** sits below the notes bar while the window has a review. It has:
  - the title "Your review";
  - the position, such as "2 of 5", with previous and next buttons;
  - counts, such as "2 drafts · 3 sent · 1 addressed";
  - Send Review, labelled with the number of drafts, such as "Send 2 comments", and enabled while there are drafts;
  - and a close button. With drafts, closing first asks in the bar: "Discard 2 unsent comments?" with Discard and Keep.

  Its buttons take no focus, as the notes bar's don't.
- **Stepping** goes through sent comments by number, then drafts in the order written. It uses the bar's previous and next buttons, or View ▸ Previous Comment (⌥⌘[) and Next Comment (⌥⌘]).
  - It shows the comment's place as stepping to a note does.
  - Then it selects the lines where the comment's card sits, moved or not, and scrolls to the card.
- **Send Review:** Edit ▸ Send Review to Agent (⇧⌘↩), or the bar's button.
  - It numbers the drafts after the sent comments and sends them as the window's review Send. The notice says "Review sent to your agent."
  - With an editor holding text, it says "Finish the comment you're writing first." Without drafts, it says "Write a comment to send a review."
- **State file:** `selection.json` stays version 1.
  - A window with sent comments gains `review`:
    - its UUID `id`;
    - the sent comments with their replies;
    - and `sent`: the latest Send Review's UUID `id`, its time `at`, and the numbers of the comments it carried.
  - `heres selection` leaves `review` out.
- **Delivery:** each Send Review reaches one agent, the first to take it, through the delivered markers that Sends use. That is:
  - a waiting `heres review --wait`;
  - the next prompt of a Claude Code session in the repository, through `heres hook`, within 30 minutes;
  - or `heres review`, which takes the pending Send of each review it prints.
- **`heres review [--wait [--timeout <seconds>]]`** works in the current directory's repository:
  - It prints `{"version": 1, "reviews": [{"repo", "review", "comments": [...]}]}`. That covers the windows of the repository in any of its worktrees, matched by common dir, that have a review, most recently focused first. Each lists its sent comments with their replies.
  - The output isn't limited in size. Claude Code saves Bash output over about 30,000 characters to a file, which the agent reads.
  - `--wait` waits for a Send Review made after the call starts, from a window of the repository. It prints that window with the comments that Send carried. Its timeout works as `heres selection --wait`'s: 600 seconds by default, 1 to 3600, and exit 3 when it passes.
  - It exits 1 when Heres isn't running, or the folder isn't in a work tree. A folder named `review` opens as `./review`.
- **`heres review reply [<file> | -]`:**
  - **Input:** `{"review": "<id>", "replies": [{"comment": 3, "text": "Renamed it.", "addressed": true}]}`.
    - It holds 1 to 100 replies, to distinct comments.
    - Each reply's `text` is required: not blank, at most 2,000 characters. `addressed` is required.
    - Unknown keys are rejected, and input over 1 MiB too.
    - Mistakes exit 2, naming their place, such as `replies[1].text`.
  - **Checks against the state file:** these exit 1 with a message:
    - Heres isn't running;
    - no window has that review ("isn't open in Heres");
    - or a reply names a number the review hasn't sent.
  - **Handoff:** it writes the replies to `replies/<UUID>.json` beside the state file, then opens `heres://open?repo=<the window's repo>&replies=<UUID>&background=1`.
  - **The app** hands the replies to that window without bringing Heres forward or reordering windows.
    - The page shows each reply on its card, replacing an earlier one, with a notice such as "Your agent replied to comment 3."
    - Replies to a review the user closed, or to a comment that isn't in it, get a notice saying so.
    - With no window open for the repo, the app shows an alert.
- **The hook** delivers pending Send Reviews beside Sends. A review is introduced as one, with what to do: fix what each comment asks, as the heres skill describes. Within the 9,000-character context it takes the first that fits of:
  - the review's JSON;
  - the JSON without the quoted lines;
  - or a pointer naming the review, its number of comments, and `heres review`.

  Sends use what is left, dropping lines as today.
- **Unsent comments:** closing a window or quitting Heres while there are drafts, or an editor holding text, asks first.
- **Undo:** the Edit menu gains Undo (⌘Z) and Redo (⇧⌘Z), so typing in the editor and the search field can be undone.
- **Skill and docs:**
  - The skill gains a section on addressing a review that arrives with a prompt, from `heres review` or from `--wait`:
    - fix each comment, and reply to it as soon as it is done;
    - `addressed` is true when the code changed as asked, and false with an answer otherwise;
    - the comment fields;
    - line numbers on the working tree are as of the comment, so find the lines by their quoted text;
    - don't commit work that is under review unless asked: comments on uncommitted lines go outdated once the lines are committed.
  - It also gains waiting for a review with `heres review --wait` when the user will review in Heres.
  - README and `CLAUDE.md` commands are updated. Approving this plan approves the `CLAUDE.md` edits its steps list.

## Out of scope

- Reviews that outlast the window or Heres, and several reviews per window.
- Threads: the user answering a reply, or reopening an addressed comment. They write a new comment.
- Editing or deleting sent comments, and marking comments addressed in the app.
- Comments that span hunks, comments without a file (such as an overall message), and comments on a merge compared with a parent other than its first.
- Agents posting comments. Notes are the agent's way to point.
- Pushing a review into a session without a waiting call or a prompt: `mcp-server`.
- Showing in Heres whether a review was taken.
- Marks for comments in the files pane or the log, and a list of the review's comments.
- Links to comments or reviews.
- Choosing which of several sessions in a repository receives a review: the first to take it does.

## Approach

1. **GitCore.**
   - The review types: `ReviewComment` holds a `NoteAnchor`, its quoted lines, its text, an optional number and an optional `ReviewReply`. `Review` holds an id, the comments and an optional `SentReview`. Their coded form is strict, as `NoteSet`'s is.
   - `WindowSelection` gains `review`.
   - `ReviewReplies` is the agent's replies, handed to the app as a note set is. The file handling that `NoteSet` has (write under a new UUID, take, discard, remove the folder) moves into a helper both use.
   - `OpenTarget` gains `replies`, which excludes every other parameter except `repo` and `background`.
2. **App.**
   - `SelectionStore` keeps a window's review beside its report and Send.
   - `Bridge` handles `setReview` and `sendReview`, keeps the page's count of unsent comments for the close confirmation, and queues replies. Replies accumulate until the page takes them, unlike a navigation, which replaces the one pending. A `replies` event tells the page.
3. **Page.**
   - The pure `review.js` decides:
     - a comment from the selection, with the side rule and refusals;
     - where its lines are now: in place, moved or outdated;
     - the counts, the numbering at Send and the stepping order;
     - replies applied, with what doesn't match;
     - and the bridge payloads.
   - Placement goes through `notes.js`' `notesOn`, `notesByPane` and `placeNotes`, which take any item with a note's place fields.
   - `review-view.js` draws the bar, the cards and the editor. The diff and details views place comment cards beside note cards.
4. **CLI.**
   - `heres review` reads the state file as `heres selection` does.
   - `--wait` generalizes `waitForSend` to a window's review Send.
   - `heres review reply` decodes its input as `heres notes` does, checks it against the state file, then writes and opens it.
   - The hook's context is built from parts: the review's part takes the first form that fits beside the smallest form of the Sends' part, then the Sends' part fills what is left.
5. **Fixtures.**
   - After recording, `make-fixtures` applies `ScriptedRepo.edit`, an agent's edits to the dirty working tree:
     - lines inserted above the changed lines of `src/helpers.txt`;
     - and the changed line of `src/app/main.txt` edited again.
   - It records that state's uncommitted requests, against HEAD and against the range's base, into `scripted-edited.json`.
   - The mock bridge's `?agent` acts as an agent on each `sendReview`. Three seconds later the working tree replays the edited recording, with a `worktree` event. Three seconds after that, the mock replies to each sent comment, alternating Addressed and Answered.

**Bridge contract:**
- `setReview {review: <review> | null, drafts}` → `{}`.
- `sendReview {review: <review>, sent: [<number>], drafts}` → `{}`. The app adds the Send's id and time.
- `<review>`: `{id, comments: [{number, commit?, uncommitted?, base?, file, lines?: {side, start, end}, diffLines?: [{kind, old, new, text}], text, reply?: {text, addressed}}]}`. Its comments are the sent ones. Absent fields are left out, as in a note.
- `takeReplies` → `{replies: [{review, replies: [{comment, text, addressed}]}]}`, in the order they arrived.
- Command events `addComment`, `sendReview`, `previousComment` and `nextComment`, and the event `replies`.

## Dependencies

None new. Swift 6.1.2, Node 24.9, macOS 14, git ≥ 2.31 at runtime (unchanged; checked against the installed Apple git 2.39.5). No new git commands.

Claude Code 2.1.335's documented limits (code.claude.com/docs `hooks` and `tools-reference`):
- A hook's context over 10,000 characters is saved to a file, and Claude isn't asked to read it.
- Bash output over about 30,000 characters is saved to a file. Claude gets a preview and reads the file when it needs the rest.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Lines the agent changes | Follow the quoted text, else Outdated (chosen) | — |
| How long a review lasts | The window, asking before unsent comments are discarded (chosen) | — |
| The agent's commands | `heres review`, `--wait` and `reply` (chosen) | — |
| Where a review belongs | The window. Its comments are on any place the window shows, and each shows when the window shows its place, as notes do | Users wanting a review per range |
| Notes and comments in one window | Separate: their own bars, with cards side by side. A new note set leaves the review | — |
| Places a comment can be on | Commits, the uncommitted changes and ranges, which anchors cover alike | — |
| Numbering | Given at Send, in order, so that the agent sees 1 to N without gaps. Drafts have no number | — |
| Replies to one comment | The latest replaces the earlier | Agents posting progress replies: keep a thread |
| A review too long for the hook | Its JSON, then without quoted lines, then a pointer to `heres review` | Claude Code changing its 10,000-character cap |
| `heres review`'s output size | Whole, since Claude Code saves long output to a file | Agents whose shells cut long output: a budget, as `heres selection` has |
| Which windows `heres review` reads | The current directory's repository, by common dir, as the hook matches: the agent fixes code there | — |
| `heres review` and the pending Send | Takes it, so the next prompt doesn't add it again | — |
| Limits | 100 comments in a review, 2,000 characters a comment or reply, 400 lines a comment, 100 replies an input, 1 MiB of input | Users or agents hitting them |
| `setReview` and `sendReview` size | 4 MiB once encoded; a larger review fails with a notice | — |
| Shortcuts | ⇧⌘K (as Comment in Pages and Keynote), ⇧⌘↩, ⌥⌘[ and ⌥⌘], ⌘Z and ⇧⌘Z, unused in Heres | A conflict found at launch |
| Replies and focus | Never bring Heres forward or reorder windows: the agent works while the user does | — |
| Esc in the editor | Cancels only when the text is empty or unchanged, so typed text isn't lost to a key | — |
| Replies when the window has closed since the CLI's check | An alert, as a bad link gets | — |

## Risk and rollback

- **Read-only guarantee:** unchanged. No git command is added.
- **New writes,** all in Heres' Application Support folder:
  - The app writes `review` into the state file.
  - `heres review reply` writes `replies/<UUID>.json`, which the app deletes once read. The app removes the folder at quit, as it does `notes/`.
  - Taking a Send Review creates a marker in `delivered/`.
- **Links from any source:** a web page can open `heres://open?…&replies=<UUID>`. The UUID names only a file in `replies/`, which exists only between a CLI's write and the app's read. A reply applies only to a review with the same id, and only to comments it sent.
- **Version skew:**
  - An older app opening `replies=` shows its "not a parameter this version of Heres supports" alert.
  - An older `heres` treats `heres review` as a folder named `review`.
  - The state file stays version 1, and older readers ignore `review`.
- **Size:** each write of the state file includes the window's review. That is a few kilobytes for a typical review, and at most the 4 MiB cap.
- **The editor in a refreshing diff:** a redraw could drop typed text or focus. Step 3's mock-mode review types while `?agent` refreshes the diff.
- **Cards in the diff:** comment cards share the notes' placement, so they carry the same risks: line selection and the split layout's alignment. Step 3 checks both with notes and comments on the same lines.
- **Shortcuts:** step 4 checks each at launch with focus in the log, the diff, the search field and the editor. A shortcut that a text field swallows is handled by the page, as ⌘↩ is.
- **Close confirmation:** the page reports unsent comments as they change. A ⌘W in the same instant as the first keystroke can close without asking.
- **Skill ahead of the command:** run `scripts/install.sh` after merging.
- **Stored state:** none.
- **Rollback:** revert the steps' commits. Nothing to migrate. A reverted app leaves unread replies files in Application Support, where they do nothing.

## Step index

Expected size: about 3,000 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | GitCore and app state: `ReviewComment`, `Review` and `SentReview` with their coded form and limits; `WindowSelection.review` and its printing; `ReviewReplies` with the handoff file helper shared with `NoteSet`; `OpenTarget.replies`; the `setReview`, `sendReview` and `takeReplies` requests and replies; `SelectionStore` reviews; `Bridge` handling, the unsent count, the replies queue and event | — | `swift test`: validation and rejections, coding round trips and older files, printed output, the replies file written and taken once, URL reading and writing, request decoding and the size cap, store writes keeping report, Send and review |
| 2 | The page's data: `review.js`, placing comments through `notes.js`; `ScriptedRepo.edit` and `scripted-edited.json` from `make-fixtures`; the mock bridge's review requests and `?agent` | 1 | `swift run make-fixtures` (`scripted.json` and `scripted-notes.json` unchanged); `node --test`, including following lines on the recorded pair of states |
| 3 | The review in the page: comment cards in the diff and details panes, the editor, the review bar, Add Comment, Send Review, stepping, replies applied, notices, the `addComment`, `sendReview`, `previousComment`, `nextComment` and `replies` events | 2 | `node --test`; mock-mode review in Safari of each state on `?mock&agent`, with notes on the same lines on `?mock&notes&agent` |
| 4 | Send Review to agents: Edit ▸ Add Comment, Send Review to Agent, Undo and Redo; View ▸ Previous and Next Comment; asking before closing or quitting with unsent comments; `heres review` and `--wait`; reviews in `heres hook`; help; skill, README and `CLAUDE.md` | 1, 3 | `swift test` (parsing, printing and taking, the wait, the hook's forms within its budget); launches, asked first: shortcuts from each focus, a Send Review reaching `--wait` and a hook input once, the close and quit questions; skill review |
| 5 | Replies from agents: `heres review reply` (input, checks, writing and opening, help); the app's replies route, the alert without a window, removing `replies/` at quit; skill, README and `CLAUDE.md` | 4 | `swift test` (input decoding and errors, checks against a state file); `swift run heres-cli review reply` on bad input; launches, asked first: replies on a scratch repo's review, in the background, to a closed review and to a closed window; skill review |
