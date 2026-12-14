# Step 9 — Opening a folder without git, Start tracking, and stopping

## Goal

Opening a folder that isn't in a git repository asks whether Heres should keep versions of it, or start tracking it with git. A history's window offers Start Tracking This Folder… and Stop Keeping Versions…. Opening a folder that already has a history opens it directly.

## Files affected

- `Sources/Heres/FolderOpening.swift` (new): the rule deciding what opening a folder does, and the question's texts' keys.
- `Sources/Heres/AppDelegate.swift`: opening through the rule, with the histories folder; the question, the size refusal, creating a history, and Start Tracking from the question.
- `Sources/Heres/RepoWindowController.swift`: closes a history's window after Start tracking or Stop, and opens the new repository's window.
- `Sources/Heres/VersionKeeper.swift`: watches a new history, stops watching a deleted one, and moves a folder from its history to `versions.json` on Start tracking.
- `Sources/Heres/MainMenu.swift`: Repository ▸ Start Tracking This Folder… and Stop Keeping Versions…, shown only for a history's window, which hides Keep Versions of This Folder.
- `Sources/Heres/AppWords.swift`: the question, the refusal and the two sheets in both vocabularies.
- `Tests/AppTests/FolderOpeningTests.swift` (new), `Tests/AppTests/AppWordsTests.swift`, `Tests/AppTests/VersionKeeperTests.swift`.
- `README.md`, `docs/settings.md`: folders without git, and Start tracking.
- `CLAUDE.md`: the Heres line.

## Change surface

**The rule, pure:**

```swift
enum FolderOpening: Equatable {
    case repository, history, ask, notAFolder
    /// What opening a folder does, from `GitClient.open`'s outcome and whether a history exists for it.
    static func decide(openError: GitError?, hasHistory: Bool, isFolder: Bool) -> FolderOpening
}
```

- **A repository** opens as today.
- **A folder with a history,** or inside one, opens it.
- **A folder outside any repository and history** asks.
- **Anything else** shows today's failure. This covers a bare repository, missing git, and a file.

**The question,** an alert in the vocabulary of the app's default mode:

- **Message:** "Keep versions of “<name>”?"
- **Informative text:** Heres can keep a version of this folder each time its files settle, in its own folder, without changing anything in yours. Start Tracking creates a hidden `.git` folder in it instead, which agents and GitHub can use.
- **Buttons:** Keep Versions, Start Tracking with Git…, Cancel.

What each answer does:

- **Keep Versions** runs `FolderHistory.create` and opens the window. `folderTooBig` shows an alert with its message, and nothing is kept.
- **Start Tracking with Git…** asks in a sheet, then runs `git init` (step 3's `initRepository`, with the user's default branch, else `main`) and opens the repository. It keeps versions of it when the app's default mode has `keptVersions` on.
- **Cancel** does nothing.

**A history's window:**

- **Repository ▸ Start Tracking This Folder…**
  - Its sheet says that a hidden `.git` folder will be created in the folder, and that the versions so far come along.
  - Start runs `startTracking()`. The keeper then stops watching the history, and the new repository is added to `versions.json`.
  - The window closes, and the repository's window opens.
- **Repository ▸ Stop Keeping Versions…**
  - Its sheet says that Heres deletes the folder's versions, with their count, and that the folder itself doesn't change.
  - Stop and Delete runs `deleteHistory()`, and the window closes.
- **Failures** show in an alert with git's message, and leave the history as it was.

## Verification

Write the tests first. `swift test --filter FolderOpeningTests`, `--filter AppWordsTests` and `--filter VersionKeeperTests`; then `swift test` and `scripts/build.sh debug`.

- **`FolderOpening.decide`:**
  - a repository;
  - a folder with a history, and one inside it;
  - a plain folder;
  - a bare repository;
  - a file;
  - missing developer tools.
- **`AppWords`:** the question, the refusal and both sheets in both vocabularies, with no git term in plain words except "git" in Start Tracking with Git, which names the tool.
- **`VersionKeeper`:**
  - a new history is watched, and records after an edit;
  - after Start tracking, the repository is in `versions.json` and the history is gone;
  - after Stop, nothing is watched.
- **Launch, asked first** (`open build/Heres.app`, then File ▸ Open on a scratch folder without git in the scratchpad):
  1. Keep Versions opens the timeline with the first version.
  2. An edit becomes a version after a minute.
  3. Start Tracking This Folder… gives a repository window with the same versions, and the scratch folder now holds `.git`.
  4. Opening a second scratch folder, then Stop Keeping Versions… deletes its history in `~/Library/Application Support/io.github.trenchrun.heres/Versions/`.
