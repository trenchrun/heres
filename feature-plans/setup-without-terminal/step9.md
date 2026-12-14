# Step 9: Installing updates in place

## Goal

Install and Relaunch replaces Heres with the new release and reopens it. The installer downloads the archive, checks its SHA-256, extracts it, and verifies that the new app is signed by the same Developer ID team, with a higher version. Only then does it swap the bundles and relaunch. Any failure before the swap leaves Heres as it was and offers Download….

## Files affected

| File | Change |
|---|---|
| `Sources/Heres/UpdateInstaller.swift` | new: prepare (download, checksum, extract, verify), install (swap), discard |
| `Sources/Heres/UpdateWindowController.swift` | Install and Relaunch, progress, Cancel, and the install's failures with Download… |
| `Sources/Heres/AppDelegate.swift` | the unsent-comments question shared by Quit and the install; relaunch after Quit's cleanup |
| `Tests/AppTests/UpdateInstallerTests.swift` | new |
| `docs/install.md` | Updating: Install and Relaunch, and when Heres can't update itself |
| `docs/development.md` | the end-to-end update test |
| `README.md` | Download: Heres updates itself |
| `CLAUDE.md` | the Heres line, and the rules: `/usr/bin/tar`, and the app bundle replaced only from Install and Relaunch |

## Change surface

### Types

```swift
/// Downloads a release beside the app, verifies it, and swaps it into the app's place.
@MainActor final class UpdateInstaller {
    init(bundleURL: URL, current: AppVersion, teamID: String, session: URLSession, verifier: any BundleVerifier)
    /// Downloads, checks, extracts and verifies the release in a staging folder on the app's volume; reports progress from 0 to 1.
    func prepare(_ release: Release, progress: @escaping @MainActor (Double) -> Void) async throws(UpdateError) -> PreparedUpdate
    /// Replaces the app at `bundleURL` with the staged one and removes the staging folder.
    func install(_ prepared: PreparedUpdate) throws(UpdateError)
    func discard(_ prepared: PreparedUpdate)
}

struct PreparedUpdate: Sendable, Equatable { let staging: URL; let app: URL; let version: AppVersion }

protocol BundleVerifier: Sendable {
    func verify(_ app: URL, identifier: String, teamID: String) throws(UpdateError)
}
/// Checks a bundle's signature with Security's static code checks against the Developer ID team's requirement.
struct SignatureVerifier: BundleVerifier {}
```

Example call site, in the update window's Install and Relaunch:

```swift
let prepared = try await installer.prepare(release) { fraction in self.show(.downloading(fraction)) }
```

### The install algorithm

1. **Staging.** The staging folder is `FileManager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: bundleURL, create: true)`, so the swap is a rename on one volume.
2. **Download.** Download `checksum`, at most 1 KiB, then `archive`, at most 200 MiB, into staging. Progress comes from the archive's bytes. Cancel cancels the tasks.
3. **Checksum.** The archive's SHA-256 (CryptoKit, read in chunks) must equal the first field of the checksum file: 64 hex digits.
4. **Extraction.** Run `/usr/bin/tar -xzf <archive> -C <staging>` with `Process`, no shell. The result must hold a directory `heres-<version>/Heres.app` that resolves inside staging.
5. **Verification:**
   - `verifier.verify(app, identifier: "io.github.trenchrun.heres", teamID:)`. `SignatureVerifier` runs `SecStaticCodeCheckValidityWithErrors` with `kSecCSStrictValidate`, `kSecCSCheckAllArchitectures` and `kSecCSCheckNestedCode`, against the requirement `anchor apple generic and identifier "io.github.trenchrun.heres" and certificate leaf[subject.OU] = "<teamID>"`.
   - The new app's `CFBundleIdentifier` must be Heres'.
   - Its `CFBundleShortVersionString` must equal the release's version, and be higher than `current`.
6. **The question.** Before the swap, the app asks the Quit question when pages hold unsent comments. Cancel discards the staged update.
7. **The swap.** `install` swaps the bundles with `FileManager.replaceItemAt(bundleURL, withItemAt: app)` and removes staging.
8. **Relaunch.**
   - The app records the bundle to relaunch, and quits without asking again.
   - At the end of `applicationWillTerminate`, after its cleanup, it calls `NSWorkspace.shared.openApplication(at:configuration:)` with `createsNewApplicationInstance`, and waits up to 5 seconds for the completion.
   - A failed relaunch is logged. The user opens Heres again.

Steps 2–5 failing remove staging and throw an `UpdateError` naming the step, such as "The download's checksum doesn't match the release's." A failed swap leaves the running app in place, since `replaceItemAt` is atomic, and throws its error.

`teamID` is `UpdateChecker.runningTeamID()`. The installer is only offered for `canInstall`, which needs it.

### The update window (view), added states

| State | Shows | Buttons |
|---|---|---|
| `available` + `canInstall` | the versions and Release Notes | Install and Relaunch, Later, Skip This Version |
| `downloading(fraction)` | "Downloading Heres <new>…" and a progress bar | Cancel |
| `verifying` | "Checking the download…" | none |
| `installFailed(message)` | "Heres couldn't install the update." and the message | Download…, OK |

## Verification

- **`swift test --filter UpdateInstallerTests`.** Releases are built in temporary folders, served as file URLs, with a stub verifier unless stated:
  - a correct archive prepares, and `install` swaps it into a temporary "running" bundle, whose `Info.plist` then shows the new version, with staging removed;
  - a checksum mismatch, a malformed checksum file, a wrong layout inside the archive, a version different from the release's, and a version not higher than the current one: each refused, naming the reason, with staging removed and the running bundle unchanged;
  - the stub verifier refusing, with the same cleanup;
  - `SignatureVerifier` refusing an unsigned bundle, with a message;
  - `discard` removing staging.

  The tests make archives with `/usr/bin/tar`, and the installer extracts with it: an integration test on temporary folders.
- **`scripts/build.sh debug`** and `swift test` pass.
- **Asked first, one launch of the debug build** with step 7's file feed. The window offers Download… and no Install and Relaunch, since the build is `unsigned`.
- **Asked first, the end-to-end update,** with the Developer ID identity in the keychain (`security find-identity -v -p codesigning`):
  1. In a scratch copy of the checkout, build version A with `HERES_SIGN_IDENTITY="<identity>" scripts/build.sh release`.
  2. In a second scratch copy, raise the version with `scripts/bump-version.sh`, and build version B the same way.
  3. Package B as `package.sh` lays it out: `heres-<B>/Heres.app` in `heres-<B>-arm64.tar.gz`, made with `tar --no-mac-metadata --no-xattrs -czf`, with its `.sha256`. Write a file feed naming B with file assets.
  4. Copy A to `<scratch>/Apps/Heres.app`, and open it with `open --env HERES_UPDATE_FEED=file:///<feed>`.
  5. Check for Updates…, then Install and Relaunch. Heres quits and reopens. About Heres shows B, `<scratch>/Apps/Heres.app` holds B, and no staging folder is left.
  6. A tampered archive, and B signed ad hoc, each fail with Download… and leave A in place.

  `docs/development.md` records this procedure.
