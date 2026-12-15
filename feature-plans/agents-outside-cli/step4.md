# Step 4 — Plain status from file activity

## Goal

When no Claude Code session reports a status for the shown folder, as with Claude's chat, Cowork, Cursor or a hosted builder, Plain status still says that something is happening: "Website changed 2 min ago". It comes from the folder's last activity, as the drafts popover reads it.

## Files affected

- `Sources/GitCore/WorktreeOverview.swift`: `GitClient.activity()`, the overview's last activity for the client's own worktree.
- `Sources/GitCore/BridgeRequest.swift`: `activity`.
- `Sources/Heres/Bridge.swift`: answers it with the window's client.
- `web/js/agent-status.js`: the activity sentence in `plainStatus`.
- `web/js/main.js`: reading activity, and refreshing the sentence.
- `web/js/words.js`: the sentences, in both vocabularies.
- `web/js/bridge.js`: the mock's `activity` reply, from `?activity=<seconds ago>`, else null.
- `Tests/GitCoreTests/WorktreeOverviewTests.swift`, `Tests/GitCoreTests/BridgeRequestTests.swift`, `web/test/agent-status.test.js`, `web/test/words.test.js`.
- `docs/settings.md`: Plain status.
- `docs/development.md`: the mock's `activity` parameter.
- `CLAUDE.md`: Architecture's GitCore line gains the shown worktree's last activity.

## Change surface

**The read.** For the client's own worktree, the later of:

- HEAD's commit time, read with the overview's `headTimes`;
- the newest modification time among up to 1,000 of its changed paths, read with `WorktreeState`'s `status` and file attributes.

It is nil when neither exists, as for a clean worktree on an unborn branch. It runs only commands the overview already runs, so it writes nothing and takes no lock.

```swift
extension GitClient {
    /// The worktree's last activity in seconds since 1970, as the overview's `lastActivity`; nil when it has none.
    public func activity() async throws(GitError) -> Int?
}

let lastActivity = try await client.activity()
```

**The request.** `activity`, with no params, replies `{lastActivity: number | null}`. A git error replies as other reads' errors do.

**The sentence.** This is a decision, in `agent-status.js`:

1. It applies only while there's no session status for the shown folder. When one exists, the sentence is today's.
2. It needs `lastActivity` within the last hour (`ACTIVITY_WINDOW`, 3,600,000 ms). Otherwise there's no activity sentence.
3. The text is `changedNow` under a minute, else `changed` with `formatDuration`'s value.
4. Its state is `activity`. It shows as the `done` state does: no urgency, and it never counts as needing you.
5. Its tooltip is "Last change: <date>", formatted as the drafts popover formats activity.
6. Other folders that need you are added after it, as after a session's sentence.

```js
plainStatus(statuses, root, places, nowMs, words, { locale, timeZone, lastActivity })   // lastActivity in seconds, or null
```

**The words:**

| Key | Text |
|---|---|
| `plainStatus.changed` | "{place} changed {duration} ago" |
| `plainStatus.changedNow` | "{place} changed just now" |

The texts are the same in both vocabularies. `{place}` is already each vocabulary's.

**When the page reads it.** While the Plain status tool is on and no session status exists for the shown folder:

- on each reload;
- every 60 seconds while the activity sentence shows, so its duration counts up and it hides after an hour.

A failed read hides the sentence and shows the failure in the footer once: "The folder's last change couldn't be read: <error>".

## Verification

Write the tests first.

- **Swift:** `swift test --filter WorktreeOverviewTests` and `--filter BridgeRequestTests`, then `swift test`. `activity()` on scratch repositories:
  - a clean worktree gives its HEAD's commit time;
  - a file modified after the commit gives that file's time;
  - an untracked file counts;
  - a linked worktree gives its own activity, not the main one's;
  - an unborn branch without files gives nil;
  - the overview's `lastActivity` for the same worktree is equal.
- **Web:** `node --test web/test/agent-status.test.js web/test/words.test.js`, then `node --test 'web/test/**/*.test.js'`.
  - The sentence at 0 s, 2 min, 59 min and 61 min;
  - a session status, which wins;
  - another folder needing you, which is added after the sentence;
  - a null `lastActivity`.
- **Mock-mode review:**
  - `?mock=website&mode=product&activity=120` shows "<folder> changed 2 min ago" in the toolbar, with its tooltip;
  - adding `&sessions` shows the session's sentence instead;
  - `&activity=7200` shows nothing.
