# Step 2 — Toolbar: tracking state, Fetch and Pull

## Goal

The toolbar shows the checked-out branch's tracking state and offers Fetch and Pull, with their busy, result and error states. The page also runs them from `command` events, which step 3's menu sends. Everything is reviewable in mock mode.

## Files affected

| File | Change |
|---|---|
| `web/js/parse.js` | parsers for upstreams, remotes and ahead/behind counts |
| `web/test/parse.test.js` | their tests, on the recorded fixtures and malformed input |
| `web/js/sync.js` | new pure module: tracking state, action availability and labels, result notices |
| `web/test/sync.test.js` | new: its tests |
| `web/js/sync-view.js` | new view: tracking indicator, Fetch and Pull buttons, error area |
| `web/js/bridge.js` | mock answers for `fetch` and `pull`; `?actionError=` and `?aheadBehind=` |
| `web/test/bridge.test.js` | mock behaviour tests |
| `web/js/main.js` | loads the counts, runs actions, handles the `fetch` and `pull` commands |
| `web/index.html` | toolbar elements |
| `web/css/app.css` | their styles, light and dark |

## Change surface

### Parsers (`parse.js`)

```js
/** Reads each local branch's upstream ref, or null when it has none. */
export function parseUpstreams({ upstreams }) // → Map<branchRef, upstreamRef | null>, from the refs reply
/** Reads the configured remotes' names. */
export function parseRemotes({ remotes }) // → string[], from the refs reply
/** Reads how many commits HEAD has that its upstream lacks, and the reverse. */
export function parseAheadBehind({ counts }) // → { ahead, behind }
```

Malformed input throws through the module's `malformed`, naming what was expected. For example: two NUL-separated fields per branch, a branch under `refs/heads/`, two tab-separated counts on one line.

### Decisions (`sync.js`)

```js
/** The checked-out branch's relation to its upstream. */
export function trackingState({ head, refs, upstreams, counts })
/** Whether Fetch and Pull can run, with their labels and the reason when they can't. */
export function actionStates({ tracking, remotes, running })
/** Sums up how a fetch changed the remote branches and tags, from the refs before and after it. */
export function fetchNotice(before, after)
/** Says how a pull moved the branch, from its head before and after. */
export function pullNotice({ branch, upstream, before, after })

const actions = actionStates({ tracking, remotes, running: state.running });
```

- **Inputs.** `head` and `refs` are `parseRefs`' results, `upstreams` comes from `parseUpstreams`, and `counts` is `parseAheadBehind`'s result, or `null` while unknown.
- **`trackingState` returns one of:**
  - `{ kind: 'detached' }`, when `head.ref` is null;
  - `{ kind: 'noUpstream', branch }`;
  - `{ kind: 'gone', branch, upstream }`, when the upstream isn't among `refs`;
  - `{ kind: 'tracking', branch, upstream, ahead, behind }`, with the counts `null` while unknown.
- **`actionStates` returns `{ fetch, pull }`.** Each is `{ enabled, label, reason }`; `pull` also has `emphasised`. `running` is `null`, `'fetch'` or `'pull'`.
  - **While running:** both are disabled. The running action is labelled "Fetching…" or "Pulling…", and the reason says an action is running.
  - **Fetch:** disabled when `remotes` is empty.
  - **Pull:** enabled only for `tracking` when the branch hasn't diverged (diverged: ahead > 0 and behind > 0).
    - Each other kind, and the diverged case, gets a reason naming the branch and upstream.
    - Labelled `Pull ↓N` and emphasised when behind > 0; otherwise `Pull`, not emphasised. It stays enabled at ↓0, since Pull fetches first.
- **`fetchNotice`:**
  - `before` and `after` are `parseRefs`' `refs`. It compares remote branches and tags by name and hash, and counts new, updated and removed ones, for example "Fetched 1 new branch, 2 updated, 1 removed, 1 new tag."
  - With no differences: "Fetched: everything was up to date."
  - Local branches are ignored.
- **`pullNotice`:** "main was already up to date with origin/main." when before equals after; otherwise it names the short hashes moved from and to, using `format.js`'s `shortHash`.

### View (`sync-view.js`)

Inputs: the tracking state, the action states, an error message or `null`, and the handlers `onFetch`, `onPull` and `onDismissError`.

