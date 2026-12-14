# Step 7 — Versions in the timeline's view

## Goal

The window shows Heres' versions as cards in the timeline. Selecting one shows what changed since the version it compares with, and its timeline card says why Heres recorded it. The folder's unsaved card compares with its newest version, and the window offers to keep versions and shows recording failures. Get back and Save a copy act on versions as on commits.

## Files affected

- `web/js/main.js`:
  - loads `versions` with the refs and log while `keptVersions` is on;
  - versions join `state.byHash`;
  - the unsaved card's base;
  - `keptVersions` and its event, the offer, the failure notice.
- `web/js/timeline-view.js`: version cards marked as kept by Heres.
- `web/js/details-view.js`: the timeline card's details for a version.
- `web/js/menus.js`: the unsaved card's Keep Versions of This Folder…, and version cards using the commit menu.
- `web/js/tools.js`: `keptVersions`' controls: the versions shown, the offer, and the menu item.
- `web/js/words.js`: the cards', details', offer's and notice's texts in both vocabularies.
- `web/js/bridge.js`: mock `versions`, `keptVersions` and `setKeptVersions`, the `keptVersionsChanged` event, `?keptVersions=off` (the repository doesn't keep versions) and `?keptVersionsFailure` (a failure in the reply).
- `web/css/app.css`: the kept card's mark.
- `web/test/tools.test.js`, `web/test/menus.test.js`, `web/test/words.test.js`, `web/test/bridge.test.js`.
- `README.md`: Heres' versions.
- `docs/development.md`: `?keptVersions=off` and `?keptVersionsFailure`.

## Change surface

**Loading.**

- While `keptVersions` is on and the timeline is chosen, a load asks `versions` beside `refs` and `log`. The reply is parsed by `parseVersions` and passed to `layoutTimeline`.
- Each version enters `state.byHash` as a commit-like entry:
  - `parents: [compareWith]`, or `[]` for `'empty'`;
  - the author `Heres`, the time, and the summary as its subject;
  - a `kept` field holding the `Version`.
- So selection, the changes request (`changes { hash, parent }`), the one scroll, comments, links and the commit menu work unchanged.
- A failed `versions` request shows its error in the timeline's notice, and the commits still show.

**The unsaved card's base.**

- The shown folder's unsaved changes compare with its newest version whose base is the folder's HEAD, when there is one, through `uncommitted { base }`. Otherwise they compare with HEAD, as today.
- The card's count is then the number of changes against that base.
- With Timeline card, the unsaved card's summary names what it compares with: the version's time, or the commit.

**The version card (view),** with three states:

- **Default:** who, when and summary, with a "Kept by Heres" mark.
- **Selected:** as a commit card. With Timeline card on, it holds the version's details.
- **Pinned:** as a pinned commit.

**The timeline card's details for a version:**

- who made it, and when, in full;
- why Heres recorded it, by trigger: "When the files settled", "While the files kept changing", "When Claude finished", "When Heres opened";
- the large files left out: "1 file over 50 MB wasn't kept";
- no description. The commit's message is never shown as one.

**The offer.**

- While `keptVersions` is on and the repository doesn't keep versions, the shown folder's unsaved card menu has "Keep Versions of This Folder…". It sends `setKeptVersions { on: true }`, which asks in the app's sheet.
- The Repository menu's item is the app's (step 5).

**The failure notice.** When `keptVersions` replies with a failure, the footer's notice says "Heres couldn't keep a version of <folder>", then git's message. It clears when the failure does.

**Event.** `keptVersionsChanged` makes the page ask `keptVersions` again, then reload the versions.

**`keptVersions` off** in the window's mode: no `versions` request, no version cards, no offer, no notice.

## Verification

Write the tests first. `node --test web/test/tools.test.js web/test/menus.test.js web/test/words.test.js web/test/bridge.test.js`, then `node --test 'web/test/**/*.test.js'`.

- **Tests:**
  - `tools.js`: `keptVersions` shows the versions and the offer only with the tool on.
  - `menus.js`: the unsaved card's offer present only while the repository doesn't keep versions; a version card's commit menu holds Get back and Save a copy.
  - `words.js`: every new entry in both vocabularies, with no git term in plain words.
  - `bridge.js`: the mock's three kinds, the event, `?keptVersions=off` and `?keptVersionsFailure`.
- **Mock-mode review** of `?mock=website&mode=product` (`scripts/dev.sh`), covering:
  - the main track's versions above their commits;
  - the agent worktree's draft made of versions;
  - selecting a version, which shows its changes since the one before;
  - the timeline card's details, the large-files line and the 50-plus summary;
  - the unsaved card comparing with the newest version, and its count;
  - Get back's and Save a copy's buttons on a version.

  Also review:
  - `?mock=website&mode=product&keptVersions=off`: the offer in the unsaved card's menu;
  - `?mock=website&mode=product&keptVersionsFailure`: the failure notice;
  - `?mock=website` in Engineering mode: nothing new;
  - `?mock=website&on=timeline,keptVersions`: versions in git terms.
