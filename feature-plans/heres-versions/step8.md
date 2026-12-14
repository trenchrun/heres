# Step 8 — The page of a folder without git

## Goal

A window whose repository is a folder's history shows the timeline of its versions, with what changed, comments and Get back. It hides the tools that need branches, remotes or worktrees. A new `folder` fixture set shows it in mock mode.

## Files affected

- `Sources/RepoBuilder/FolderRepo.swift` (new): a folder of chapters (Markdown and text) and an image, with a history made by `FolderHistory.create`. It holds versions at fixed dates, one of them an agent's turn, and unsaved changes.
- `Sources/make-fixtures/main.swift`: records the folder set: `repoInfo`, `refs`, `versions`, each version's changes, contents and diffs, and the unsaved changes.
- `web/test/fixtures/folder.json` (new): the recording.
- `web/js/tools.js`: the tools a folder's history hides.
- `web/js/main.js`:
  - with `repoInfo.history` `"heres"`, it skips the `log` request, shows the timeline whatever the History choice, and loads versions whatever `keptVersions`' state;
  - its empty state.
- `web/js/words.js`: the empty state, in both vocabularies.
- `web/js/bridge.js`: `?mock=folder`.
- `web/test/tools.test.js`, `web/test/bridge.test.js`, `web/test/words.test.js`.
- `docs/development.md`: the `folder` set.

## Change surface

**`repoInfo.history`** (step 3) decides the page's kind: `"git"` or `"heres"`.

**For a history:**

- **The timeline** shows whatever the mode's History choice is. The log isn't asked for: the history's HEAD is its newest version, which comes with the versions, so `layoutTimeline` gets no commits (step 6's rule 5).
- **Versions** load whatever `keptVersions`' state is.
- **These tools are hidden,** as an off switch hides them:
  - `laneGraph`'s controls, `fetch`, `pull`, `getLatest`, `switch`, `newBranch`, `cleanUp`, `worktrees`, `drafts`, `ranges`;
  - the status bar's branch and sync controls.
- **These work as in a repository:**
  - Unsaved changes, which compare with the newest version (HEAD);
  - Timeline card, what changed and the renderers;
  - notes, reviews and comments;
  - the agent's status;
  - Get back and Save a copy.
- **The Keep Versions offer** isn't shown. The folder keeps versions while its history exists.

```js
export function hiddenInFolder(tool) {} // tools.js: true for the tools a folder's history hides
```

**The empty state.** A history whose files didn't change since its first version shows that version's card and the folder's unsaved card. No text is needed.

**Mock mode.**

- `?mock=folder` serves `folder.json`.
- `?mock=folder&mode=product` is the reference view.
- `?mock=folder` alone is Engineering mode with git terms and the timeline.

## Verification

Write the tests first. `node --test web/test/tools.test.js web/test/bridge.test.js web/test/words.test.js`; `swift run make-fixtures`; then `node --test 'web/test/**/*.test.js'` and `swift test`.

- **Tests:**
  - `tools.js`: each hidden tool for a history and none for a repository; Engineering's lane graph choice yields the timeline for a history.
  - `bridge.js`: the folder set's kinds; `log` isn't requested for a history.
  - `FolderRepo`'s builder runs in `swift test` through make-fixtures' own check of the recorded set: no failures and the expected versions.
- **Mock-mode review** of `?mock=folder&mode=product`:
  - the versions newest first on one track named after the folder;
  - the agent's version shown as Claude's;
  - selecting a version shows its prose changes and the image compare;
  - the unsaved card and its changes;
  - Get back's and Save a copy's buttons;
  - no branch, Fetch, Get latest, drafts or ranges;
  - a comment on a version.

  Also review `?mock=folder` (Engineering mode): the timeline in git terms, with no lane graph controls.
