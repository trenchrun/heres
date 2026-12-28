<picture>
  <source media="(prefers-color-scheme: dark)" srcset="branding/wordmark-dark.svg">
  <img src="branding/wordmark-light.svg" alt="Heres, a Git client for macOS" height="72">
</picture>

A lightweight Git client for macOS, made for working beside AI coding agents.

When agents work in parallel, Heres shows what each worktree holds and where they overlap. An agent walks you through its changes with notes, and takes your review of its diffs, replying to every comment. Underneath is a fast Git client: the commit graph with its branch lanes, each commit's changed files, word-level diffs and branch switching.

From Latin *hērēs*, heir: every commit inherits from the ones before it.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="branding/screenshots/dark.png">
  <img src="branding/screenshots/light.png" alt="Heres showing a repo's commit graph, a commit's changed files and a word-level diff">
</picture>

## Features

- **History:** the commit graph with a lane for each branch and the merges between them, each commit's changed files as a tree, and their diffs, unified or side by side, with word-level changes highlighted.
- **Uncommitted changes:** staged, unstaged and untracked, against HEAD, refreshed live as files change.
- **Branch switching:** a switcher in the footer (⌘B) and the branch labels' menus switch branches, check out remote ones and pull as they switch, bringing your uncommitted changes along. New Branch (⇧⌘N) creates a branch at HEAD or at any commit, and switches to it.
- **Worktrees:** an overview of the worktrees parallel agents work in, what each holds and which overlap, with a cleanup of those you're done with.

  <picture><source media="(prefers-color-scheme: dark)" srcset="branding/screenshots/worktrees-dark.png"><img src="branding/screenshots/worktrees-light.png" alt="The worktree overview comparing three worktrees with the base branch" width="545"></picture>

- **Product mode:** for anyone who lets an AI agent work on their files: a timeline of versions with the drafts not yet combined beside it, plain words instead of git terms, a switcher for the drafts' folders, the agent's status as a sentence, and Get latest. Drafts in the online copy, such as one Claude made in the cloud, show on the timeline after a fetch, and each version's card says whether it's only in a draft, not online yet or part of your site. What changed shows every changed file of a version in one scroll, each as its kind of file reads best: Markdown as a formatted document and text in a reading layout, with changes marked inline like tracked changes; images and SVGs side by side or blended with a slider; CSV and TSV files and Excel workbooks as grids with their changed cells marked; JSON and YAML files as the settings that changed, with color swatches; Jupyter notebooks as their cells and outputs, charts included; Word documents as formatted documents with their changes inline; PowerPoint decks as each slide's text, tables and pictures; PDFs as their pages, changed ones side by side or blended; code files as the text people see in them, such as messages, labels and buttons, with the code one click away; translation files as their texts beside their keys; and documents such as Pages and RTF files, artwork, video, 3D models and fonts as the pictures macOS draws of them. A website's pages show before and after, side by side at a desktop or phone width; you comment on a page, on text you select in it, or on something you pin, with numbered pins on the page and cards in a margin. A site that needs a server, such as a Next.js or Vite project, shows live while its server runs, and takes the same comments; Start Preview starts that server with the command `.claude/launch.json` names, after showing it, and stops it when the window closes. Heres takes pictures of its pages after each version, so earlier versions show as they looked, beside the live page or each other, and you comment on those too. In either mode, a file's header switches between its view and its line diff for every file of its kind. Agents commit each task with a summary in plain words, and keep screenshots, examples and the results of their checks with each version, which Heres shows on the version's card, for software it can't run itself, such as an app's screens, an email or a server's responses. Heres' versions keep a folder's files for agents that don't commit and for people who edit by hand: in a folder you turn on, with Repository ▸ Keep Versions of This Folder or from the changes not saved yet, Heres saves a version when the files settle and when a Claude turn ends, shows it in the timeline above the version it was made on, and compares the changes not saved yet with the newest one. Versions are git commits under `refs/heres/`, kept for a day, then hourly for a week and daily for 90 days, without touching your files, index or branch. A folder without git gets them too: opening one asks whether to keep its versions, in Heres' own folder without changing anything in yours, or to start tracking it with git. Its window shows the timeline of its versions, with what changed, comments and Get back, and Repository ▸ Start Tracking This Folder… turns it into a git repository that keeps them, while Stop Keeping Versions… deletes them. Heres refuses a folder of more than 20,000 files or 2 GB. Get a version or a file back, with Undo, or save a copy of either, without changing your history. [Settings](docs/settings.md#modes) picks a mode and its tools.
- **Agent commits:** the commits an AI coding agent authored or co-authored carry an agent icon, and the log filters to them.
- **Notes and reviews:** an agent walks you through its changes with notes in Heres, and takes your review comments on its diffs, replying to each. In a formatted document or the text a code or translation file shows, you comment on the text you select, or ask to undo or keep a change in one click, with cards in a margin beside the text and a screenshot of what you saw. In file views you comment on cells, a setting, a notebook cell, Word text, a slide or a PDF page, or on text selected in them, and you undo or keep a change in Word documents, settings and tables in one click. Comments on rendered text, Word documents and pages follow to the agent's later versions, showing where their passage still is, or that it changed since. Add a picture to any comment, such as a screenshot from your phone, by dropping, pasting or choosing it, and mark the area you mean; your agent sees it outlined.

  <picture><source media="(prefers-color-scheme: dark)" srcset="branding/screenshots/notes-dark.png"><img src="branding/screenshots/notes-light.png" alt="An agent's note on a diff, the second of a set walking through a range"></picture>

  <picture><source media="(prefers-color-scheme: dark)" srcset="branding/screenshots/review-dark.png"><img src="branding/screenshots/review-light.png" alt="Review comments on a diff, one with the agent's reply"></picture>

