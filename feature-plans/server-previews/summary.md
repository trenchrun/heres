# Server previews: plan summary

## Goal

A site that needs a server, such as a Next.js or Vite project, shows in the Website view while its server runs. Heres finds the server through `.claude/launch.json` or by the folder its process works in, so two worktrees' servers aren't mixed up. The user browses the live page in the After side, at a desktop or phone width, and comments on it as on a static page. Heres starts no server and opens no port.

This is step 7.1, `server-previews`, of [the roadmap's Modes](../../docs/modes-roadmap.md#order). Step 7.2, `site-screenshots`, keeps pictures of each version so these sites get a Before. It builds on:

- [`site-previews`](../site-previews/summary.md): the Website view, the live web views and their rules;
- [`rendered-comments`](../rendered-comments/summary.md): comments on pages, pins and screenshots;
- [`agents-outside-cli`](../agents-outside-cli/summary.md): text to copy for the agent.

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **The tool.** Website preview, `sitePreview`, covers both kinds of site. No tool is added, and its defaults stay: off in Engineering mode, on in Product mode.
- **Finding servers.** While the Website view is open, Heres looks for the shown worktree's servers:
  - **Named:** the entries of `.claude/launch.json` at the worktree's top level. Heres reads `name`, `port` (3000 when absent) and `url`, and ignores the rest. Comments and trailing commas are allowed.
  - **Found:** processes of the user that listen on a TCP port and work in the worktree, at its top level or in a folder inside it. A process in a nested worktree belongs to that worktree.
  - **Local addresses only:** `localhost`, `*.localhost`, `127.0.0.1` and `::1`, over `http` or `https`. An entry with another address is skipped, and the view says so.
- **A server's state:**

  | State | When | Used |
  |---|---|---|
  | `running` | its process works in this worktree; or the entry has a `url` and no command, which attaches to a server the user runs, and something answers there | yes |
  | `elsewhere` | the entry's port is another folder's, such as another project's or Docker's | only when the user picks it |
  | `otherWorktree` | the entry's port belongs to another worktree of the repository | never |
  | `notRunning` | nothing listens on the entry's port | no |

- **Which servers show pages.** Heres asks each `running` server once for `/` and notes whether the answer is HTML. An unnamed one whose answer isn't HTML is left out, such as an API or a debugger's port.
- **Files or server.** The folder menu gains the servers beside the folders, and its choice is kept per repository. Automatic picks by this rule:
  1. The site's folder is detected as today, and its `package.json` read: beside `index.html`, or at the top level for `public`.
  2. With an `index.html` and no `dev` or `build` script, the site shows from its files, even when a server runs.
  3. With a `dev` or `build` script, it shows from its server.
  4. Without an `index.html`, it shows from its server when `package.json` has such a script or a server is known; otherwise the view says there's no site, as today.
- **What a server can show.** It runs the files as they are now, so the live page shows for:
  - the uncommitted changes, and a range that ends in the working tree;
  - the newest version, while nothing has changed since: HEAD, or the newest Heres version where Heres keeps them.

  Any other version says "This site runs from its server, which shows the files as they are now, not this version", with Show the site now.
- **One side.** A server's site shows After alone: no Before, no layout control.
- **Without a server,** the view says the site's server isn't running and lists the named ones with why each can't be used. It offers a sentence to copy: "Start this site's dev server and keep it running." It looks again every 2 seconds and shows the page once a server runs.
- **Pages listed.** The picker and the one scroll's Website line list changed pages whose address their file name gives, for Next.js, Nuxt, Astro and SvelteKit. Pages with a parameter in their address are left out. With none, the view keeps the address shown, else opens the last page viewed, else `/`.
- **Reloading.** Vite's and Next.js' pages update themselves. Heres reloads other servers' pages when the worktree's files change, by [the reload rule](#the-reload-rule).
- **The live page** follows the static preview's rules: its own process, no bridge, storage that isn't kept, clicked external links open in the browser, no pop-ups or downloads. It may move between local host names on its own port. A self-signed certificate is accepted for a local address only.
- **Comments.** Comment, Pin and screenshots work as on a static page. The comment carries the page's address, the quote or element and the side, but no file or lines, since the server built the page. Its pin and card show on that address. Outside the Website view its card is in the details.
- **Preferences:** per repository, `prefs.window.siteServer`: `name:<name>`, `port:<port>` or null. Choosing a folder or Automatic clears it, and choosing a server clears `siteRoot`.
- **Mock mode:** a new set, `nextsite`: a pet insurance site built with Next.js. `?server=<state>` sets what the server lookup finds.
- **Docs:** `docs/settings.md`, `docs/development.md`, `docs/cli.md`, `docs/modes-roadmap.md`, README (Product mode and Privacy), the skill's `rendered.md`, and `CLAUDE.md`. Approving this plan approves these `CLAUDE.md` edits:
  - Architecture: the GitCore, Heres and ProcessLookup lines;
  - the rule on what Heres contacts gains the servers on this Mac: `/` once per server, and the preview's pages.

## Out of scope

- **Pictures of versions: 7.2 `site-screenshots`.** Decided while planning this one:
  - **When:** after each version is saved while the server runs and a window of the repository is open, with the Website view open or not.
  - **Which pages:** home, the pages viewed in the preview, and changed pages whose address the file name gives; at most 10. Heres follows no links.
  - **How, checked on macOS 27.2:**
    - A web view outside a visible window runs no `requestAnimationFrame` or `IntersectionObserver` callbacks, so sections that reveal on scroll stay blank. Replacing both in the page before it loads fixes it.
    - Growing the view to the page's height stretches `100vh` sections. Taking the page in tiles at a fixed viewport doesn't.
    - Fixed elements repeat in each tile, Next.js' badge in its shadow DOM included, so they're hidden after the first.
    - Two runs gave identical pixels. A page is 50 to 140 KB as JPEG.
- Starting, stopping or installing anything: 10 `start-preview`.
- Past versions built or run by Heres.
- Servers in cloud sessions, over SSH, or on another machine.
- Addresses beyond this Mac in `launch.json`, such as a staging site.
- Finding the source file of an element on a server's page.
- React Router, Remix, Angular and other routers' file names, and a framework's configured base path.
- Signing in through another site inside the preview, such as "Continue with Google": the address opens in the browser instead.
- Keeping a login after the window closes.

## Approach

- **GitCore** gains `SiteServers.swift`: a local server's address, `launch.json`'s parser, and the pure rule that turns named entries and listening processes into servers with states. Foundation only.
- **`ProcessLookup`** gains the listening processes of the user, with their folder and ports, from `libproc`.
- **The app:**
  - `ServerFinder` joins the three, asks each server for `/`, and answers the `servers` request.
  - `SitePreview` loads a side from a version's files or from a server. Its rules compare whole origins instead of the `heres-site` host.
- **The page:**
  - `site-source.js`, pure: files or server, which server, what's live, when to reload.
  - `site-routes.js`, pure: changed files to page addresses, by framework.
  - `site-view.js` and `main.js`: the new states, the menu's servers and the lookups.

### Picking the server

A decision, implemented in `site-source.js`:

1. Usable servers are the `running` ones, named ones first in the file's order, then found ones by port.
2. The user's choice wins while it's `running` or `elsewhere`. A choice that can't be used falls through, since `autoPort` moves a server to another port.
3. Else the first usable server that answered HTML, else the first that hasn't answered yet, else the first named one.
4. With none, the view shows that no server runs.

### The reload rule

A decision, implemented in `site-source.js`. File events include git-ignored files, so a server that writes a cache or a log for each request would otherwise reload forever.

1. A page with a script from `/@vite/client` or `/_next/` updates itself, and Heres never reloads it for a change.
2. For another page, Heres reads the worktree's last activity after a change. It reloads when both hold:
   - the activity is no earlier than the start of the page's last load, so ignored files don't count;
   - the change came over 1 second after that load finished, so what the server writes while answering doesn't count.
3. Three seconds after a reload, Heres looks up the server again. If its processes changed, it restarted after the reload, and Heres reloads once more.
4. If the server moved to another port, Heres loads the current address there.

### Bridge contract

| Request | Params | Reply |
|---|---|---|
| `servers` | none | `{servers: [{name, origin, state, place, html, instance}], problem}` |
| `preview` | as today; a frame's `url` may also be a local server's | as today |

- `place` is the process's folder: relative to the worktree when `running` there (`""` for the top level), else its last component; null when unknown.
- `html` is true, false, or null while there's no answer.
- `instance` names the listening processes, so a restart changes it; null when unknown.
- `problem` says why `launch.json`, or an entry in it, couldn't be used; null without one.
- The `preview` event of a loaded side gains `updatesItself`.

## Dependencies

None added. Swift 6.4.4 (tools 6.0, Swift 6 language mode), Node 24, macOS 14 at runtime, and git as today with no new git command.

- **`launch.json`:** [Claude Code's desktop documentation](https://code.claude.com/docs/en/desktop#configure-preview-servers), read in December 2026. A local `url` is an origin alone, and a `url` without a command attaches to a running server.
- **`libproc`:** `proc_listpids`, `proc_pidinfo` and `proc_pidfdinfo` give the user's own processes' folders and listening ports without privileges. Reading 567 processes took about 1 ms for folders and 1.5 ms for sockets. Next.js 16 and Vite 8 listen from the project's folder.
- **App Transport Security:** on macOS 27.2, web views load `localhost`, `127.0.0.1` and `[::1]` over `http` without a key, and refuse `*.localhost`. `Info.plist` gains `NSAllowsLocalNetworking`, and an exception for `localhost` with its subdomains, which made `*.localhost` load and left other `http` addresses refused.
- **Certificates:** a self-signed `https://localhost` fails unless the app accepts its certificate in the web view's challenge.
- **`JSONDecoder.allowsJSON5`** (macOS 12) reads the file's comments and trailing commas.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Files or server when a project has both | The server when `package.json` has a `dev` or `build` script (chosen): a Vite site's files alone show a blank page | — |
| The entry's port used by another folder | Not used until the user picks it: port 3000 is often another project's | Docker users picking it each time: the choice is already kept per repository |
| Servers that don't update pages themselves | Heres reloads, by the rule above. An edit during a load, a deletion, or an edit that puts a file back as committed waits for the next change or Reload | Reports of stale pages |
| Pages that update themselves | Vite and Next.js by their scripts. Vite covers Astro, SvelteKit, Nuxt and others | Other servers with live reload reloading twice |
| How long to wait for `/` | 3 seconds. A server that hasn't answered may still be used, since a first build can take longer | — |
| macOS 14 | The `Info.plist` keys cover it by Apple's documentation. Checked only on 27.2 | A tester on macOS 14 seeing refused pages |

## Risk and rollback

- **Read-only guarantee:** unchanged. No git command is added. `launch.json` is read without following symlinks, and none of its commands run.
- **New contact:** Heres sends requests to servers on this Mac, only with the Website view open. They run the project's own code, as opening the page in a browser does. A project's API or analytics sees the visits.
- **Untrusted `launch.json`:** a cloned repository could name a port. Only local addresses are accepted, a port of another folder needs the user's pick, and the page has no bridge and no stored cookies.
- **What could break:**
  - **Static previews.** The sides' rules move from hosts to origins, and `entries` asks for more paths. The existing preview tests stay as they are, and step 4's launch checks a static site too.
  - **A static site switching to a server.** A site with a `dev` or `build` script and a working `index.html` now shows from its server. The menu switches it back, and the choice is kept.
  - **Comments.** A comment without a file is new for reviews. Older versions of Heres refuse one in the state file, which is rewritten at launch.
  - **Reload loops.** The reload rule's cases are unit tests.
- **Stored data:** `prefs.window.siteServer` is new, and older versions ignore it. `modes.json` is unchanged.
- **Rollback:** revert the steps' commits on `modes`, or don't merge `modes`. The `Info.plist` keys go with them.

## Step index

Expected size: about 2,500 lines including tests, without the recorded fixture.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Finding servers: `SiteServers.swift`, the listening processes in `ProcessLookup`, `ServerFinder`, the `servers` request, the `Info.plist` keys; `CLAUDE.md` | — | `swift test` (addresses accepted and refused; `launch.json`'s shapes and problems; each state, nested worktrees among them; a listener opened by the test is found; HTML answers; the request); `scripts/build.sh debug` |
| 2 | The model: `site-source.js`, `site-routes.js`, a server's side in `site-preview.js`; the `nextsite` set; `docs/development.md` | 1 | `node --test` (files or server, the pick, what's live, the reload rule, each framework's addresses, replies' parsing); `swift run make-fixtures` (`nextsite.json` is new, `website.json` changes only in its `entries`) |
| 3 | The view in the page: the server's states, the menu's servers, the pages listed, the lookups and `prefs.window.siteServer`; mock replies; `docs/settings.md`, `docs/development.md` | 2 | `node --test`; mock-mode review of `?mock=nextsite&mode=product` with each `?server=` state, and of `?mock=website&mode=product` unchanged |
| 4 | The live page in the app: a server's side in `SitePreview`, its navigation and certificate rules, `updatesItself`, reloading; `CLAUDE.md` | 1, 3 | `swift test` (frames' addresses, navigation by origin, the location message); `node --test`; `scripts/build.sh debug`; launch, asked first: a Vite, a Next.js and a plain Node site in scratch folders, two worktrees' servers, and a static site |
| 5 | Comments on a server's page: the review's rule, the page's fields, cards and pins by address; `rendered.md`, `docs/cli.md`, README, `docs/modes-roadmap.md` | 4 | `swift test` (a page comment without a file, its output, the skill's cap); `node --test`; mock-mode review of commenting in `?mock=nextsite&mode=product`; launch, asked first: a pin on a live page reaches `heres review` |
