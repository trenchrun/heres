# Step 4: The view

## Goal

The user starts and stops a site's server from the Website view, sees why one failed, and gets pictures of the version once it runs.

## Files affected

| File | Change |
|---|---|
| `web/js/site-view.js` | The rows, without a server and in the Server popover |
| `web/js/main.js` | Start, Stop and Copy; lookups by `lookupDelay` and on `serversChanged`; pictures once a server runs |
| `web/css/app.css` | The rows, the output and the popover |
| `web/js/words.js` | Labels the review finds missing |
| `docs/settings.md` | The Start Preview tool; Website preview's "Heres starts none" |
| `README.md` | Product mode, and Privacy on what Heres runs |
| `docs/modes-roadmap.md` | Website previews, [Rules it changes](../../docs/modes-roadmap.md#rules-it-changes), and the step's status |

## Change surface

### The view

`createSiteView`'s handlers gain `onStartServer(server)` and `onStopServer(id)`, and `onCopy` also takes a failure's message. Its state gains `rows`, `offersServers` and `serverBusy`.

- **One list, two places.** Without a server, the rows take the place of today's lines, above the launch file's problem and the sentence to copy. The sentence shows when no row is startable, starting or failed.
- **The Server button** is in the view's bar for every state that `offersServers` allows. Its popover holds the same rows. An open popover hides the live pages, as the view's other popovers do.
- **Each row** shows its name or address, its command, and its folder unless it's the top level. The [summary's table](summary.md#scope) says what each state adds.
- **Output** is selectable text in a box that scrolls, at its end when it opens. New output keeps the user's scroll position, selection and open disclosure.
- **Busy:** from a press until its reply, the row's button is disabled. Focus stays on the row when its button changes, and a change of state is announced through a `status` element.

### Behaviour in `main.js`

- A start or stop looks up the servers at once after its reply. `serversChanged` does too, while the view is open.
- A cancelled start changes nothing. A failed request shows its message on the row, and `launchChanged` also looks up again, so the row shows the new command.
- When a run's phase becomes `running`, the page checks for pictures to take, as when the history loads. That needs a lookup, so it doesn't happen with the view closed.
- After Stop, the view shows the version's pictures when it has them, else the rows.
- While pictures show because no server runs, the Server button offers Start Preview.

### Docs

`docs/modes-roadmap.md` describes Start Preview in the present tense and marks step 10 Done, with its pull request. The rule on project commands names the login shell and the question.

## Verification

- `node --test`.
- Mock-mode review:
  - `?mock=nextsite&mode=product` with each `?server=` state, and from each: Start, Stop, Start Again, Copy for Your Agent;
  - the same with `&pictures=none`, and for an earlier version;
  - each `?startServer=` reply;
  - `&off=startPreview`: the view is as today;
  - Engineering mode with both tools on;
  - `?mock=website&mode=product` is unchanged;
  - keyboard use, the light and dark appearances, and a narrow window.
- `scripts/build.sh debug`, then a launch, asked first, opened with `open build/Heres.app` so it has the Dock's environment. In scratch folders with their own `launch.json`:

  | Site | Check |
  |---|---|
  | Vite, without a port in the entry | asks once, shows the page from 5173, takes pictures |
  | Next.js, with its port taken | runs on a free port; the page updates itself after an edit |
  | `program` with a plain Node script | starts, shows, stops |
  | Vite without `node_modules` | fails with its output; the copied message is complete |

  After Stop, closing the window, quitting, and a forced quit followed by a launch, `ps` shows no process of those servers. A server started in a terminal keeps running throughout.
