# Step 2 — Page: the Download button

## Goal

When a commit's changes come back `contentsNotDownloaded`, the changed-files pane offers a Download button that runs the `download` action through the window's action gate, then loads the changes. Submodule ids stop reaching the `blobs` request. Mock mode can show every state, and the README and the `heres` skill describe Download.

## Files affected

| File | Change |
|---|---|
| `web/js/diff-model.js` | `blobIds(change)` |
| `web/js/sync.js` | `actionStates` also returns Download's availability |
| `web/js/main.js` | the not-downloaded state and the download flow; the diff's blob ids from `blobIds` |
| `web/js/files-view.js` | `showDownload(…)`: the not-downloaded, downloading and failed states |
| `web/js/bridge.js` | the mock bridge's `download` kind and `?notDownloaded` override |
| `web/css/app.css` | the pane message's button, styled like the log's Retry button |
| `web/test/diff-model.test.js` | `blobIds` |
| `web/test/sync.test.js` | availability with a download running and while Fetch or Pull runs |
| `web/test/bridge.test.js` | the mock `download` and `?notDownloaded` |
| `README.md` | "What it does" and Usage |
| `skills/heres/SKILL.md` | Limits |

## Change surface

### Blob ids (`diff-model.js`)

```js
/** Returns the ids of a change's blobs for the `blobs` request: each side that exists and isn't a submodule commit. */
export function blobIds(change)
```

A side is left out when its id is all zeros or its mode is `160000`. It replaces the inline filter in `fetchDiff` (`web/js/main.js:85`). Submodule changes still show their `submodule` state, which comes from the patch, not the blobs.

### Availability (`sync.js`)

`actionStates({ tracking, remotes, running })` gains `download: { enabled, reason }`: enabled when nothing runs, else disabled with the existing busy reason ("A fetch is running."). `running` can be `'download'`, which disables Fetch and Pull with "A download is running.". Their labels don't change for a download.

### Files pane (`files-view.js`)

```js
/** Shows that a commit's contents aren't downloaded: `text`, as an error when `error`, and a Download button that is disabled while `busy`. */
showDownload({ text, error, busy, onDownload })
```

| State | Shown |
|---|---|
| Not downloaded | The reply's message and an enabled **Download** button calling `onDownload` |
| Downloading | "Downloading…" and the button disabled |
| Failed | git's message as an error, and the **Download** button again |

Like `showError`, it clears the file list and the file selection. The button is keyboard-reachable like the log's Retry button.

### Page flow (`main.js`)

- `loadChanges` (`web/js/main.js:322`): a failure with code `contentsNotDownloaded` shows the not-downloaded state for that commit, parent index and preferred file. Other failures show `files.showError` as today.
- Download, from the button:
  1. If `actionStates(...).download` is disabled, the notice shows its reason and nothing else happens. While the history hasn't loaded, the notice says so, as for Fetch and Pull.
  2. `running` becomes `'download'`; the toolbar re-renders, so Fetch and Pull show the busy reason, and the pane shows Downloading.
  3. The page sends `download` with the commit's hash and the parent (a hash or `"empty"`).
  4. `running` becomes `null` and the toolbar re-renders. If the same commit and parent are still selected: on success the changes load again, keeping the preferred file a navigation asked for; on failure the pane shows the failed state.
- A download doesn't reload the history or set an action notice, and doesn't go through `state.finished` (`runAction`/`finishAction` stay Fetch's and Pull's).
- Selecting another commit during a download leaves the download running. If that commit also isn't downloaded, its button shows the busy reason in the notice when clicked.
- The diff pane is unchanged: a `contentsNotDownloaded` reply there shows its message through `diff.showError`.

### Mock bridge (`bridge.js`)

- `download` waits the action delay, then replies `{ ok: true, data: {} }`. With `?actionError=download` it replies `gitFailed` with a git error naming an unreachable remote.
- `?notDownloaded`: every `changes` request replies `contentsNotDownloaded`, with the same message as `BridgeReply`, until a `download` for that hash and parent has succeeded; afterwards the recorded reply.

### Docs

- **README, What it does** (`README.md:18`): the writes are Fetch (remote-tracking refs, tags and objects), a fast-forward-only Pull of the checked-out branch, and, in a partial clone, Download of a commit's missing file contents.
- **README, Usage**, after the Fetch and Pull paragraph: in a partial clone (`git clone --filter=…`), Heres doesn't download missing contents by itself; a commit whose contents are missing shows a Download button in its changed files, which fetches what that commit needs from the remote.
- **`heres` skill, Limits** (`skills/heres/SKILL.md:40`): its only writes are the user's own Fetch and Pull, from its toolbar or menu, and Download, from its changed files in a partial clone. The `heres` command neither fetches, pulls nor downloads.

## Verification

- `node --test web/test/diff-model.test.js`: `blobIds` for a modified file (both ids), an added and a deleted file (one id each), a submodule change (none), and a file replaced by a submodule (the old blob only).
- `node --test web/test/sync.test.js`: with nothing running Download is enabled; with `running: 'fetch'` it is disabled with "A fetch is running."; with `running: 'download'` Fetch and Pull are disabled with "A download is running." and keep their labels.
- `node --test web/test/bridge.test.js`: `download` succeeds after the delay; `?actionError=download` fails with `gitFailed`; under `?notDownloaded`, `changes` fails with `contentsNotDownloaded` until a `download` for that pair, then replays the fixture, while other pairs still fail.
- `node --test 'web/test/**/*.test.js'`: the whole suite.
- Mock-mode review with `scripts/dev.sh` on the `scripted` set:
  - `?mock&notDownloaded`: selecting a commit shows the not-downloaded state; Download shows Downloading, with Fetch and Pull disabled and showing "A download is running."; then the files and the diff load.
  - `?mock&notDownloaded&actionError=download`: the failed state, and Download again.
  - `?mock&notDownloaded`: Download clicked while a Fetch runs shows "A fetch is running." in the notice.
  - Select another commit during a download: the new commit's state shows, and the first download doesn't replace it when it ends.
  - The commit details load in every case.
- `scripts/build.sh` builds the app.
- Real app, launched only after asking: on a scratch blobless clone of a local repo (`uploadpack.allowFilter=true` in the source, cloned over `file://`), an older commit shows the not-downloaded state and its details; Download fetches it, adding a pack under `.git/objects/pack`, and the files and diff show.
- Doc review: the README, the skill and `CLAUDE.md` agree on the three actions.