- **Your work stays yours:** Heres writes to a repo only when you click Fetch, Pull, Get Latest, Download, Remove or Clean Up, switch branches or create one, or get a version or file back or undo it, and fetches once when a repository's window opens. Save a copy writes only the file you pick. In the folders you turn on, Heres' versions write commits and refs under `refs/heres/` in the repository's `.git`, and nothing else. A folder without git keeps its versions in Heres' own folder, and Start tracking writes a `.git` in it only when you choose it.

## Install

Heres needs macOS 14 or later on Apple Silicon, and git 2.36 or later.

At first launch, a setup assistant asks how you will use Heres, installs git with Apple's installer when it's missing, and connects Claude Code.

### Homebrew

With [Homebrew](https://brew.sh):

```sh
brew install trenchrun/tap/heres
```

It links the `heres` command, and `brew upgrade heres` updates it.

### Download

Download the disk image from the [latest release](https://github.com/trenchrun/heres/releases/latest), open it and drag Heres to Applications. Heres then updates itself. To use the `heres` command in a terminal, link it into a folder on your PATH, such as `~/.local/bin`:

```sh
ln -s /Applications/Heres.app/Contents/Helpers/heres ~/.local/bin/heres
```

### Build from source

With Command Line Tools 16 or Xcode 16, or later:

```sh
git clone https://github.com/trenchrun/heres.git
cd heres
scripts/install.sh
```

`install.sh` builds Heres, copies it to `~/Applications` and links the `heres` command into `~/.local/bin`.

[Install](docs/install.md) has the details, updating and uninstalling.

## Quick start

```sh
heres .                # open the repo you're in
heres diff             # its uncommitted changes
heres --commit HEAD~2  # a commit
```

You can also open a folder from the app's File menu. [Usage](docs/cli.md) covers the rest.

## Works with Claude

The `heres` plugin lets an agent cite history as links that open in Heres, walk you through its changes with notes, read what you've selected and take your review. It works in Claude Code and in the Code tab of Claude's desktop app. To connect it, click Connect… under Setup in Heres ▸ Settings…: a sheet says what Claude Code will change before anything does. Or enter these in Claude Code, one at a time; Copy Commands there copies them when Heres doesn't find a `claude` command:

```
/plugin marketplace add trenchrun/heres
/plugin install heres@heres
```

For the chat of Claude's desktop app, Add to Claude App… under Setup adds Heres' tools, and Claude reads your review when you tell it "Check my Heres comments". For any other agent, Copy as Message copies your review as a message to paste into its chat, and the footer copies its screenshots and pictures.

For Claude Code's cloud sessions, Copy Setup Message under Setup copies a message to paste into one, once per repository: Claude then commits each task there in plain words, and its branch shows in Heres after a fetch. Comment on what it made and press Send Review: your comments go to that session through your own `claude` command, and its commits carry the replies back to them. When Heres can't send them, it copies them as a message and opens the session for you to paste.

[Claude Code](docs/claude-code.md) covers the plugin, the setup without it and cloud sessions, [the Claude app](docs/mcp.md#the-claude-app) its extension, and any MCP client can use the same tools through the [MCP server](docs/mcp.md).

## Privacy

Heres has no telemetry and no accounts. It contacts a remote only through git: when you Fetch, Pull, Get Latest or Download, and once when a repository's window opens. Besides git, it asks GitHub for its latest release, at launch and once a day where it can update itself while the switch for it in Settings is on, and from Heres ▸ Check for Updates… or Settings' Check Now; the request sends only Heres' version. Install and Relaunch downloads the new version from GitHub. With the Website view open, it asks the site servers running on your Mac for their first page, to find the site's. With Version pictures on, as in Product mode, it does so after each version is saved too, with the view open or not, and loads up to 10 of the site's pages from its server to take their pictures, which stay on your Mac. The preview's pages load what they reference from the web, as in a browser. Start Preview, only when you press it, runs the command your project's `.claude/launch.json` names, and asks first, the first time and whenever that command changes. It is the project's own code, which may write files in the folder and use the network. It runs with the environment of your login shell, which Heres reads each time it starts a server. Comments on a version that a Claude cloud session made go to that session at Anthropic when you press Send Review, with the lines and text they quote, through your own `claude` command and account.

## Documentation

- [Usage](docs/cli.md): the `heres` command, the window, the worktree overview, notes and reviews.
- [Claude Code](docs/claude-code.md): the plugin, its skills and hooks, cloud sessions, agent status, and the setup without the plugin.
- [MCP server](docs/mcp.md): `heres mcp`'s tools for any MCP client, and push notices.
- [Agent commits](docs/agent-commits.md): the agents Heres recognizes, and adding your own.
- [Settings](docs/settings.md): modes and their tools, and what Heres adds to an agent's context.
- [Install](docs/install.md): Homebrew, building from source, what Heres needs to build and to run, updating and uninstalling.
- [Development](docs/development.md): tests, mock mode and fixtures.
- [Contributing](CONTRIBUTING.md): pull requests, the project's rules, and review.
- [Security](SECURITY.md): reporting a vulnerability privately.

## Support

If Heres is useful to you, you can [sponsor its development on GitHub](https://github.com/sponsors/trenchrun).

## License

[MIT](LICENSE).

Git is a trademark of Software Freedom Conservancy; Heres is not affiliated with the Git project.
