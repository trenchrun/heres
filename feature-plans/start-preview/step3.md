# Step 3: The tool and the model

## Goal

Start Preview is a switch in both modes, and step 2's stop on a mode change now follows it. The page's modules decide what each server's row shows and when to look again. The mock answers the requests.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/Modes.swift` | The `startPreview` tool |
| `web/js/server-rows.js` | New: the rows, the cleaned output, the agent's messages |
| `web/js/site-source.js` | `parseServers` reads `launch` and `run`; the lookup's delay |
| `web/js/tools.js`, `web/js/modes-model.js` | The tool's name, and its text in Settings |
| `web/js/words.js` | The rows' and messages' texts, in both vocabularies |
| `web/js/bridge.js` | The mock's states and requests |
| `web/test/fixtures/modes.json` | Re-recorded with the tool |
| `Tests/GitCoreTests/ModesTests.swift` | The catalog |
| `web/test/server-rows.test.js` | New |
| `web/test/site-source.test.js`, `tools.test.js`, `modes-model.test.js`, `bridge.test.js` | The changes above |
| `docs/development.md` | The mock's states |

## Change surface

### The tool

`startPreview`, in Actions after `saveCopy`, on in Product mode and off in Engineering mode. Its Settings text: "Starts the server .claude/launch.json names, after showing its command, and stops it when the window closes. Works with Website preview on."

### The rows

```js
/** The rows of a lookup's servers: { state, server, action: 'start'|'stop'|null, output: string|null }. */
export function serverRows(servers, { canStart })

/** A run's output as text: without terminal codes, each line as its last carriage return left it, and no blank lines at the end. */
export function cleanOutput(output)

/** The message that asks the agent to fix a server that failed. */
export function failureMessage({ command, folder, reason, output }, words)

/** Whether the view's bar shows the Server button. */
export function offersServers(rows, { source })

const rows = serverRows(lookup.servers, { canStart: active('startPreview') });
```

`state`, by the first that applies:

| `state` | When | `action` |
|---|---|---|
| `failed` | the run failed | `start` |
| `starting` | the run is starting | `stop` |
| `running` | the server runs | `stop` with a run, else null |
| `startable` | it has a `launch` and `canStart` | `start` |
| `blocked` | anything else | null, with today's line on why |

- `offersServers` is true when a row has a run, or when the site doesn't show from files and a row is startable.
- `failureMessage` has the command, its folder unless it's the top level, the reason, and the output's last 40 lines: "This site's dev server doesn't start. Fix it. I ran `npm run dev`, and it printed: …". A missing program has no output, so the message asks to install what the command needs.
- The sentence to copy when no row is startable and `canStart` is on: "Start this site's dev server and keep it running. Add its command and port to .claude/launch.json too, so I can start it myself." With the tool off, it stays as today.

### The lookup's delay

```js
/** How long until the servers are looked up again: 500 ms while one starts, 2 s while the view waits for one, else null. */
export function lookupDelay({ servers, waits })
```

### Mock mode

`?server=` gains `startable`, `starting`, `failed`, `missing` (the program isn't found) and `two`, a site and an API that both can start. `none` keeps its meaning: named, without a command. From any of them, `startServer` gives `starting`, then `running` at the second lookup, and `stopServer` gives `startable`. `?startServer=cancelled`, `launchChanged` or `portTaken` sets the reply. `failed`'s output has colors, a progress line with carriage returns and a cursor code.

## Verification

- `node --test`:
  - each row state, with `canStart` on and off, and a run whose entry is gone;
  - `cleanOutput` on color, cursor and link codes, carriage returns with and without a newline, and plain text;
  - `failureMessage` with and without a folder, and with over 40 lines;
  - `offersServers` for files, a server and pictures;
  - `lookupDelay`'s three cases;
  - `parseServers`: null and present fields, and each malformed one.
- `swift test`, and `swift run make-fixtures`: only `modes.json` changes, by the new tool.
- Mock-mode review of `settings.html?mock`: the switch, its text, and its default in each mode.

The Website view doesn't use the rows until step 4.
