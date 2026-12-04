# Step 3 — Statuses and their settings on the page, in mock mode

## Goal

The page shows its repository's agent statuses: a status in the toolbar for the shown worktree, which counts the other worktrees that need you, and the state at the end of each worktree switcher option. The Settings page gains the Agent status section. Both are reviewed in mock mode. Step 4 serves the real statuses from the app.

## Files affected

- `web/js/agent-status.js` (new): a pure module that parses the reply, groups sessions by worktree, and builds the toolbar's text and tooltip and the durations.
- `web/js/labels.js`: `worktreeOptions` appends each worktree's state.
- `web/js/main.js`: requests `agentStatus` at start and on the `agentStatus` event, renders the toolbar's status and the switcher, and re-renders each minute.
- `web/js/bridge.js`: the `agentStatus` mock kind and `?sessions`.
- `web/index.html`: the toolbar's status element after `#worktree`.
- `web/css/app.css`: the status's states.
- `web/test/agent-status.test.js` (new), `web/test/labels.test.js`, `web/test/bridge.test.js`.
- `Sources/GitCore/SettingsRequest.swift`: `setSettings` takes the three keys, and `replyData` carries them.
- `Tests/GitCoreTests/SettingsRequestTests.swift`.
- `web/js/settings-model.js`: the Agent status rows. `saving` is null for rows that save no context.
- `web/js/settings-view.js`: a row without a saving shows no level.
- `web/test/settings-model.test.js`.
- `web/test/fixtures/settings.json`: regenerated with `swift run make-fixtures`.

## Change surface

### The `agentStatus` request

The page sends `agentStatus` with no params. The reply holds the live sessions of the page's repository, any worktree:

```json
{ "sessions": [{ "worktree": "/fixtures/x", "state": "needsYou", "since": "2026-12-03T14:03:22Z", "at": "2026-12-03T14:05:01Z", "task": "agent-status step 2/4: Routing" }] }
```

- `state` is `idle`, `working`, `needsYou` or `done`.
- `since` and `at` are ISO 8601 UTC times.
- `task` is a string or null.

The app sends the event `{"type": "agentStatus"}` when they change. The page then requests them again.

### The pure module

```js
/** @typedef {{ worktree: string, state: 'idle'|'working'|'needsYou'|'done', since: number, at: number, task: string|null }} AgentSession */
/** @typedef {{ state: AgentSession['state'], since: number, at: number, task: string|null, count: number }} WorktreeStatus */

/** Checks the reply's data and returns its sessions, times in ms; throws naming the first field that isn't as expected. */
export function parseAgentStatus(data) {}
/** Each listed worktree's status, keyed by path: its most urgent session, with the count of its sessions. */
export function worktreeStatuses(sessions, worktrees) {}
/** The toolbar's status for the shown worktree `root`: { hidden, state, text, title }. */
export function toolbarStatus(statuses, root, nowMs) {}
/** A duration as "now" (under a minute), "<n> min", "<n> h" or "<n> d", rounded down. */
export function formatDuration(ms) {}

const status = toolbarStatus(worktreeStatuses(parseAgentStatus(reply), history.worktrees), state.root, Date.now());
```

- **Urgency:** needs you, then working, done and idle. Between sessions in the same state, the latest `since` wins.
- **Listed worktrees:** bare and prunable worktrees are left out, as the switcher leaves them out. A session in an unlisted worktree is ignored.

### The toolbar's status

| Case | Text | Tooltip |
|---|---|---|
| The shown worktree has a session | `Needs you`, `Working`, `Done` or `Idle`, then ` · <duration since since>` | The task, when there is one. "Since <time>, last activity <time>". "<n> sessions" when there are several |
| … and other worktrees need you | the above, then ` · 1 other worktree needs you` or ` · <n> other worktrees need you` | also "Needs you: <folder>, <folder>" |
| No session in the shown worktree, others need you | `1 worktree needs you` or `<n> worktrees need you` | "Needs you: <folder>, …" |
| Neither, or no sessions | hidden | — |

- Each state has its own look: a dot, and an accent for needs you.
- The duration re-renders each minute while the status shows.
- Clicking does nothing.
- Folders are named as the switcher names them.

### The switcher

`worktreeOptions(worktrees, root, statuses = new Map())` appends ` · needs you`, ` · working`, ` · done` or ` · idle` to the label of each worktree with a status. Labels are otherwise unchanged.

### Mock mode

`agentStatus` replies from `?sessions=<case>`, with times relative to page load, for the scripted fixture's worktrees:

| `?sessions=` | `/fixtures/scripted` (shown) | `/fixtures/x` | `/fixtures/y` |
|---|---|---|---|
| absent | — | — | — |
| `working`, `needsYou`, `done`, `idle` | that state, since 25 min, with a task | needs you, since 4 min | done, since 1 h, two sessions |
| `others` | — | needs you, since 4 min | needs you, since 2 min |

Each `?sessions` case sends an `agentStatus` event once after one delay, with `x` turned to working, to show a change.

### Settings

- `SettingsRequest.decode` takes `agentStatus`, `taskDescriptions` and `dockBadge` as booleans in `setSettings`. `replyData`'s `settings` carries them.
- `parseSettingsReply` requires them.
- `settingRows` adds a section, "Agent status (Claude Code hooks)", after the MCP server section:

| Row | Description | Cost | Off |
|---|---|---|---|
| Agent status (`agentStatus`) | Heres shows what each worktree's Claude Code session is doing, from the hooks in the README, and a Send reaches the session in its worktree first. | Costs nothing in an agent's context. | Off: the hook records nothing, and a Send reaches the next prompt in any worktree of the repository. |
| Task descriptions (`taskDescriptions`) | Keeps each session's first prompt as its task, in the status's tooltip. | Costs nothing in an agent's context. Heres keeps the prompt until the session ends. | Off: only a task named with HERES_TASK shows. |
| Dock badge (`dockBadge`) | The Dock icon counts the sessions that need you. | Costs nothing in an agent's context. | Off: no badge. |

These rows' `saving` is null, and the view shows no savings level for them.

## Verification

- **`node --test web/test/agent-status.test.js`:**
  - `parseAgentStatus` rejects a non-object, a missing or non-array `sessions`, an unknown state, a bad time and a non-string task, each naming the field.
  - Urgency and the latest-`since` tie-break; sessions of unlisted, bare and prunable worktrees ignored; counts.
  - `formatDuration` at 59 s, 1 min, 59 min, 1 h, 23 h and 1 d.
  - `toolbarStatus` covers every case in the table, singular and plural, with the tooltip's lines.
- **`node --test web/test/labels.test.js`:** labels with each state, and without statuses unchanged.
- **`node --test web/test/bridge.test.js`:** `agentStatus` without `?sessions` gives no sessions, and each case gives its table row.
- **`node --test web/test/settings-model.test.js`:**
  - the Agent status rows, in their section after the MCP rows, with null savings;
  - a reply missing one of the keys rejected, naming it.
- **`swift test --filter SettingsRequestTests`:** `setSettings` takes and type-checks the three keys, and `replyData` carries them.
- **`swift run make-fixtures`** regenerates `settings.json`.
- **The suites:** `swift test` and `node --test 'web/test/**/*.test.js'`.
- **Mock mode** with `scripts/dev.sh`, reviewed in Safari:
  - `?mock&sessions=working`, `needsYou`, `done` and `idle`: the status, its tooltip, and the switcher's labels, and the change after the event.
  - `?mock&sessions=others`: the count alone.
  - `?mock`: no status.
  - `settings.html?mock`: the Agent status section without savings levels, its toggles persisting across a reload.
