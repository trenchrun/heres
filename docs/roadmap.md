# Roadmap

Features planned after the public release. Each gets a plan in `feature-plans/<feature-id>/` when its work starts.

1. The public release.
2. [Modes](modes-roadmap.md): sets of tools, one for software engineers and one for everyone else who lets an AI agent work on their files.
3. [Heres Mobile](#heres-mobile): a phone app for reviewing an agent's work.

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
- What Claude's cloud sessions allow, as researched in December 2026:
  - Their hooks run only when the user sends a prompt or a session starts, so comments waiting in the mailbox reach an idle session only once someone opens it. The repository's hooks don't run in a claude.ai project's threads, or in sessions with several repositories.
  - By default a session reaches only allowed domains: `*.amazonaws.com` is among them, `*.workers.dev` isn't.
  - Everyone who uses an environment can read its variables and setup script, so a host's device key there isn't secret from them.
  - CryptoKit isn't on Linux, so the Linux host's encryption needs a decision under the no-dependencies rule.

### Order

1. The protocol and the mailbox relay, which serves phones alone: on the Mac, comments reach cloud sessions [through the user's `claude`](modes-roadmap.md#cloud-sessions).
2. The Mac host: upload at the end of an agent's turn, collect comments.
3. The headless Linux host for cloud containers, with the repository's hooks that run it and the environment's setup script, a setting on claude.ai, that installs it.
4. The Compose Multiplatform app: pairing, review inbox, native diff view, comments.
5. Push: Android first, iOS if a relay holding APNs keys is worth it.
