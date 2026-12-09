# Roadmap

Features planned after the public release. Each gets a plan in `feature-plans/<feature-id>/` when its work starts.

1. The public release.
2. [Modes](#modes): sets of tools, one for software engineers and one for everyone else who lets an AI agent work on their files.
3. [Heres Mobile](#heres-mobile): a phone app for reviewing an agent's work.

## Modes

### Audience

- **Engineering mode**: software engineers. Today's Heres.
- **Product mode**: anyone who isn't a software engineer and lets an AI agent work on their files, such as a writer whose agent edits chapters, a researcher whose agent updates a data folder, or a marketer whose agent builds a website. They review what the agent did and comment, with no CLI or hooks to learn.

Reference user: works in marketing and builds a pet insurance website as a side project, with Claude Code in the Claude desktop app's Code tab. The site is HTML and JavaScript without a framework, on GitHub. They know what version control is for, have never used a terminal, and won't keep their Mac on for Heres.

"Product" and "Engineering" are working names; see [Open](#open).

### Tools and modes

- Both modes are one app, sharing GitCore, the pure modules, the scheme handler, the bridge and the review system.
- A **tool** is one view or action: the lane graph, the timeline, a diff renderer, the agent's status, Fetch, "Get this version back".
- A **mode** is a choice of tool for each region of the window, with defaults. Neither mode is a subset of the other: Engineering mode can turn on the rendered and image diffs too.
- Two built-in modes. Customizing changes a mode's choices, kept per mode, with Reset to Defaults. Users don't define their own modes; the data model allows more built-in ones later.
- First launch asks for a mode, before the Settings page it shows today. It becomes the app's default, and each repository can use the other mode.
- People rarely switch modes; they turn on one tool from the other mode. So each tool offers itself where it applies: a Markdown file's diff offers Rendered, an image offers Compare, and the choice sticks for that file type in the current mode. Settings lists every tool. View ▸ Mode switches the whole set.
- Panes don't move freely, as in Photoshop or Blender workspaces: each region's choices are designed layouts.

Defaults per region:

| Region | Engineering | Product |
|---|---|---|
| Words | git terms | plain words, below |
| History | lane graph | timeline: one card per version, with who made it (you or the agent), when and a one-line summary; branches as side tracks such as "Draft: new pricing page" |
| Details | commit pane: hash, parents, message | in the timeline's card |
| Changes | changed files, and the selected file's line diff with word highlights | [one scroll of what changed](#what-changed), each file shown by its renderer |
| Working state | Uncommitted, worktree switcher, ranges | "changes not saved as a version yet", drafts; a worktree where an agent works is a draft too |
| Agent | status badge, notes, ⌘↩ selection, reviews | status in plain words, such as "Claude is working on *Website*"; [comments](#comments-on-rendered-views) with replies |
| Actions | Fetch, Pull, Switch, New Branch, Clean Up | Get latest (Fetch, then Pull), Save a copy of this version, Get this version back |

Plain words:

| Git | Product mode |
|---|---|
| commit | version, checkpoint |
| branch | draft |
| merged | combined |
| diff | what changed |
| repository | folder |
| uncommitted changes | changes not saved as a version yet |

- Product mode's agent-side tools ask agents for plain-language commit messages, whose subjects the timeline shows; for screenshots when something visible changed; and for comment replies without code terms. Each costs context in every session, which Settings shows as it shows the other settings' costs. They're off in Engineering mode.
- The actions that write, in [Rules it changes](#rules-it-changes), are tools in both modes, shown by default in Product mode.

### Versions

The timeline needs versions, and Claude Code commits only when asked. Both sources:

- **Agents commit.** Where Heres' instructions load (the plugin, the MCP server's instructions, a cloud repository's CLAUDE.md), Product mode asks the agent to commit after each task, with a plain-language subject and a body saying what changed for the project's users.
- **Heres keeps versions**, a tool turned on per folder, for agents that don't commit. When the files settle after changes, Heres records a snapshot in a private ref (`refs/heres/...`) with git plumbing and a temporary index, without touching the branch, the index or the files. It needs a retention limit. A folder without git keeps this history outside it, in Heres' Application Support folder, so the folder itself doesn't change.

The timeline shows commits and Heres' versions alike, and "Get this version back" restores either.

### What changed

Product mode's main view is one scroll of a version's changes, each file shown by the renderer for its type; a site's pages are one renderer among them. Engineering mode keeps the file list and the line diff, and can turn on any renderer for a file type.

Renderers, shared by both modes, run in the web view with no dependency:

| Files | Shown as |
|---|---|
| Prose: Markdown, plain text, `.docx` | the whole document in a reading layout with its changes inline, like tracked changes, from the word-diff module; Markdown rendered; a `.docx` is a zip of XML that the web view unpacks itself |
| Tables: CSV, TSV, `.xlsx` | a grid with changed cells highlighted, and rows added and removed |
| Settings: JSON, YAML | changes by key in plain words, such as "Price for Cats: 12 → 14", with colors as swatches |
| Notebooks: `.ipynb` | cells and their outputs, charts included |
| Images, SVG | side by side, and a slider that blends the two versions |
| PDFs | pages side by side, as the web view renders them |
| Slides: `.pptx` | each slide's text and images |
| A site's pages | [the page before and after](#website-previews) |
| Code | the agent's explanation, the text the software shows, and its settings, with the line diff collapsed: see [Software that isn't a website](#software-that-isnt-a-website) |
| Anything else, later | both versions side by side in macOS's Quick Look views, written to a temporary folder outside the repository |

Each version's card summarizes its changes by type, from a pure module per renderer: "3 paragraphs changed in *Chapter 4*", "12 cells changed in *Budget*", "Logo replaced", "Code changed in 3 files".

### Software that isn't a website

Heres doesn't run mobile apps, servers, bots or automations. Product mode shows what someone who doesn't program can judge in them:

| What they judge | Mobile app | Server, bot, automation | Where it comes from |
|---|---|---|---|
| How it looks | screens | the emails it sends, a bot's messages | screenshots the agent attaches to a version when something visible changed, such as with `xcrun simctl io booted screenshot`; HTML emails render in the preview's web view |
| What it says | labels and messages, `Localizable.strings`, `strings.xml` | email text, bot replies, error messages | the string literals Heres finds in the code's diff, shown as prose with word-level changes, such as "The reminder now says: …"; translation files as tables of text |
| What it does | "Tapping Renew now asks for confirmation" | "Sends a reminder 3 days before renewal" | the agent's plain-language explanation in the commit message's body, and the examples (a request and its response, a conversation) and check results it records as notes |
| Settings | colors, feature switches | prices, schedules, limits | the settings renderer |

- Finding string literals is a heuristic, in a pure module per language: JavaScript, TypeScript, Python, Swift and Kotlin first, and the translation files.
- The explanation is in the commit message, so it travels with the version to cloud sessions and GitHub. Screenshots and examples are notes, which take images, and stay on the Mac until the mailbox relay carries them.
- The user can drop a screenshot onto a comment, from a phone or the Simulator, and mark a rectangle on it; the agent reads the image. It works for anything visual that Heres can't render.
- Apps that also run in a browser, such as Expo apps, use the website previews through `.claude/launch.json`.

### Website previews

The Claude desktop app's Code tab already previews a site's current state in its Browser pane, from servers configured in `.claude/launch.json`. Heres adds every past version, before and after, and comments that reach the agent.

Static sites (HTML, CSS, JavaScript, images), first:

- Heres serves a version's files through its own scheme handler, as `heres://` serves its UI: any commit, any of Heres' versions, or the working tree, reloaded when files change. No server, port or Node; it only reads.
- The site root is the folder holding `index.html` (the repository's top level, `docs/`, `public/`, `site/`), detected and changeable per repository. Addresses resolve as on GitHub Pages: `/about` finds `about.html` or `about/index.html`, and a missing page shows `404.html`.
- It opens the pages whose HTML changed, the pages that use a changed stylesheet, script or image, or else the last page viewed. Before and after follow each other's navigation and scrolling, at a desktop or a phone width.
- The preview has its own web view, with no bridge and a non-persistent data store, so the site's scripts can't reach Heres' actions; each version has its own origin. It sends out only selections and pins.
- Pages load remote resources and call their APIs, as in a browser.

Sites that need a server (frameworks, build steps):

- `.claude/launch.json`, which Claude writes for the desktop app's preview, is the only configuration Heres reads. Claude Code's desktop documentation gives each entry of its `configurations` array a `name`; the command as `runtimeExecutable` and `runtimeArgs`, or a Node script as `program` and `args`; and `port`, `cwd`, `env`, `autoPort` and `url`. The file may hold comments.
- Heres connects to a server already running: the one `launch.json` names, or a local server whose process works in the worktree, found with `ProcessLookup`, which also tells two worktrees' servers apart. It previews the uncommitted work, while the server runs.
- Past versions aren't built. Whenever a version is saved while a preview is live, Heres takes screenshots of the pages that changed, kept in Application Support by version within a size limit, so these sites get a visual history too. Screenshots the agent takes are a fallback.
- Later, a Start Preview button runs the command `launch.json` names, after showing it, without a shell, on a free port. Heres stops it when the window closes and shows its output when it fails. An app opened from the Dock may lack the shell's PATH and not find `node`, and Heres doesn't install a project's dependencies.
- A local web server beyond the scheme handler comes only when something needs one: opening the preview in a browser or on a phone over Wi-Fi, or a web feature the scheme can't serve.

The `heres` skill can advise agents to build static sites for people who don't program.

### Comments on rendered views

Each comment carries what the user saw and the most precise source location Heres can compute. An agent finds it by searching the text, even after edits, and the same comment becomes a message to paste for agents Heres can't reach. It extends the review's comments, which hold a place, a file and diff lines.

| View | The user marks | Heres sends |
|---|---|---|
| Rendered Markdown | text | the quote, and its lines from block positions the Markdown parser records |
| Prose word diff | text | the quote and its lines |
| Website page | text, or an element they click (a pin) | the quote, or the element's text, a short HTML snippet and a CSS path; for a static site, its file and lines, found by matching the element's start tag in source order |
| Image (later) | a rectangle, or the whole image | the rectangle in image pixels |
| Table | cells | the sheet, the range such as B4:C6, and their values |
| Word document | text | the quote and its paragraph number |
| Settings file | a setting | its key and lines |
| Notebook | a cell | the cell's number |
| PDF | text, or a page | the quote and the page number |
| Text the software shows | a string | the string, its file and lines |
| Screenshot the user drops | a rectangle | the image and the rectangle |
| Quick Look (later) | nothing | the file |
| Whole page or version | nothing | the version and the file |

- The first version takes text and element pins; image rectangles come later. Elements a page's scripts create have no source position, so they send the quote and snippet only.
- Text selected on the "before" side is sent as removed text. "Undo this" and "Keep this" on a change are one-click comments: the agent changes the files, not Heres.
- A screenshot, a crop of what the user saw with the pin, is saved to a file the comment names, and Copy as message puts it on the clipboard. It's a tool, on by default in Product mode, whose context cost Settings shows.
- Comments show as threads in the margin beside the rendered page and as pins on it, with replies in the thread. On a newer version Heres finds the quote or element again; when it's gone, the comment says the passage changed since.

### Agents outside the Claude Code CLI

What Claude's documentation said in December 2026:

| Where the agent runs | What Heres can use |
|---|---|
| Claude Code CLI | the plugin, hooks, MCP, channels |
| Code tab of the Claude desktop app, local session | its own copy of Claude Code, reading the CLI's settings: their hooks, user-scope plugins installed from the app's + menu or the CLI, MCP servers, and `.claude/launch.json` previews; plugin hooks implied but not stated; adding a marketplace in the tab not documented, though one added on claude.ai syncs; channels not documented |
| Cloud sessions, from claude.ai, the desktop app or a phone | the repository's `.claude/settings.json` hooks and `.mcp.json`, and the environment's setup script; the user's own plugins and hooks don't carry over; a project's cloud threads don't run the repository's hooks; work arrives as a pushed branch |
| Cowork | folders connected to it; the plugins enabled on the claude.ai account, with their skills, hooks, and local MCP servers when the session runs on the Mac; it doesn't read `~/.claude`; git not documented |
| Claude chat in the desktop app | local MCP servers as standalone `.mcpb` extensions, installed by opening the file; a plugin's local servers are ignored |
| Cursor, Codex | MCP; hooks vary (their own documentation, not checked) |
| Lovable, Bolt, v0, Replit | nothing local; they sync to GitHub |

Nothing documented lets a local app put a message into a desktop app or Cowork session; channels are documented for the CLI only.

Every agent needs four things:

1. **Versions exist**: see [Versions](#versions).
2. **Heres sees them**: local folders as today; cloud sessions' and hosted builders' work after Fetch.
3. **Comments reach the agent**:
   - The prompt hook: the Claude Code CLI, and the desktop Code tab and Cowork if the plugin's hooks run there.
   - The agent reading them through MCP: Cowork, Claude chat, the desktop Code tab, Cursor. After Send, Heres shows "Tell Claude: *Check my Heres comments*" with a copy button, and the server's instructions do the rest.
   - Copy as message: anything with a chat box, including cloud sessions and hosted builders.
   - The [mailbox relay](#mailbox): cloud sessions and phones.
4. **Replies and status come back**:
   - `reply_to_review` from local MCP clients, and `heres review reply`, as today.
   - A comment shows that its passage changed in a newer version, so the user sees what was acted on without a reply.
   - From cloud sessions: Copy as message numbers the comments and asks the agent to add a trailer such as `Heres-Reply: 3 Made it friendlier` to the commit that addresses one. After Fetch, Heres shows it on the comment.
   - Without hooks, the status comes from file activity, such as "Website changed 2 minutes ago".

Setup:

- The desktop Code tab: the existing plugin, if it loads there.
- Claude chat, and perhaps Cowork: a `Heres.mcpb` in the app, which "Connect to Claude" opens, running the command inside the app.
- Cloud sessions: a message to paste that asks the agent to add the hooks and the setup script to the repository, since Heres doesn't change files itself.

### Cloud sessions

- Seeing the work: the session pushes a branch. After Fetch, Product mode shows it as "Draft from Claude (cloud): Gallery page", with the same previews.
- Sending comments back: Copy as message, with replies by commit trailer, and later the mailbox relay shared with Heres Mobile.
- Making a draft real: combining it into the main branch and publishing the site happen outside Heres. Heres states it plainly: "This draft isn't part of your site yet."
- Heres' cloud host runs in the container: the environment's setup script installs it and the repository's hooks run it, configured by Claude, not by the user.

### Rules it changes

- **Never changes your work unasked.**
  - Restoring a version writes files, "Start tracking this folder" runs `git init`, and combining a draft merges. Each is an explicit action, like Fetch and Pull. "Save a copy of this version" writes a new file and leaves history alone.
  - Heres' own versions write objects and a private ref in `.git` without a press each time, only in folders where that tool is on.
  - Start Preview runs a project's own command, the first that isn't git, only from its button and only as `launch.json` names it.
- **Git must be installed.** On a fresh Mac, `/usr/bin/git` is a stub that opens Apple's Command Line Tools installer. Heres either explains that dialog before it appears or bundles git.

### Setup without a terminal

Release criterion: someone who doesn't program sets Heres up without a terminal. Test it by handing such a person the download and watching without helping.

Downloading and opening Heres needs neither a terminal nor Homebrew: the release's disk image is Developer ID signed and notarized. Setting up Claude Code still does:

1. The `heres` command must be on the PATH Claude Code runs with, or the plugin's hooks report errors.
2. The plugin is added with `/plugin marketplace add` and `/plugin install`.

The Mac App Store doesn't fit: its sandbox conflicts with running git, writing Claude Code's plugin folder and linking the command.

Needed:

- **A first-run screen** that asks for a mode, then checks for git and explains the Command Line Tools installer if git is missing.
- **A "Connect to Claude" button** that does what `install.sh` and the `/plugin` commands do, after saying what it will change.
  - The plugin runs the command inside the app (`Heres.app/Contents/Helpers/heres`) instead of finding it on PATH: nobody in this audience edits a shell profile, and apps opened from the Dock may not see the shell's PATH.
  - When Heres can't find Claude Code to install the plugin itself, the button copies a message to paste into Claude, which installs it while the user clicks Allow.
  - For Claude chat, it opens `Heres.mcpb`.
- **Updates in the app.** Without Homebrew, users never update. A check against GitHub Releases with a "Download update" link is cheap; replacing the app in place is more work, and Sparkle would break the no-dependencies rule.

### Open

- The modes' names. Names describing what the user sees (Preview, Source) contradict themselves once tools are mixed; names describing the work survive mixing.
- Tests that settle the table in [Agents outside the Claude Code CLI](#agents-outside-the-claude-code-cli), the first for the reference user:
  1. The plugin in the desktop app's Code tab: whether it installs from Heres' marketplace there, and whether its hook delivers a Send.
  2. A Cowork plugin with Heres' MCP server and hooks.
  3. A `.mcpb` in Claude chat. Claude's documentation says the directory's listings of extensions are deprecated: it lists local servers only inside plugins.
- How Heres tells that files have settled, and whether it also records a version at the end of an agent's turn where hooks run.
- The retention of Heres' versions, and the screenshots' size limit.
- Quick Look: its views are native, beside the web view, so whether they fit the one scroll, and comments on them take the whole file only.

### Order

The `modes` branch is the base of every step: each plan is written and run on it, and lands on it through pull requests into it. `modes` merges into `main` once every step has landed.

- On `modes`, `.claude/run-plan.toml` starts each run from `origin/modes`, and CI runs for `modes` and the pull requests into it. The merge into `main` removes both.
- Each plan is written in `feature-plans/<id>/` when its work starts, from this list and the plans before it.

1. `modes`, tools and modes: the tool model, the first-launch choice, a repository's own mode, tools offering themselves, Settings.
2. Product mode for the reference user, after the first test in [Open](#open):
   1. `timeline`: the timeline, plain words, the status in plain words, drafts, Get latest.
   2. `agent-commits`: the instructions asking agents to commit with plain-language messages and to reply to comments without code terms, which the hook and the MCP server follow by the repository's mode.
   3. `rendered-changes`: the one scroll of what changed, the prose, Markdown and image renderers, and each file type's choice of renderer, offered in place.
   4. `site-previews`: static website previews.
   5. `rendered-comments`: comments with text, element pins and screenshots.
   6. `version-actions`: Save a copy of this version, Get this version back.
   7. `setup-without-terminal`: the first-run check for git, Connect to Claude, updates in the app.
3. `heres-versions`: Heres' own versions, history for folders without git, and Start tracking this folder, once [Open](#open) settles how files settle and how long versions are kept.
4. `agents-outside-cli`: reading comments through MCP with "Tell Claude", Copy as message, `Heres.mcpb`, after the second and third tests in [Open](#open).
5. `data-renderers`, a zip reader with the table, settings and notebook renderers, then `document-renderers`, the Word document, PDF and slide renderers.
6. `software-views`: the text the software shows, the agent's screenshots in notes, and screenshots the user drops onto comments.
7. `server-previews`: previews from running servers, and screenshots per version.
8. `draft-status`: draft status in plain words, only in a draft or part of your site, and replies from cloud sessions by commit trailer.
9. `mailbox-relay`: the mailbox relay, which carries comments to cloud sessions and later serves Heres Mobile.
10. `start-preview`: Start Preview, from `launch.json`.
11. `quick-look`: Quick Look for the other file types, once [Open](#open) settles how its views fit.

## Heres Mobile

### Role

A review companion, not Heres on a phone: Product mode's review tools. Product mode's audience is who would review an agent's work on the go:

1. A notification: "Agent made 3 changes to *Chapter 4*."
2. The changes as stacked word-level prose, one card per version. No lane graph, no side-by-side diff.
3. Select a passage, comment "too formal", send. The agent receives it as a Send Review.
4. "Looks good" marks the review as answered.

### Not a standalone Heres

- iOS allows no subprocesses, so no git binary. libgit2 breaks the no-dependencies rule; a git reader in Swift (packs, deltas, refs) is a large project before any product work.
- Repositories live on a Mac or a server. A git repository in iCloud Drive or the Files app is unreliable.
- The phone never runs git, so "only GitCore builds git arguments" holds unchanged.

### Platforms and stack

- Android and iOS, with Compose Multiplatform.
- A separate repository with its own rules: Gradle and Kotlin need dependencies (Ktor, kotlinx.serialization). It shares a versioned protocol with Heres, defined in the Heres repository.
- A native Compose diff view rather than a WebView hosting `web/`. The phone needs only the stacked prose diff, so the port is the unified diff parser and the word diff, in Kotlin common code; word highlights map to `AnnotatedString` in a `LazyColumn`.
- The Kotlin tests run on the fixtures `make-fixtures` records in `web/test/fixtures/`, so a GitCore change that regenerates them checks the JS and the Kotlin parsers alike.
- Distribution: Android through F-Droid, direct APKs, or Play ($25 once). iOS needs the Apple Developer Program ($99 a year), App Store review or TestFlight, and a Mac to build.

### Connecting phones and hosts

Decisions:

- **Hosts.** A host is wherever an agent runs: the Mac app, or a cloud container. The protocol is host-agnostic; the Mac app is the first host.
- **No accounts.** Heres works with any git hosting (GitHub, Bitbucket, GitLab, self-hosted, none), and Product mode's audience mostly has no GitHub account. No sign-in means no OAuth apps, user tables or password resets, little personal data, and easy self-hosting.
- **Pairing by QR code.** The host shows a QR code and the phone scans it once, as when linking WhatsApp Web or Signal Desktop. The scan exchanges keys and the relay's address. The relay knows devices only by their public keys.
- **End-to-end encryption.** The relay stores and forwards ciphertext only. It is open source and self-hostable.
- **No live requests to hosts.** A Mac can't be assumed to be on, and a cloud container ends. But a host always runs while its agent works: a sleeping Mac pauses a local agent, and a cloud container lives while its agent works.

#### Mailbox

The relay is a mailbox:

1. The agent finishes. A hook on its host, like `heres hook`, packages the versions, changed files and diffs, encrypts them with the phone's key and uploads them.
2. The relay stores the package, which it can't read, and sends a push notification.
3. The user reviews later; the Mac may be closed and the container gone.
4. Comments wait in the mailbox, encrypted. The host collects them the next time it runs (the Mac opens, the cloud session resumes) and delivers them as a Send Review.

Consequences:

- Local and cloud agents work the same way: each host uploads snapshots and collects comments.
- The phone sees snapshots of the agent's work, not the whole history.
- The relay stores data, so it needs size limits and retention, such as deleting a package after 30 days or once reviewed.
- The relay is uploads, downloads and push, with no connections held open, so serverless hosting with object storage fits: Cloudflare Workers, or AWS Lambda. CloudFront Functions can't run it: they have no network calls, no request body and no WebSockets, and about a millisecond to run.
- The cloud host is a headless Linux `heres` built on GitCore, which is Foundation and Dispatch only. It uploads at the end of a turn and downloads at the start, with no server in the container. A container can't scan a QR code, so its device key comes from the environment's secrets.

Rejected:

- **GitHub sign-in**: ties Heres to one hosting site, the audience lacks accounts, and it gives no privacy: without end-to-end encryption, the server reads people's files.
- **The phone reading the remote's API**: one API per hosting site, only pushed work, and close to GitHub's own mobile app. Heres' edge is the local, unpushed work and the direct line to the agent.
- **The Mac as a live host**, with the phone asking it to Fetch a cloud branch: needs the Mac awake and a clone on it, and doesn't serve people who use only cloud sessions.

Open:

- Where the relay runs, and whether a default instance is hosted or users always host their own.
- Recovery: a new or lost phone pairs again with each host.
- Push: whether the relay holds FCM and APNs keys. On Android, UnifiedPush or ntfy avoid Google's services. iOS can't wake an app without APNs, which needs a server holding the keys, so iOS may start with checking when the app opens.
- A cheap test before the native apps: a review page in the phone's browser. Served by the Mac over the local network, it needs the Mac on; a page reading the mailbox doesn't.

### Order

1. The protocol and the mailbox relay, `mailbox-relay`, shared with Product mode's cloud comments.
2. The Mac host: upload at the end of an agent's turn, collect comments.
3. The headless Linux host for cloud containers.
4. The Compose Multiplatform app: pairing, review inbox, native diff view, comments.
5. Push: Android first, iOS if a relay holding APNs keys is worth it.