| State | Behaviour |
|---|---|
| Tracking indicator | `tracking`: the upstream's short name with `↑ahead ↓behind`; a count that is still unknown is left out. `gone` and `noUpstream`: a short muted label. `detached`: nothing. A tooltip states the relation in words |
| Button enabled | Clicking runs the action |
| Button disabled | Shows the reason as its tooltip |
| Pull emphasised | Visibly accented in both appearances |
| Running | The running button shows its busy label; both are disabled |
| Error | Git's message in full, line breaks kept, with a control to dismiss it. It stays until dismissed or until the next action starts |

Result notices and unavailable-action reasons use the existing `#notice`.

### Page flow (`main.js`)

- **Every load:**
  - The page parses `upstreams` and `remotes` from the `refs` reply, and recomputes the tracking and action states even when the log is unchanged.
  - For a `tracking` branch it requests `aheadBehind { upstream }` through a `latest()` wrapper.
  - When that request fails, the counts stay unknown and `#notice` says the ahead/behind counts couldn't be read, with git's message.
- **Running an action** (from a button or a `{ type: 'command', name: 'fetch' | 'pull' }` event):
  1. When the action isn't enabled, `#notice` shows its reason, and nothing else happens.
  2. Otherwise the page keeps the current refs and HEAD, clears any error, sets `running`, and sends the request (not through `latest()`).
  3. It then reloads, whether the action succeeded or failed.
  4. On success, `#notice` shows `fetchNotice` or `pullNotice`, comparing what was kept with the reloaded refs. On failure, the error area shows the message.
  5. `running` is cleared.

### Mock bridge (`bridge.js`)

- **`fetch` and `pull`** reply `{ ok: true, data: {} }` after about 600 ms, so the busy state shows.
- **`?mock&actionError=<kind>`** makes that kind reply after the same delay with `{ ok: false, error: { code: 'gitFailed', message } }`. The message is git's multi-line refusal text: "error: Your local changes to the following files would be overwritten by merge:" with an indented file, "Please commit your changes or stash them before you merge." and "Aborting".
- **`?mock&aheadBehind=<ahead>,<behind>`** replaces every `aheadBehind` reply with those counts.

## Verification

- **`node --test 'web/test/**/*.test.js'`**, tests first.
  - **Parsers:** on the scripted fixture, `main` → `refs/remotes/origin/main`, other branches → `null`, remotes `['origin']`, counts `{ ahead: 4, behind: 0 }`. Each malformed shape is rejected, naming what was expected.
  - **`trackingState`:** each of the four kinds, built from parsed refs and synthetic upstream maps, plus unknown counts.
  - **`actionStates`:**
    - Fetch is disabled without remotes.
    - Pull is enabled at ↓0 without emphasis, and is `Pull ↓3`, emphasised, when behind.
    - Pull is disabled for diverged, detached, no upstream and gone, each with a reason naming the branch.
    - While either action runs, both are disabled and the running one has its busy label.
  - **`fetchNotice`:** new, updated and removed remote branches and new tags counted, local branch changes ignored, and the up-to-date text.
  - **`pullNotice`:** a move between two hashes, and already up to date.
  - **Mock bridge:**
    - `fetch` and `pull` succeed.
    - `?actionError=pull` fails `pull` with `gitFailed` and leaves `fetch` succeeding.
    - `?aheadBehind=0,3` overrides the recorded counts.
- **Mock-mode review** (`scripts/dev.sh`) on the `scripted` fixture, in light and dark:
  1. `?mock`: the indicator shows `origin/main ↑4`; Fetch and Pull are enabled, and Pull isn't emphasised.
  2. Fetch: "Fetching…", both disabled, then "Fetched: everything was up to date." Pull works the same way, ending with "main was already up to date with origin/main."
  3. `?mock&aheadBehind=0,3`: `Pull ↓3`, emphasised.
  4. `?mock&aheadBehind=2,3`: Pull is disabled, with the diverged reason as its tooltip. In the console, `gitview.onEvent({ type: 'command', name: 'pull' })` shows the reason in the notice.
  5. `?mock&actionError=pull`: Pull shows the multi-line error with its line breaks. Dismissing clears it, and so does starting Fetch.
