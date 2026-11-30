# Step 2: URL handoff in the app

## Goal

The app opens `gitview://open?…` URLs: it opens or focuses the repo's window and passes the commit and file to the page through step 1's `takeNavigation` contract.

## Files affected

- `Sources/GitCore/OpenTarget.swift` (new): the handoff target and its URL form.
- `Tests/GitCoreTests/OpenTargetTests.swift` (new): its tests.
- `Sources/GitCore/BridgeRequest.swift`: the `takeNavigation` kind.
- `Tests/GitCoreTests/BridgeRequestTests.swift`: decoding `takeNavigation`.
- `resources/Info.plist`: declares the `gitview` URL scheme (`CFBundleURLTypes`, name `local.gitview`).
- `Sources/gitview/AppDelegate.swift`: routes `gitview://` URLs and passes the target to the window.
- `Sources/gitview/RepoWindowController.swift`: `navigate(to:)`.
- `Sources/gitview/Bridge.swift`: the pending navigation, the `navigate` event, the `takeNavigation` reply.

## Change surface

### `OpenTarget` (GitCore, shared with the CLI in step 3)

```swift
/// A repo folder to open in gitview and, optionally, a commit and a file in it to show; the payload of a `gitview://open` URL.
public struct OpenTarget: Sendable, Equatable {
    public let folder: URL
    public let commit: CommitHash?
    public let file: RepoPath?

    public init(folder: URL, commit: CommitHash?, file: RepoPath?) throws(GitError)
    public init(url: URL) throws(GitError)
    public var url: URL { get }
}

let target = try OpenTarget(url: url)   // in AppDelegate.application(_:open:)
```

- **URL form:** `gitview://open?repo=<absolute folder path>&commit=<hash>&file=<repo-relative path>`, built and read with `URLComponents.queryItems`. `commit` and `file` are optional.
- **Rejected,** each as `invalidRequest` naming the field:
  - another scheme or host;
  - a missing, empty or relative `repo`;
  - a `commit` that isn't 40 or 64 lowercase hex characters (the CLI resolves revisions; the app takes only full hashes);
  - `file` without `commit`, or a `file` `RepoPath` rejects;
  - a duplicated parameter;
  - any other parameter (named in the error, so an older app reports a newer CLI's parameter instead of ignoring it).
- The memberwise init applies the same rules.

### Bridge

- `BridgeRequest.takeNavigation`, decoded from kind `takeNavigation` with any params ignored.
- `Bridge.Event.navigate` → payload `{ type: 'navigate' }`.
- `Bridge.queueNavigation(commit: CommitHash, file: RepoPath?)`: replaces any pending navigation, then sends `navigate`.
- Reply to `takeNavigation`: `{ commit, file? }` and clears the pending navigation, or `{}`.

### App

- `application(_:open:)`:
  - File URLs open folders as today.
  - `gitview` URLs parse with `OpenTarget(url:)`. A parse failure shows the existing open-failure alert style, titled "gitview can't open this link.", with the error's message.
  - Any other URL shows that alert too.
- The folder opens as any folder does (repo resolution, one window per repo, recents, activation). When the target has a commit, the window's controller then gets `navigate(to:)`, whether the window is new or already open.
- `RepoWindowController.navigate(commit: CommitHash, file: RepoPath?)` forwards to `bridge.queueNavigation`. A page that hasn't loaded yet takes it at start-up (step 1), so no readiness tracking is needed in Swift.

## Verification

- `swift test --filter OpenTargetTests` and `swift test --filter BridgeRequestTests`, then `swift test`.
  - Round trip through `url` and `init(url:)` for folder paths and file paths with spaces, `&`, `#`, `+`, `%`, `=`, `?` and non-ASCII characters.
  - Each rejection above, checking the field it names.
  - `takeNavigation` decodes.
- `scripts/build.sh debug`.
- Launch check (ask first), with `build/gitview.app` and a temporary repo or this repo:
  - `open -a build/gitview.app 'gitview://open?repo=<root>&commit=<full hash>&file=<path>'` with the app closed, then again with the window open on another commit: the commit and file are selected both times.
  - A URL with `commit=HEAD`: the alert names `commit`.
  - Quit the app afterwards.
