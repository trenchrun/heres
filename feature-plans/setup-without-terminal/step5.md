# Step 5: The setup assistant page

## Goal

A page, `setup.html`, steps someone through setting up Heres: the mode, where Heres runs from, git, and Claude Code, then Done. Each step shows only when it applies, and its words and content follow the chosen mode's vocabulary. This step builds and reviews it in mock mode. Step 6 opens it in the app.

## Files affected

| File | Change |
|---|---|
| `web/setup.html` | new: the assistant's page |
| `web/js/setup.js` | new: its entry: loads the modes and the setup, walks the steps, sends the actions |
| `web/js/setup-model.js` | `setupSteps` and each step's content |
| `web/js/setup-assistant-view.js` | new: the step frame with its title, content and buttons; reuses step 4's rows and the mode question |
| `web/js/words.js` | the assistant's texts in the `setup` group of both vocabularies |
| `web/js/bridge.js` | the mock answers `setup.html?mock`, with `openFolder` and `closeSetup` |
| `web/css/app.css` | the assistant's styles |
| `web/test/setup-model.test.js` | the steps |
| `web/test/bridge.test.js` | the assistant's mock |
| `docs/development.md` | its mock parameters |

## Change surface

### `setupSteps`

```js
/** The assistant's steps, in order, for why it opened and what the setup holds; each with its id, title, content and buttons. */
export function setupSteps({ reason, defaultMode, setup, claude, words })
```

`reason` is `first`, `mode`, `git` or `menu`, from the page's `?reason=`.

| Step | Shown when | Buttons |
|---|---|---|
| `mode` | `defaultMode` is null | the two modes, from `createModeQuestion` |
| `location` | `setup.location` isn't `stable` | Continue |
| `git` | git isn't `found` when the step list is built | Continue (enabled once git is found), Skip for Now |
| `claude` | `reason` is `first`, `mode` or `menu` | Connect… or Reconnect… or Copy Message, by state; Continue; Not Now |
| `done` | always last | Open Folder…, Close |

- The list is built once from the first replies, after the mode is chosen. Later replies change a step's content, not which steps show. So the Git step stays to show "Git is ready" once the tools arrive.
- Skip for Now on the Git step says Heres can't open folders until git is installed.

### Content by vocabulary

`words` is `modeWords` of the chosen mode, or of the default mode when the Mode step doesn't show. The Mode step itself uses the question's own texts.

| Step | Git terms | Plain words |
|---|---|---|
| `location` | Heres runs from a translocated or read-only path; move it to Applications | Heres is running from your Downloads or its disk image; quit, drag it to Applications, open it from there |
| `git` | step 4's git row in git terms, with Homebrew's git as the other way | step 4's git row in plain words, with what Apple's dialog asks and that it takes several minutes |
| `claude` | step 4's Claude Code row in git terms, with the terminal command | step 4's Claude Code row in plain words: "lets Claude read your comments and show what it's doing in Heres" |
| `done` | Open Repository…; the command that links `heres` into `~/.local/bin` (`ln -s <helpers>/heres ~/.local/bin/heres`) with Copy; Heres ▸ Settings… chooses what Heres adds to an agent's context | Open Your Project Folder…; Heres ▸ Settings… changes these choices later |

The window title the page sets is "Welcome to Heres" for `first`, else "Set Up Heres".

### `setup.js`

- **Loading.** It asks for `modes`, `setup` and `claudeStatus`, and builds the steps once all three answer. With no default mode, the Mode step shows first. Choosing a mode sends `setDefaultMode`, as Settings' question did, then builds the steps from that reply.
- **The Git step** asks for `setup` again every 3 seconds while git is `installing`, as Settings does.
- **Actions** send step 4's requests: `installGitTools`, `connectClaude`, `copyText` and `claudeStatus`. A successful Connect moves to Done.
- **Done's buttons:** Open Folder… sends `openFolder`, then `closeSetup`. Close sends `closeSetup`.
- **Failures:**
  - A failed load shows its message in place of the step, with Try Again.
  - A failed action shows its message under the step, as Settings does.

### The mock bridge

`setup.html?mock` answers the kinds step 4's mock answers, with step 4's parameters, and adds:

| Parameter | Effect |
|---|---|
| `?reason=first\|mode\|git\|menu` | the page's reason; `first` without it |
| default mode | null for `first` and `mode`; `?defaultMode=` or `engineering` for `git` and `menu` |

`openFolder` and `closeSetup` answer `{}` and record their kind in `globalThis.heres.lastAction`.

## Verification

- **`node --test web/test/setup-model.test.js`:**
  - The steps for each reason with and without a default mode.
  - Location only when it isn't stable. Git only when it isn't found, and kept after it's found. Claude Code not for `git`.
  - Each step's content in both vocabularies.
  - Continue's state on the Git step.
- **`node --test web/test/bridge.test.js`:** the reason's default mode, and `openFolder` and `closeSetup` recorded.
- **`node --test 'web/test/**/*.test.js'`** passes.
- **Mock-mode review of `setup.html?mock`:**
  - a first launch through each mode's path to Done;
  - `&reason=git&git=missing`, installing until found;
  - `&location=translocated`;
  - the Claude Code step in each `&claude=` state, and each `&connectReply=`;
  - `&reason=menu&defaultMode=product`;
  - a failed load, with `&modesError`.

## Left to later steps

The window, the launch rule and the menu item come in step 6. The automatic update switch on the Done step comes in step 8.
