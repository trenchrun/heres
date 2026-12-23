# Step 3: The view in the page

## Goal

The Website view shows a server's site and its states, offers servers in its menu, and lists the changed pages. Reviewed in mock mode, where a box stands for the live page as it does today.

## Files affected

| File | Change |
|---|---|
| `web/js/main.js` | Looks servers up, picks the source, keeps the choice, reads `package.json` |
| `web/js/site-view.js` | The new states, one side for a server, the menu's servers |
| `web/js/words.js` | The texts, in both vocabularies |
| `web/js/modes-model.js` | Website preview's description |
| `web/css/app.css` | The states' layout |
| `web/js/bridge.js` | Mock replies to `servers`, and `?server=` |
| `web/test/bridge.test.js` | The mock's replies |
| `web/test/words.test.js` | The texts, where it lists them |
| `docs/settings.md` | Website preview's paragraph |
| `docs/development.md` | `?server=` |

## Change surface

### The view's states

`show` takes the states of today and these:

| State | Inputs | Shows |
|---|---|---|
| `findingServer` | — | "Looking for the site's server…" |
| `shown` | sides `{ before: null, after: { origin } }`, the server's label | the After box alone, with the picker, address, navigation and width. No layout control, and no "No earlier version" box |
| `noServer` | the named servers, `problem` | "The site's server isn't running"; a line per named server; `problem` when there is one; "Ask your agent:" with the sentence and Copy |
| `notLive` | — | the summary's sentence for another version, and Show the site now |

The folder menu shows in all of them. A named server's line reads:

| State | Text |
|---|---|
| `notRunning` | "web (localhost:3000) isn't running" |
| `otherWorktree` | "localhost:3000 is running from {place}, another draft's folder", or "worktree" with Git terms on |
| `elsewhere` | "localhost:3000 is running from {place}. Pick it in the menu if it's this site." |

- **Menu labels:** "web · localhost:3000", or the address alone for an unnamed server. Automatic adds "the running site" when that's its source.
- **Copy** copies "Start this site's dev server and keep it running." and confirms as the page's other Copy buttons do.
- **Show the site now** shows the uncommitted changes when there are any, else the newest version.

### Reads

- After `entries`, the page reads the `content` of `packagePath` when `entries` lists it, at the After version. It joins the kept site reads for commits.
- `servers` is requested only while the view is open:
  - when it opens, or its place changes, unless a folder is chosen;
  - on `workingTree` and `shown` events;
  - every 2 seconds while `noServer` shows;
  - when a server's side fails to load.
- A failed `servers` request shows as the view's error state. A later reply is dropped when the place or choice changed meanwhile.
- When the running server's `place` is a subfolder, the framework and pages come from that folder's `package.json`.
- `newest` is the version the uncommitted changes are compared with, a Heres version or HEAD. `unchanged` needs those changes loaded, without an error, and empty.
- When a side fails and the server is gone, `noServer` replaces the failed box. While the server is still there, the box keeps its message and Reload.
- When the server's address changes, the side loads the current address at the new one.
- The one scroll's Website line shows a server's pages only for a live place, from `package.json` alone, so a closed view looks nothing up.

### Preferences

`prefs.window.siteServer` is `name:<name>`, `port:<port>` or null, saved with `siteRoot` through `choicePrefs`. A failure to save shows the notice the folder's does.

### Mock mode

`?server=<state>` sets the `servers` reply for any set:

| Value | Reply |
|---|---|
| `running`, the default for `nextsite` | "web" running on port 3000, answering HTML |
| `none` | "web" not running |
| `otherWorktree`, `elsewhere` | "web"'s port taken so |
| `moved` | "web" elsewhere, and an unnamed server on 3001 |
| `problem` | no servers, and a `launch.json` problem |
| `failed` | the request fails |

Other sets default to no servers. An unknown value fails the request, naming what was expected. A box loads a server's URL as it loads `heres-site`'s, with no served file.

## Verification

- `node --test 'web/test/**/*.test.js'`.
- Mock-mode review:
  - `?mock=nextsite&mode=product`: the uncommitted changes, whose picker lists Home and Contact; "Clearer prices", which says it can't be shown; Show the site now; the widths; the menu's choices, kept after a reload;
  - the same with each `?server=` value, and `?server=none` with Copy;
  - `?mock=nextsite&on=sitePreview`: Engineering's words;
  - `?mock=nextsite&mode=product&previewState=after:failed`;
  - `?mock=website&mode=product`, and with `&server=running`: files on both sides, as today, with the server in the menu.

## Left to later steps

In the app, a server's side fails to load until step 4. Pin and Comment are hidden for a server's site until step 5.
