# Step 3 — Repository menu, docs and the real-app check

## Goal

Fetch and Pull get a Repository menu with shortcuts. The user-facing docs say exactly what gitview writes. The feature is then checked end to end in the built app, against real remotes and credentials.

## Files affected

| File | Change |
|---|---|
| `Sources/gitview/MainMenu.swift` | a Repository menu between View and Window: Fetch (⇧⌘F) and Pull (⇧⌘P) |
| `Sources/gitview/RepoWindowController.swift` | the two menu actions, sending the page its commands |
| `Sources/gitview/Bridge.swift` | `Event` cases for the two commands |
| `README.md` | description and "How it works" restated; Fetch and Pull mentioned |
| `skills/gitview/SKILL.md` | the read-only statements restated |
| `feature-plans/public-release/summary.md`, `step1.md`, `step3.md`, `step4.md`, `step5.md` | the product description without "read-only", while that plan hasn't run |

## Change surface

### Menu and events

```swift
@objc func fetchRemotes(_ sender: Any?)   // RepoWindowController: sends the page the fetch command
@objc func pullBranch(_ sender: Any?)     // RepoWindowController: sends the page the pull command

menu.addItem(withTitle: "Fetch", action: #selector(RepoWindowController.fetchRemotes(_:)), keyEquivalent: "F")
```

- The items reach the key window's controller through the responder chain, like View › Refresh, so AppKit disables them when no repo window is key.
- `Bridge.Event` gains `fetch` and `pull`, sent as `{ type: 'command', name: 'fetch' }` and `{ type: 'command', name: 'pull' }`. Step 2's page already handles these and shows the reason when the action is unavailable, so the menu doesn't track availability.

### Wording

The product is "a history viewer for Git". Where the docs said read-only, they now say what writes: only Fetch (remote-tracking refs, tags and objects) and a fast-forward-only Pull of the checked-out branch, and only when the user clicks them or uses their menu commands.

- **README**
  - Line 3: drop "read-only".
  - "How it works": replace "a fixed set of read-only git commands … It never writes to a repo" with the statement above.
  - The CLI paragraph: "the same git layer" instead of "the same read-only git layer".
  - Mention the Fetch and Pull buttons and their shortcuts where the README describes using the app.
- **`skills/gitview/SKILL.md`**
  - The opening line describes "a macOS viewer for a repo's committed history".
  - The notes say gitview shows committed history only, not uncommitted changes.
  - They also say its only writes are the user's own Fetch and Pull, and that the `gitview` command neither fetches nor pulls.
- **`public-release` plan, while it hasn't run**
  - "Kleio, a read-only history viewer for Git" becomes "Kleio, a history viewer for Git" (summary scope, step 1).
  - Step 3's README line and its bullet "read-only: never writes, locks or fetches" follow the statement above.
  - Step 4's repo description becomes "A history viewer for Git on macOS".
  - Step 5's formula `desc` becomes "History viewer for Git".
  - If `public-release` has already run, apply the same wording to the renamed README and skill instead. Ask the user before changing the GitHub repo description, which is outward-facing.

## Verification

- `swift test` passes; the menu has no unit tests, as with the existing menus.
- `scripts/build.sh` builds without warnings.
- **Real-app check.** Ask before each launch (`CLAUDE.md`). Use scratch clones in the scratchpad only, never the user's working repos.
  1. Clone this repo from its `origin` URL (it uses an ssh host alias) into the scratchpad, then reset its `main` back two commits.
     - Open the clone: the indicator shows `origin/main ↓2` and Pull reads `Pull ↓2`, emphasised.
  2. Delete `refs/remotes/origin/main` in the clone (`git update-ref -d`).
     - After the refresh, the indicator shows the upstream as gone, and Pull is disabled with that reason.
     - Repository › Fetch (⇧⌘F) shows "Fetching…", then a notice with 1 new branch, and the indicator returns to `↓2`.
     - This proves ssh, the host alias and the agent work from the app.
  3. Reset back two commits again, and edit a file one of those commits changes.
     - Pull (⇧⌘P) shows git's refusal listing that file, with line breaks kept. The edit is untouched.
     - Discard the edit and Pull again: `main` fast-forwards, and the notice names both hashes.
  4. Commit locally after resetting back one commit: the branch has diverged, so Pull is disabled with the diverged reason. ⇧⌘P shows that reason.
  5. Set the clone's `origin` URL to an unreachable ssh host (`git@nonexistent.invalid:x/y.git`). Fetch shows git's error within seconds, with no hang and no prompt.
  6. Optional, if a repo using Git LFS with a remote is at hand: in a scratch clone reset behind a commit that changes an LFS file, Pull leaves the file's real content in the working tree, not a pointer. This proves the PATH reaches `git-lfs`.
- **Doc review:** `git grep -n -i "read-only"` shows no product description claiming gitview is read-only. Mentions of read requests being read-only stay.
