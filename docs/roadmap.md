# Roadmap

Features planned after the public release. Each gets a plan in `feature-plans/<feature-id>/` when its work starts.

1. The public release.
2. [Simple view](#simple-view): Heres for people who don't program and let an AI agent work on their files.
3. [Heres Mobile](#heres-mobile): a phone app for reviewing an agent's work.
4. [Windows and Linux](#windows-and-linux): Heres beyond macOS, with a native shell per platform.

## Simple view

### Audience

People who don't program and let an AI agent work on their files, such as a writer whose agent edits chapters, a researcher whose agent updates a data folder, or a small business owner whose agent maintains their website. The agent commits; they review what it did and comment. Heres' review loop (selections, notes, Send Review, replies) serves them behind buttons, with no CLI or hooks to learn.

Reference user: builds a website with Claude Code, on their Mac and in cloud sessions, without knowing code, and has never used a terminal. They won't keep their Mac on for Heres.

### Shape

A mode in Heres that shares GitCore, the pure modules, the scheme handler, the bridge and the review system. A separate app with its own name only if the audience turns out to be real.

### What it shows

- Plain words:

  | Git | Simple view |
  |---|---|
  | commit | version, checkpoint |
  | branch | draft |
  | merged | combined |
  | diff | what changed |
  | repository | folder |
  | uncommitted changes | changes not saved as a version yet |

- A timeline instead of the lane graph: one card per version, with who made it (you or the agent), when and a one-line summary. Branches appear as side tracks such as "Draft: new pricing page"; the graph is hidden by default.
- The agent's status in plain words, such as "Claude is working on *Website*", from the statuses Heres already tracks.
- Changes shown the way the file looks:
  - Prose: word-level changes in a reading layout, from the word-diff module.
  - Markdown: rendered, with changes highlighted.
  - Images: side by side, and a slider that blends the two versions.
  - Word documents and spreadsheets: their text and changed cells. A `.docx` is a zip of XML that the web view can unpack itself, with no dependency.
  - Websites: the page before and after, side by side or with a slider, plus the changed text as prose and the changed images.
    - Static sites (HTML, CSS, images): Heres reads both versions' files read-only and renders each in a web view, as `heres://` serves its own UI.
    - Sites with a build step (Next.js, Astro, ...): showing a version means building it and running a dev server, beyond the read-only rules. The fallback is the text and image changes, or screenshots the agent takes at the end of its turn.
    - The `heres` skill can advise agents to build static sites for people who don't program.
- Commenting: select a passage, write "make this friendlier", press Send. The agent's reply appears on the comment.
- A "Get this version back" button.

### Cloud sessions

- Seeing the work: the session pushes a branch such as `claude/...`. After Fetch, Simple view shows it as "Draft from Claude (cloud): Gallery page", with the same previews.
- Sending comments back: a Send reaches only local sessions, through `heres hook`. A stopgap is "Copy as message", pasted into the cloud session in the Claude app. The full answer is the [mailbox relay](#mailbox) shared with Heres Mobile.
- Making a draft real: combining it into the main branch and publishing the site happen outside Heres. Heres states it plainly: "This draft isn't part of your site yet."

### Rules it changes

- **Never changes your work unasked.** Restoring a version writes files, "Start tracking this folder" runs `git init`, and combining a draft merges. Each would be an explicit action, like Fetch and Pull. A smaller first step is "Save a copy of this version", which writes a new file and leaves history alone.
- **Git must be installed.** On a fresh Mac, `/usr/bin/git` is a stub that opens Apple's Command Line Tools installer. Heres either explains that dialog before it appears or bundles git.

### Setup without a terminal

Release criterion: someone who doesn't program sets Heres up without a terminal. Test it by handing such a person the download and watching without helping.

Downloading and opening Heres needs neither a terminal nor Homebrew: the release's disk image is Developer ID signed and notarized. Setting up Claude Code still does:

1. The `heres` command must be on the PATH Claude Code runs with, or the plugin's hooks report errors.
2. The plugin is added with `/plugin marketplace add` and `/plugin install`.

The Mac App Store doesn't fit: its sandbox conflicts with running git, writing Claude Code's plugin folder and linking the command.

Needed:

- **A first-run screen** that checks for git and explains the Command Line Tools installer if git is missing.
- **A "Connect to Claude" button** that does what `install.sh` and the `/plugin` commands do, after saying what it will change.
  - The plugin runs the command inside the app (`Heres.app/Contents/Helpers/heres`) instead of finding it on PATH: nobody in this audience edits a shell profile, and apps opened from the Dock may not see the shell's PATH.
  - When Heres can't find Claude Code to install the plugin itself, the button copies a message to paste into Claude, which installs it while the user clicks Allow.
- **Updates in the app.** Without Homebrew, users never update. A check against GitHub Releases with a "Download update" link is cheap; replacing the app in place is more work, and Sparkle would break the no-dependencies rule.
- Cloud sessions need Heres' cloud host in their container. The repository's setup installs it, configured by Claude, not by the user.

Open: whether Claude Code in the Claude desktop app loads plugins and hooks, which decides whether "Connect to Claude" covers its users.

### Order

1. Simple view with rendered previews, static sites first. It works with local sessions as they are.
2. "Copy as message" for cloud sessions.
3. Draft status in plain words: only in a draft, or part of your site.
4. The mailbox relay, which carries comments to cloud sessions and later serves Heres Mobile.

Setup without a terminal ships with the first step.

## Heres Mobile

### Role

A review companion, not Heres on a phone. Simple view's audience is who would review an agent's work on the go:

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
- **No accounts.** Heres works with any git hosting (GitHub, Bitbucket, GitLab, self-hosted, none), and Simple view's audience mostly has no GitHub account. No sign-in means no OAuth apps, user tables or password resets, little personal data, and easy self-hosting.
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

1. The protocol and the mailbox relay, shared with Simple view's cloud comments.
2. The Mac host: upload at the end of an agent's turn, collect comments.
3. The headless Linux host for cloud containers.
4. The Compose Multiplatform app: pairing, review inbox, native diff view, comments.
5. Push: Android first, iOS if a relay holding APNs keys is worth it.

## Windows and Linux

### Shape

The web UI and GitCore are portable already. The rest is a thin shell, under 2,000 lines of AppKit and WebKit in `Sources/Heres`. Each platform gets its own native shell in Swift around the system's web view, as on macOS, so the app stays small.

### What is macOS-only

- `Sources/Heres`: AppKit windows, menus, context menus, alerts and the clipboard; WKWebView with its scheme handler and bridge; FSEvents in `RepoWatcher`.
- `ProcessLookup`: `sysctl` and `kinfo_proc`.
- The CLI opens the app with `NSWorkspace`. The `--wait` commands, the MCP server's waits and its channel watch the state file with `DispatchSource.makeFileSystemObjectSource`, which libdispatch leaves out on Linux and Windows.
- `GitLocator` searches only Homebrew's and Apple's paths.
- Absolute paths are checked as starting with `/` (`OpenTarget`, `BridgeRequest`, `Hook`), which rejects Windows paths.
- The web UI: `metaKey` and ⌘ in shortcuts and their labels, the Menlo and `-apple-system` fonts, "Reveal in Finder".

### Per platform

| | Linux | Windows |
|---|---|---|
| Window and web view | GTK4 + WebKitGTK 6.0 | Win32 + WebView2 |
| JS to Swift | The same `window.webkit.messageHandlers.heres.postMessage` with replies (WebKitGTK 2.40+), so `bridge.js` works unchanged | `chrome.webview.postMessage` is one-way: `bridge.js` gets a transport that matches replies to requests by ID |
| Serving `heres://` | `register_uri_scheme`, as `SchemeHandler` | A custom scheme registration and `WebResourceRequested` |
| The CLI opening the app | A `.desktop` file for `x-scheme-handler/heres`; GtkApplication forwards to the running instance over D-Bus | `heres:` registered in the registry, a single instance, a named pipe |
| Refresh | inotify | ReadDirectoryChangesW |
| `ProcessLookup` | `/proc/<pid>/stat` | Toolhelp32 and GetProcessTimes |
| Distribution | A tarball, .deb and .rpm, a Homebrew formula (the tap's cask is macOS-only) | winget or Scoop, signed with an Authenticode certificate |

### Decisions

- A native shell per platform in Swift, around the system's web view.
- The shell splits into a target without AppKit (the bridge's request handling, the stores, the window and page model) and per-platform adapters behind protocols: web view, menus, dialogs, clipboard, revealing a file, file watching, and receiving `heres://` URLs.
- The web UI takes the platform's modifier key and wording from the shell, such as Ctrl for ⌘ and "Show in Files" or "Show in Explorer" for "Reveal in Finder", through a pure module, with font fallbacks for each platform.

### Rules it changes

- **No dependencies.** GTK and WebKitGTK are system libraries, not vendored code. WebView2 needs its loader from Microsoft's SDK package, a dependency. Both need approval.

### Rejected

- **Electron or Tauri**: a large dependency and a shell in another language, against "lightweight" and the no-dependencies rule, to replace a shell under 2,000 lines.

### Open

- Architectures: x86_64, arm64 or both, on each platform.
- Whether Windows is a goal or only a possibility.

### Order

1. Split the shell. A Linux CI job runs GitCore's `swift test` and the web tests, which proves GitCore portable whatever ships.
2. The CLI, the MCP server and the hook on Linux: `/proc` for the process lookup, inotify or polling for the waits, XDG folders, and one static binary through Swift's static Linux SDK. Heres Mobile's headless Linux host builds on it.
3. The Linux app with GTK4 and WebKitGTK, the cheaper port since the bridge carries over.
4. The Windows app, the largest step: paths with drive letters and backslashes, case-insensitive file systems and CRLF; finding Git for Windows; WebView2's COM API from Swift, on Swift's least mature toolchain; a signing certificate.

Linux takes several pull requests; Windows takes more.
