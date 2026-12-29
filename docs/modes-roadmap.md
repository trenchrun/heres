# Modes roadmap

Modes, the second item of the [roadmap](roadmap.md): sets of tools, one for software engineers and one for everyone else who lets an AI agent work on their files. **Completed:** every step is built, on the `modes` branch. This doc describes all of them; [Modes releases](modes-releases.md) says which have been released, and the order of the rest.

## Audience

- **Engineering mode**: software engineers. Today's Heres.
- **Product mode**: anyone who isn't a software engineer and lets an AI agent work on their files, such as a writer whose agent edits chapters, a researcher whose agent updates a data folder, or a marketer whose agent builds a website. They review what the agent did and comment, with no CLI or hooks to learn.

Reference user: works in marketing and builds a pet insurance website as a side project, with Claude Code in the Claude desktop app's Code tab. The site is HTML and JavaScript without a framework, on GitHub. They know what version control is for, have never used a terminal, and won't keep their Mac on for Heres.

"Product" and "Engineering" are working names; see [Open](#open).

## Tools and modes

- Both modes are one app, sharing GitCore, the pure modules, the scheme handler, the bridge and the review system.
- A **tool** is one view or action: the lane graph, the timeline, a diff renderer, the agent's status, Fetch, "Get this version back".
- A **mode** is a choice of tool for each region of the window, with defaults. Neither mode is a subset of the other: Engineering mode can turn on the rendered and image diffs too.
- Two built-in modes. Customizing changes a mode's choices, kept per mode, with Reset to Defaults. Users don't define their own modes; the data model allows more built-in ones later.
- First launch asks for a mode, in the [setup assistant](#setup-without-a-terminal). It becomes the app's default, and each repository can use the other mode.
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
| Actions | Fetch, Pull, Switch, New Branch, Clean Up | Get latest (Fetch, then Pull), Save a copy of this version, Get this version back, Start Preview |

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

## Versions

The timeline needs versions, and Claude Code commits only when asked. Both sources:

- **Agents commit.** Where Heres' instructions load (the plugin, the MCP server's instructions, a cloud repository's CLAUDE.md), Product mode asks the agent to commit after each task, with a plain-language subject and a body saying what changed for the project's users.
- **Heres keeps versions**, a tool turned on per folder, for agents that don't commit. When the files settle after changes, Heres records a snapshot in a private ref (`refs/heres/...`) with git plumbing and a temporary index, without touching the branch, the index or the files. A folder without git keeps this history outside it, in Heres' Application Support folder, so the folder itself doesn't change.
  - **When it records:** while Heres runs, for every worktree of a kept folder: a minute after the last file change, at least every 10 minutes while changes go on, and when a Claude Code session working there ends its turn, as its session record shows. While a session works, the first two wait for the turn's end. Launch, and turning a folder on, record the files that differ from the newest version. Nothing records while the window runs an action on the worktree, and a version equal to the one before isn't recorded.
  - **Retention:** after each version, Heres keeps every version from the last 24 hours, the newest of each hour for 7 days and the newest of each day for 90 days, and deletes the rest.

The timeline shows commits and Heres' versions alike, and "Get this version back" restores either.

## What changed

Product mode's main view is one scroll of a version's changes, each file shown by the renderer for its type; a site's pages are one renderer among them. Engineering mode keeps the file list and the line diff, and can turn on any renderer for a file type.

Renderers, shared by both modes, run in the web view with no dependency:

| Files | Shown as |
|---|---|
| Prose: Markdown, plain text, `.docx` | the whole document in a reading layout with its changes inline, like tracked changes, from the word-diff module; Markdown rendered; a `.docx` is a zip of XML that the web view unpacks itself |
| Tables: CSV, TSV, `.xlsx` | a grid with changed cells highlighted, and rows added and removed |
| Settings: JSON, YAML | changes by key in plain words, such as "prices › cats: 12 → 14", with colors as swatches |
| Notebooks: `.ipynb` | cells and their outputs, charts included |
| Images, SVG | side by side, and a slider that blends the two versions |
| PDFs | pages paired, changed ones side by side or blended, drawn by the app with PDFKit |
| Slides: `.pptx` | each slide's text and images |
| A site's pages | [the page before and after](#website-previews) |
| Code | the agent's explanation, the text the software shows, and its settings, with the line diff collapsed: see [Software that isn't a website](#software-that-isnt-a-website) |
| Documents, decks, spreadsheets, artwork, videos, sounds, 3D models and fonts Heres has no view for | a picture macOS draws of each version, side by side or blended, sounds by their sizes; both versions in a window of macOS's Quick Look views, from copies in a temporary folder outside the repository |

Each version's card summarizes its changes by type, from a pure module per renderer: "3 paragraphs changed in *Chapter 4*", "12 cells changed in *Budget*", "Logo replaced", "Code changed in 3 files".

## Software that isn't a website

Heres doesn't run mobile apps, servers, bots or automations. Product mode shows what someone who doesn't program can judge in them:

| What they judge | Mobile app | Server, bot, automation | Where it comes from |
|---|---|---|---|
| How it looks | screens | the emails it sends, a bot's messages | screenshots the agent keeps with a version when something visible changed, such as with `xcrun simctl io booted screenshot`; HTML emails as PNGs the agent renders with `qlmanage` |
| What it says | labels and messages, `Localizable.strings`, `strings.xml` | email text, bot replies, error messages | the string literals Heres finds in the code's diff, shown as prose with word-level changes, such as "The reminder now says: …"; translation files as their texts beside their keys |
| What it does | "Tapping Renew now asks for confirmation" | "Sends a reminder 3 days before renewal" | the agent's plain-language explanation in the commit message's body, and the examples (a request and its response, a conversation) and check results it records as notes |
| Settings | colors, feature switches | prices, schedules, limits | the settings renderer |

- Finding string literals is a heuristic, in a pure module per language: JavaScript, TypeScript, Python, Swift and Kotlin first, and the translation files: `.strings`, `.xcstrings` and Android's `strings.xml`.
- The explanation is in the commit message, so it travels with the version to cloud sessions and GitHub. Screenshots and examples are notes the agent keeps with their commit, stored with their images in Heres' Application Support folder, and stay on the Mac until Heres Mobile's [relay](roadmap.md#mailbox) carries them.
- The user can drop a screenshot onto a comment, from a phone or the Simulator, and mark a rectangle on it; the agent reads the image. It works for anything visual that Heres can't render.
- Apps that also run in a browser, such as Expo apps, use the website previews through `.claude/launch.json`.

## Website previews

The Claude desktop app's Code tab already previews a site's current state in its Browser pane, from servers configured in `.claude/launch.json`. Heres adds every past version, before and after, and comments that reach the agent.

Static sites (HTML, CSS, JavaScript, images), first:

- Heres serves a version's files through its own scheme handler, as `heres://` serves its UI: any commit, any of Heres' versions, or the working tree, reloaded when files change. No server, port or Node; it only reads.
- The site root is the folder holding `index.html` (the repository's top level, `docs/`, `public/`, `site/`), detected and changeable per repository. Addresses resolve as on GitHub Pages: `/about` finds `about.html` or `about/index.html`, and a missing page shows `404.html`.
- It opens the pages whose HTML changed, the pages that use a changed stylesheet, script or image, or else the last page viewed. Before and after follow each other's navigation and scrolling, at a desktop or a phone width.
- The preview has its own web view, with no bridge and a non-persistent data store, so the site's scripts can't reach Heres' actions; each version has its own origin. It sends out only selections and pins.
- Pages load remote resources and call their APIs, as in a browser.

Sites that need a server (frameworks, build steps):

- `.claude/launch.json`, which Claude writes for the desktop app's preview, is the only configuration Heres reads. Claude Code's desktop documentation gives each entry of its `configurations` array a `name`; the command as `runtimeExecutable` and `runtimeArgs`, or a Node script as `program` and `args`; and `port`, `cwd`, `env`, `autoPort` and `url`. The file may hold comments.
- Heres connects to a server already running: the one `launch.json` names, or a local server whose process works in the worktree, found with `ProcessLookup`, which also tells two worktrees' servers apart. Only servers on this Mac count, and a port another folder's process holds is used only when the user picks it.
- A site whose `package.json` has a `dev` or `build` script shows from its server, as does one without an `index.html` when a server is known. Another shows from its files. The folder menu switches either way. While no server runs, the view offers Start Preview for the ones `launch.json` gives a command, says why the others can't be used, and shows the page once one runs. With none to start, it offers a sentence that asks the agent to start the server and add it to `launch.json`.
- A server runs the files as they are now, so its page shows for the uncommitted changes, and for the newest version while nothing has changed since, with the pictures of the version before as its Before. Vite's and Next.js' pages update themselves, and Heres reloads others when the files change. Comments on it carry the page's address and the quote or element, without a file.
- Past versions aren't built. Whenever a version is saved while the server runs and a window of the repository is open, with the Website view open or not, Heres takes pictures of up to 10 pages: home, the changed pages whose address their file name gives, the pages viewed in the preview, and the site's other pages whose address their file name gives. It follows no links. They're kept in Application Support by the version's files, up to 500 MB per repository, so these sites get a visual history too. Screenshots the agent takes are a fallback.
- Start Preview runs the command `launch.json` names, without a shell, after a sheet that shows it and is asked again when the file changes it. The server takes the entry's port, or a free one when that's taken, unless `autoPort` is `false`. An app opened from the Dock lacks the shell's PATH, so Heres reads the environment of the user's login shell for the server. Heres stops it with the window, and when it fails, shows its output and offers a message for the agent. Heres doesn't install a project's dependencies.
- A local web server beyond the scheme handler comes only when something needs one: opening the preview in a browser or on a phone over Wi-Fi, or a web feature the scheme can't serve.

The `heres` skill can advise agents to build static sites for people who don't program.

## Comments on rendered views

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
| Notebook | text, or a cell | the quote, and the cell's number and id |
| Slides | text, or a slide | the quote and the slide's number |
| PDF | text, or a page | the quote and the page number |
| Text the software shows | a string | the string, its file and lines |
| Screenshot the user drops | a rectangle | the image and the rectangle |
| Quick Look | nothing | the file |
| Whole page or version | nothing | the version and the file |

- The first version takes text and element pins; image rectangles come later. Elements a page's scripts create have no source position, so they send the quote and snippet only.
- Text selected on the "before" side is sent as removed text. "Undo this" and "Keep this" on a change are one-click comments: the agent changes the files, not Heres. They're offered in rendered Markdown, Word documents, settings files and tables.
- A screenshot, a crop of what the user saw with the pin, is saved to a file the comment names, and Copy as message puts it on the clipboard. It's a tool, on by default in Product mode, whose context cost Settings shows.
- Comments show as threads in the margin beside the rendered page and as pins on it, with replies in the thread. On a newer version Heres finds the quote or element again; when it's gone, the comment says the passage changed since.
- In file views, cards sit under what they're on: cells, a sheet, a setting, a notebook cell, a slide or a page; Word documents' sit in the margin. Only Word documents' quotes follow to newer versions.

## Agents outside the Claude Code CLI

What Claude's documentation said in December 2026, and what Heres' tests found:

| Where the agent runs | What Heres can use |
|---|---|
| Claude Code CLI | the plugin, hooks, MCP, channels |
| Code tab of the Claude desktop app, local session | its own copy of Claude Code, reading the CLI's settings: their hooks, user-scope plugins installed from the app's + menu or the CLI, MCP servers, and `.claude/launch.json` previews; plugin hooks implied but not stated; adding a marketplace in the tab not documented, though one added on claude.ai syncs; channels not documented; tested with Claude Code 2.1.347 and the plugin from Connect…: a local session runs the plugin's hooks, so Heres shows its status, `SessionStart` adds Task commits' instruction and a Send Review arrives with the next prompt, and "Check my Heres comments" loads the skill, reads the review with `read_reviews`, and its `reply_to_review` shows on the card |
| Cloud sessions, from claude.ai, the desktop app or a phone | the repository's `.claude/settings.json` hooks and `.mcp.json`, and the environment's setup script; the user's own plugins and hooks don't carry over; a project's cloud threads don't run the repository's hooks; a session loads the `CLAUDE.md` of the branch it starts from, and pushes its branch when Claude reaches a stopping point, while a push of anything other than a branch is rejected; its commits are by `Claude <noreply@anthropic.com>`; branch names starting with `claude/` are documented for scheduled tasks, and their ending of a hyphen and 6 random characters is only observed; tested: a session given the setup message changed only `CLAUDE.md` and pushed it, and once that was merged, a new session asked for a page committed it with a subject and body in plain words and pushed `claude/opening-hours-page-ndrwsg`, without being asked to do either; sent a review's message with two comments, written by the page's code, it made both changes in one pushed commit, with a `Heres-Reply` line for each comment above its own trailers, which the page's code reads; by default its commits also have a `Claude-Session` line with the session's address, which a repository can turn off with `attribution.sessionUrl`, and all five cloud commits checked, in two repositories, had it; `claude -p --cloud <session id>` on the Mac, signed in to claude.ai, queues a message of up to 10 MB from stdin into an existing session and exits; tested with Claude Code 2.1.358: a review's message to a session idle for 19 hours was accepted in under a second, committed 9 seconds later with the right `Heres-Reply` line and pushed within half a minute, and an unknown session fails with "Session not found"; tested in the app: Send Review sent a comment on the draft's newest version to its session, which pushed one commit with its `Heres-Reply` line, and after a fetch the comment read Addressed and the new version's card listed the reply; not tested in the app: Copy and Open Session, the draft's preview, and its end after a squash merge |
| Cowork | folders connected to it; the plugins enabled on the claude.ai account, added there from a marketplace or a zip upload, with their skills and hooks, and their local MCP servers only when the session runs on the Mac, while new tasks run in the cloud by default; it doesn't read `~/.claude`; git not documented; tested with `Heres.mcpb` and an uploaded zip of the plugin both on: a task ran in the cloud, linked to the Mac and the folder, loaded the plugin's skill, and called Heres' tools on the Mac: `read_reviews` without `repo`, `read_screenshot`, and `reply_to_review`, which shows on the card; it edited the folder through Claude's file tools, but its command, run in Claude's Linux VM on the Mac, failed because the VM couldn't mount the folder, which was in `/tmp`, so it didn't commit; no plugin hook ran on the Mac, so Heres showed no status, and a Send Review didn't arrive with the next prompt; the upload also synced into Claude Code on the Mac as `heres@synced`, from the `My Uploads` marketplace |
| Claude chat in the desktop app | local MCP servers as standalone `.mcpb` extensions, installed by opening the file, though the directory no longer lists them; a plugin's local servers and hooks are ignored; a tool call ends after 240 seconds, and a result, images included, is capped at about 150,000 characters; tested: a conversation with a folder runs on the Mac, edits the folder, which Plain status shows, and reaches the extension as `local-agent-mode-Heres`, beside `claude-ai`, which lists its tools; `read_reviews` without `repo`, `read_screenshot` and `reply_to_review` work |
| Cursor, Codex | MCP; hooks vary (their own documentation, not checked) |
| Lovable, Bolt, v0, Replit | nothing local; they sync to GitHub |

Nothing documented lets a local app put a message into a running desktop app or Cowork session: deep links (`claude://code/new?q=…`, `claude://cowork/new?q=…`) open a new session with the prompt filled in, not sent, and channels are documented for the CLI only.

Every agent needs four things:

1. **Versions exist**: see [Versions](#versions).
2. **Heres sees them**: local folders as today; cloud sessions' and hosted builders' work after Fetch.
3. **Comments reach the agent**:
   - The prompt hook: the Claude Code CLI and the desktop Code tab. A Cowork task in the cloud doesn't run a plugin's hooks on the Mac.
   - The agent reading them through MCP: Cowork, Claude chat, the desktop Code tab, Cursor. After Send, Heres shows "Tell Claude: *Check my Heres comments*" with a copy button, and the server's instructions do the rest.
   - Copy as message: anything with a chat box, including cloud sessions and hosted builders. Tested in the Code tab, Claude chat and claude.ai in a browser: the message pastes as text, and a screenshot from Copy Screenshots as an image attachment.
   - Send Review through the user's own `claude`: the cloud session that made the version. Without `claude`, or with a picture the user added, Heres copies the message and opens the session.
4. **Replies and status come back**:
   - `reply_to_review` from local MCP clients, and `heres review reply`, as today.
   - A comment shows that its passage changed in a newer version, so the user sees what was acted on without a reply.
   - From cloud sessions, and any agent that commits: the message Send Review or Copy as message writes numbers the comments and asks the agent to add a line such as `Heres-Reply: 1f3a-3 Made the heading friendlier` to the commit that addresses one, where `1f3a` is the review's code and `3` the comment's number. After Fetch, Heres shows it on the comment, and on the version's card.
   - Without hooks, the status comes from file activity, such as "Website changed 2 minutes ago".

Setup:

- The desktop Code tab: the existing plugin, which Connect… installs for the CLI and the tab alike.
- Claude chat, and perhaps Cowork: `Heres.mcpb`, which Add to Claude App… opens in the Claude app, running `heres mcp` from the Heres in an Applications folder.
- Cloud sessions: a message to paste, from Copy Setup Message in Settings, that asks the agent to add a Cloud sessions section to the repository's `CLAUDE.md`, since Heres doesn't change files itself. The section asks for a commit and a push after each task, messages in plain words, and a branch name in plain words when the agent can choose it. It works once merged into the branch new sessions start from, and costs about 150 tokens in every session of the repository, local ones included.

## Cloud sessions

- Seeing the work: the session pushes a branch. After Fetch, Product mode shows it as "Draft from Claude (cloud): gallery page", with the same previews.
- Setting a repository up: [the setup message](#agents-outside-the-claude-code-cli)'s section in `CLAUDE.md`, without hooks or a setup script.
- Sending comments back: Send Review puts them into the session that made the version, with replies by lines in the commits' messages. Nothing needs setting up on claude.ai or in the repository. Screenshots stay on the Mac, since the command takes text only.
- Making a draft real: combining it into the main branch and publishing the site happen outside Heres. Heres states it plainly on a version's card: "Only in this draft, not part of your site yet."
- Heres runs nothing in the session's container. [Heres Mobile](roadmap.md#connecting-phones-and-hosts)'s cloud host will.

## Rules it changes

- **Never changes your work unasked.**
  - Restoring a version writes files, "Start tracking this folder" runs `git init`, and combining a draft merges. Each is an explicit action, like Fetch and Pull. "Save a copy of this version" writes a new file and leaves history alone.
  - Heres' own versions write objects and a private ref in `.git` without a press each time, only in folders where that tool is on.
  - Start Preview runs a project's own command, the only project command Heres runs, only from its button and only as `launch.json` names it, after a sheet that shows the command, its variables and its folder, and again when one of them changes. It also runs the user's login shell, only to read its environment; the project's command never runs through a shell.
  - Besides git, Heres runs `xcode-select --install` from the setup's Install button, the user's `claude` to connect its plugin after saying what changes and to send a review's comments to a cloud session from Send Review, and `tar` to unpack an update. It opens `Heres.mcpb` with the Claude app only from Add to Claude App…, and Claude's window asks before installing it. It contacts GitHub to check for updates, and replaces its own app only from Install and Relaunch.
- **Git must be installed.** On a fresh Mac, `/usr/bin/git` is a stub that opens Apple's Command Line Tools installer. Heres tells the stub from a real git by checking files, never runs it without the tools behind it, and explains the dialog before its Install button opens it.

## Setup without a terminal

Release criterion: someone who doesn't program sets Heres up without a terminal. Test it by handing such a person the download and watching without helping.

Downloading and opening Heres needs neither a terminal nor Homebrew: the release's disk image is Developer ID signed and notarized. The Mac App Store doesn't fit: its sandbox conflicts with running git, writing Claude Code's plugin folder and linking the command.

- **A setup assistant** opens at first launch, while no mode is chosen or while git is missing, and from Heres ▸ Setup Assistant…. It asks for a mode, says to move Heres to Applications when it runs from a place that won't stay, explains the Command Line Tools installer when git is missing, then offers to connect Claude. Its words and steps follow the chosen mode, and Settings keeps the same controls.
- **Connect…** does what `install.sh` and the `/plugin` commands do, after a sheet saying what it will change.
  - The plugin runs the command inside the app (`Heres.app/Contents/Helpers/heres`) instead of finding it on PATH: nobody in this audience edits a shell profile, and apps opened from the Dock may not see the shell's PATH. Claude Code's link mode installs the plugin as links into the app, which its scripts follow.
  - When Heres can't find Claude Code, Copy Commands copies the `/plugin` commands, which the user enters in Claude Code and accepts the plugin's command. Claude Code ignores `--yes` and `--accept-command` inside a session, so an agent can't install it.
- **Add to Claude App…** opens `Heres.mcpb` with Claude's desktop app, for Claude chat, when Heres runs from an Applications folder.
- **Updates in the app.** Without Homebrew, users never update. Heres checks GitHub Releases at launch and daily, and installs a new version in place, after checking its checksum and that its Developer ID team is the running app's, without Sparkle, which would break the no-dependencies rule. Homebrew installs stay Homebrew's.

## Open

- The modes' names. Names describing what the user sees (Preview, Source) contradict themselves once tools are mixed; names describing the work survive mixing.
- Cowork's hooks and tools, in [Agents outside the Claude Code CLI](#agents-outside-the-claude-code-cli). With the plugin uploaded to the claude.ai account, a task in the cloud loads its skill and reaches Heres' tools on the Mac, but runs none of its hooks there. Untested: whether a task that runs on the Mac runs them, and whether `Heres.mcpb` alone serves Cowork's tools.

## Order

Every step landed on the `modes` branch through a pull request into it. [Modes releases](modes-releases.md) brings them to `main` in parts.

Each plan is in `feature-plans/<id>/`, on `main` once its step is released and on `modes` until then. Steps 2.1 to 2.7 are Product mode for the reference user, whose Code tab runs the plugin.

| # | Step | What it brings | Status |
|---|---|---|---|
| 1 | [`modes`](../feature-plans/modes/summary.md) | Tools and modes: the tool model, the first-launch choice, a repository's own mode, tools offering themselves, Settings | Done ([#27](https://github.com/trenchrun/heres/pull/27)) |
| 2.1 | [`timeline`](../feature-plans/timeline/summary.md) | The timeline, plain words, the status in plain words, drafts, Get latest | Done ([#28](https://github.com/trenchrun/heres/pull/28)) |
| 2.2 | [`agent-commits`](../feature-plans/agent-commits/summary.md) | The instructions asking agents to commit with plain-language messages and to reply to comments without code terms, which the hook and the MCP server follow by the repository's mode | Done ([#29](https://github.com/trenchrun/heres/pull/29)) |
| 2.3 | [`rendered-changes`](https://github.com/trenchrun/heres/blob/modes/feature-plans/rendered-changes/summary.md) | The one scroll of what changed, the prose, Markdown and image renderers, and each file type's choice of renderer, offered in place | Done ([#30](https://github.com/trenchrun/heres/pull/30)) |
| 2.4 | [`site-previews`](https://github.com/trenchrun/heres/blob/modes/feature-plans/site-previews/summary.md) | Static website previews | Done ([#31](https://github.com/trenchrun/heres/pull/31)) |
| 2.5 | [`rendered-comments`](https://github.com/trenchrun/heres/blob/modes/feature-plans/rendered-comments/summary.md) | Comments with text, element pins and screenshots | Done ([#32](https://github.com/trenchrun/heres/pull/32)) |
| 2.6 | [`version-actions`](../feature-plans/version-actions/summary.md) | Save a copy of this version, Get this version back | Done ([#35](https://github.com/trenchrun/heres/pull/35)) |
| 2.7 | [`setup-without-terminal`](../feature-plans/setup-without-terminal/summary.md) | The setup assistant with the check for git and Connect to Claude, and updates installed in place | Done ([#37](https://github.com/trenchrun/heres/pull/37)) |
| 3 | [`heres-versions`](https://github.com/trenchrun/heres/blob/modes/feature-plans/heres-versions/summary.md) | Heres' own versions, history for folders without git, and Start tracking this folder | Done ([#39](https://github.com/trenchrun/heres/pull/39)) |
| 4 | [`agents-outside-cli`](https://github.com/trenchrun/heres/blob/modes/feature-plans/agents-outside-cli/summary.md) | Reading comments through MCP with "Tell Claude", Copy as message, `Heres.mcpb` | Done ([#40](https://github.com/trenchrun/heres/pull/40)) |
| 5.1 | [`data-renderers`](https://github.com/trenchrun/heres/blob/modes/feature-plans/data-renderers/summary.md) | A zip reader with the table, settings and notebook renderers | Done ([#41](https://github.com/trenchrun/heres/pull/41)) |
| 5.2 | [`document-renderers`](https://github.com/trenchrun/heres/blob/modes/feature-plans/document-renderers/summary.md) | The Word document, PDF and slide renderers | Done ([#42](https://github.com/trenchrun/heres/pull/42)) |
| 5.3 | [`renderer-comments`](https://github.com/trenchrun/heres/blob/modes/feature-plans/renderer-comments/summary.md) | Comments on what the data and document renderers show: table cells with their sheet and range, settings with their key, notebook cells, Word paragraphs, PDF pages and slides | Done ([#43](https://github.com/trenchrun/heres/pull/43)) |
| 6.1 | [`shown-text`](https://github.com/trenchrun/heres/blob/modes/feature-plans/shown-text/summary.md) | The text the software shows: string literals in code, and translation files | Done ([#44](https://github.com/trenchrun/heres/pull/44)) |
| 6.2 | [`version-notes`](https://github.com/trenchrun/heres/blob/modes/feature-plans/version-notes/summary.md) | The agent's screenshots and examples in notes kept with versions, and the agent-side tool asking for them | Done ([#46](https://github.com/trenchrun/heres/pull/46)) |
| 6.3 | [`dropped-screenshots`](https://github.com/trenchrun/heres/blob/modes/feature-plans/dropped-screenshots/summary.md) | Screenshots the user drops onto comments, with a rectangle marked | Done ([#47](https://github.com/trenchrun/heres/pull/47)) |
| 7.1 | [`server-previews`](https://github.com/trenchrun/heres/blob/modes/feature-plans/server-previews/summary.md) | Live previews from running servers, and comments on them | Done ([#48](https://github.com/trenchrun/heres/pull/48)) |
| 7.2 | [`site-screenshots`](https://github.com/trenchrun/heres/blob/modes/feature-plans/site-screenshots/summary.md) | Pictures of each version's pages, for sites that need a server | Done ([#49](https://github.com/trenchrun/heres/pull/49)) |
| 8 | [`draft-status`](https://github.com/trenchrun/heres/blob/modes/feature-plans/draft-status/summary.md) | Draft status in plain words, only in a draft or part of your site, the setup message for cloud sessions, and replies from cloud sessions by lines in their commits | Done ([#50](https://github.com/trenchrun/heres/pull/50)) |
| 9 | [`cloud-comments`](https://github.com/trenchrun/heres/blob/modes/feature-plans/cloud-comments/summary.md) | Send Review into the cloud session that made a version, through the user's own `claude`, and Copy and Open Session when Heres can't send | Done ([#51](https://github.com/trenchrun/heres/pull/51)) |
| 10 | [`start-preview`](https://github.com/trenchrun/heres/blob/modes/feature-plans/start-preview/summary.md) | Start Preview, from `launch.json` | Done ([#52](https://github.com/trenchrun/heres/pull/52)) |
| 11 | [`quick-look`](https://github.com/trenchrun/heres/blob/modes/feature-plans/quick-look/summary.md) | Quick Look for the other file types: pictures in the scroll, and a window with both versions | Done ([#53](https://github.com/trenchrun/heres/pull/53)) |
