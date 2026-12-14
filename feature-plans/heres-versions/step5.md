# Step 5 — The keeper in the app

## Goal

While Heres runs, it records versions of every kept folder's worktrees when their files settle, when a Claude Code turn ends, and at launch, then deletes what retention doesn't keep. A repository is turned on and off from the Repository menu, after a sheet. The timeline shows nothing new until step 7.

## Files affected

- `Sources/Heres/VersionKeeper.swift` (new): watchers, timers, triggers, recording, retention and failures.
- `Sources/Heres/AgentStatusStore.swift`: reports the worktrees whose sessions left the working state, and whether a session works in one.
- `Sources/Heres/AppDelegate.swift`: creates the keeper, starts it at launch once git is found, and tells it of turns.
- `Sources/Heres/Bridge.swift`: the `keptVersions` and `setKeptVersions` requests, the sheets, the `keptVersionsChanged` event, and actions' start and end.
- `Sources/GitCore/BridgeRequest.swift`: the two request kinds.
- `Sources/Heres/MainMenu.swift`: Repository ▸ Keep Versions of This Folder, checkable, shown while the window's mode has `keptVersions` on.
- `Sources/Heres/AppWords.swift`: the sheets' and the menu item's texts in both vocabularies.
- `Tests/AppTests/VersionKeeperTests.swift` (new), `Tests/AppTests/AgentStatusStoreTests.swift`, `Tests/AppTests/AppWordsTests.swift`, `Tests/GitCoreTests/BridgeRequestTests.swift`.
- `CLAUDE.md`: the Heres line (the keeper), and the rule that recording runs automatically, only in kept folders.
- `docs/modes-roadmap.md`: Versions states the settle rule, the turn trigger and retention; Open loses those two questions.

## Change surface

**`VersionKeeper`**, `@MainActor`:

```swift
@MainActor
final class VersionKeeper {
    static let settleDelay = Duration.seconds(60)
    static let continuingInterval = Duration.seconds(600)
    /// Called with the repository keys whose versions or failures changed.
    var onChange: (@MainActor (Set<RepoKey>) -> Void)?
    init(keptFile: URL, histories: URL, runner: @escaping () throws(GitError) -> GitRunner,
         isWorking: @escaping (String) -> Bool, clock: any Clock<Duration>, now: @escaping () -> Date, calendar: Calendar)
    func start()
    func setKeeps(_ keeps: Bool, client: GitClient) async throws(GitError)
    func turnEnded(worktrees: Set<String>)
    func actionStarted(worktree: String)
    func actionEnded(worktree: String)
    /// The latest failure of a repository's recording or retention, nil after a success.
    func failure(of repository: RepoKey) -> String?
}
```

```swift
agentStatus.onTurnEnded = { [weak keeper] worktrees in keeper?.turnEnded(worktrees: worktrees) }
```

**What it watches.**

- The worktrees of each repository in `versions.json`, listed with `GitClient.worktrees()`, and the folder of each history from `FolderHistory.all`.
- Each worktree gets a `RepoWatcher`. A refs change in a repository lists its worktrees again.
- A missing folder is skipped, and checked again at the next launch.

**Triggers, per worktree:**

1. **Settled:** `settleDelay` after its last working-tree change.
2. **Continuing:** `continuingInterval` after the first change not yet recorded, while changes go on.
3. **Turn:** `turnEnded` for the worktree records at once.
4. **Opened:** at `start()`, and when `setKeeps(true)` turns a repository on.
5. While `isWorking` is true for the worktree, settled and continuing wait. Turn records, and resets both timers.
6. While an action runs in the worktree, nothing records. `actionEnded` records when a change came during the action.

**Each recording:**

- **Who:** the agent is "Claude" for a turn, or when `isWorking` was true at any trigger check since the worktree's previous version; otherwise nil.
- **Order:** recordings run one at a time per repository, then `pruneVersions(now:calendar:)`.
- **Failures:** a failure of either is kept per repository, `onChange` reports it, and the next success clears it. Failures are also logged.

**`AgentStatusStore`:**

- It gains `onTurnEnded: (@MainActor (Set<String>) -> Void)?`, called with the worktree paths whose live sessions went from `working` to any other state, or whose working session ended.
- It gains `isWorking(worktree:) -> Bool`.
- Both follow the session records, which exist while Agent status is on. With it off, turns never fire and settled versions never wait.

**Bridge requests:**

| Kind | Params | Reply |
|---|---|---|
| `keptVersions` | — | `{ on: Bool, folder: Bool, failure: String\|null }`: whether the page's repository keeps versions, whether it's a folder's history, and its latest failure |
| `setKeptVersions` | `{ on: Bool }` | `{ on: Bool }` after the change, or `{ cancelled: true }` |

- **Event `keptVersionsChanged`,** no payload: sent to a repository's pages after it's turned on or off, and when its failure changes. Pages ask `keptVersions` again.
- **The Bridge** calls `actionStarted` and `actionEnded` around Switch, Pull, Get latest, Get back, Undo, Remove and Clean Up, for the page's worktree.

**The sheets,** in the window's vocabulary:

- **Turning on:** the folder's name, and that Heres saves a version in the folder's `.git` whenever its files settle and after each Claude turn, without changing files, the index or the branch. It also says that other git tools showing every ref will list them. Buttons: Keep Versions and Cancel.
- **Turning off:** that Heres stops, and deletes the versions it kept, with their count. Versions saved by the user or an agent stay. Buttons: Stop and Delete, and Cancel.
- Turning off runs `deleteVersions()`, then removes the repository from `versions.json`.

**The menu item.** Repository ▸ Keep Versions of This Folder: checked while the front window's repository keeps versions. For a repository it's hidden while the window's mode has `keptVersions` off, and acts through the page's `setKeptVersions`, as other page-backed items do. A folder's history gets its own items in step 9.

## Verification

Write the tests first. `swift test --filter VersionKeeperTests`, `--filter AgentStatusStoreTests`, `--filter AppWordsTests` and `--filter BridgeRequestTests`; then `swift test` and `scripts/build.sh debug`.

- **`VersionKeeper`,** on temporary repositories and a temporary histories folder, with a manual clock:
  - one edit records after 60 s, and not before;
  - edits every 30 s record at 10 minutes;
  - a turn records at once with agent "Claude";
  - while a session works, settled waits;
  - an action holds recording until it ends;
  - launch records changed folders and skips unchanged ones;
  - a linked worktree records in its own folder id;
  - a missing folder is skipped;
  - a failing git command reports a failure that the next success clears;
  - retention runs after recording;
  - two triggers at once record one version;
  - turning off deletes the versions and the entry.
- **`AgentStatusStore`:** working to done, to needs-you, and a working session's record removed all fire `onTurnEnded` with the worktree; idle to done doesn't. `isWorking` follows the records.
- **`AppWords`:** the sheets and the item in both vocabularies; no git term in the plain ones.
- **`BridgeRequest`:** both kinds decode, and `on` must be a Bool.
- **Launch, asked first** (`open build/Heres.app` on a scratch repository in the scratchpad):
  - turn on Keep Versions of This Folder through its sheet;
  - edit a file and wait a minute;
  - `git for-each-ref refs/heres/` in that repository lists one version, and `git status` and `md5` of `.git/index` are as before.
