# Development

How to test and work on Heres from a checkout.

- Tests: `swift test` and `node --test 'web/test/**/*.test.js'` (Node 22 or later).
- `scripts/dev.sh` serves the web UI in a browser on recorded fixtures, without building the app.
- `swift run make-fixtures` re-records those fixtures after a change to the git commands. It builds two scripted repos: `scripted`, with the history shapes and change kinds the UI handles, shown with `?mock`, and `website`, a small website's history by its owner, a teammate and agents, with drafts in worktrees, changes not saved yet and an online copy ahead of it, shown with `?mock=website`.
- In mock mode, `?actionError=<action>` makes an action fail with git's or Heres' message: `fetch`, `pull`, `download`, `remove`, `cleanUp`, `switch`, `createBranch`, `getBack`, `undoGetBack` or `saveCopy`. `?getBackReply=clean|stashed|cancelled` chooses Get back's reply: nothing set aside, changes set aside in a stash, or the sheet cancelled.
- In mock mode, `settings.html?mock` answers the Setup section's requests. `?git=missing` or `installing` sets git's state, found without it; Install turns missing git to installing, and git is found three checks later, unless `?gitToolsError` makes Install fail with `xcode-select`'s refusal. `?location=translocated` or `readOnly` sets where Heres runs from. `?claude=notFound`, `notConnected`, `disabled`, `connected` or `failed` sets Claude Code's status, `notConnected` without it. `?connectReply=connected`, `cancelled`, `differentCommand` or `failed` chooses Connect's answer after 1 second, `connected` without it. `?defaultMode=engineering` or `product` sets the default mode, which chooses the section's words. `?updates=homebrew`, `unsigned`, `translocated`, `readOnly` or `notWritable` sets why Heres can't update itself, and it can without it; the version is 1.0.0. The update switch keeps its value for the page's life, unless `?updateCheckError` makes its write fail. Copy keeps the text in `heres.lastCopied`, and Check Now its request in `heres.lastAction`.
- In mock mode, `setup.html?mock` is the setup assistant, with the Setup section's parameters above. `?reason=first`, `mode`, `git` or `menu` says why it opened, `first` without it. For `first` and `mode` no default mode is chosen, so the assistant asks for one; for `git` and `menu` the default mode is `?defaultMode`'s, or Engineering. Open Folder… and Close keep their request in `heres.lastAction`. `?modesError` fails its load.
- `HERES_UPDATE_FEED` in the app's environment replaces the update check's feed, GitHub's latest release, with another address: `open --env HERES_UPDATE_FEED=file:///<folder>/latest.json build/Heres.app`. A feed file holds the fields Heres reads: `tag_name` (`v<major>.<minor>.<patch>`), `html_url`, and `assets` with the `name` and `browser_download_url` of `heres-<version>-arm64.tar.gz`, its `.sha256` and its `.dmg`, which may be `file://` addresses for a file feed. A debug build is signed ad hoc, so it checks only from Check for Updates….
- Installing an update needs two builds signed with the same Developer ID, which `security find-identity -v -p codesigning` lists. To test it end to end, in scratch copies of the checkout:
  1. Build version A with `HERES_SIGN_IDENTITY="<identity>" scripts/build.sh release`. In a second copy, raise the version with `scripts/bump-version.sh` and build version B the same way.
  2. Package B as `package.sh` does: `heres-<B>/Heres.app` in `heres-<B>-arm64.tar.gz`, made with `tar --no-mac-metadata --no-xattrs -czf`, and its checksum with `shasum -a 256`. Write a file feed naming B with `file://` assets.
  3. Copy A to `<scratch>/Apps/Heres.app` and open it with `open --env HERES_UPDATE_FEED=file:///<feed> <scratch>/Apps/Heres.app`.
  4. Check for Updates…, then Install and Relaunch: Heres quits and reopens, About Heres shows B, `<scratch>/Apps/Heres.app` holds B, and no staging folder is left beside it.
  5. A tampered archive, and B signed ad hoc, each fail with Download… and leave A in place.
- `swift run make-fixtures --from <repo>` records a real repo into `web/dev-fixtures/` (not committed), shown with `?mock=<name>`.
- `claude --plugin-dir build/Heres.app/Contents/Resources/plugin` loads the built plugin for one session. Not beside an installed `heres` plugin: two plugins of the same name register one set of hooks.

A Swift shell runs a fixed set of git commands and hosts the web UI (`web/`) in a WKWebView; the UI parses git's output, lays out the graph and renders the views. [`CLAUDE.md`](../CLAUDE.md) describes the architecture and its rules, and [`feature-plans/`](../feature-plans/README.md) holds the implementation plans, kept as design records.

## Website

- `site/` holds the website's page, styles and sitemap. `scripts/build-site.sh` assembles it with the branding images into `build/site/`, and `scripts/build-site.sh --serve` also serves it on `127.0.0.1:8766`.
- `.github/workflows/pages.yml` deploys it to GitHub Pages, at `https://heres.dev/`, when a push to `main` changes `site/`, `branding/`, the script or the workflow, and from Actions › Pages › Run workflow. It needs Settings › Pages › Source set to GitHub Actions and Custom domain set to `heres.dev`. The domain's records on Cloudflare point to GitHub Pages and are DNS only, not proxied.
- `branding/social-preview.png`, the repository's social preview, is also the page's link preview.

## Releases

- A pull request made with `scripts/bump-version.sh <version>` bumps the version: the script sets `CFBundleShortVersionString` and `CFBundleVersion` in `resources/Info.plist` and the `version` in `plugin/.claude-plugin/plugin.json`, which a test keeps equal, and refuses a version that isn't higher. Merging it is the release: when CI passes on `main`, `.github/workflows/release.yml` tags `v<version>` on that commit, tests, signs, notarizes and packages the app as an archive and a disk image, publishes the GitHub release, and pushes the version and the disk image's sha256 to `Casks/heres.rb` in `trenchrun/homebrew-tap`. Actions › Release › Run workflow on `main` runs it on demand.
- One run at a time, each deciding from the state when it starts:
  - It releases the commit CI tested, or `main`'s tip for Run workflow, when its version has no published release. If the tag `v<version>` already exists, it releases the tag's commit instead.
  - It releases nothing when `main` has moved to another version, so a version `main` has moved past is never released, and does nothing when the release exists and the cask names its version.
  - It fails for a commit not on `main`, a version lower than the latest release, a tag `v<version>` on a commit that isn't on `main` or holds another version, or a tag that appeared on another commit while it ran.
- Retries:
  - Re-run failed jobs on the failed run, or Run workflow on `main`.
  - The next successful CI run on `main` retries a version without a release, or a cask behind it.
  - A tag `v<version>` pushed by hand, on a commit of `main` that holds the version, is the commit released. Pushing a tag doesn't start a release: one of the retries above does.
- To withdraw a release, merge a higher version first, then delete the release and its tag. A release deleted while its version is still `main`'s is published again by the next successful CI run.
- `scripts/package.sh` signs with `HERES_SIGN_IDENTITY`, a Developer ID Application identity in the keychain, and notarizes with `HERES_NOTARY_PROFILE`, a profile saved by `xcrun notarytool store-credentials`, or with an App Store Connect API key: `HERES_NOTARY_KEY` (the `.p8` file), `HERES_NOTARY_KEY_ID` and `HERES_NOTARY_ISSUER`. `--ad-hoc` packages without them, not for release.
- The workflow takes them from the repository secrets `DEVELOPER_ID_P12` (the identity's `.p12`, base64), `DEVELOPER_ID_P12_PASSWORD`, `NOTARY_KEY` (the `.p8`, base64), `NOTARY_KEY_ID` and `NOTARY_ISSUER_ID`.
- The cask update pushes to the tap with the repository secret `HOMEBREW_TAP_TOKEN`: a fine-grained personal access token with resource owner `trenchrun`, repository access only to `trenchrun/homebrew-tap`, and Contents read and write. Add it with `gh secret set HOMEBREW_TAP_TOKEN -R trenchrun/heres`. Without it the release still publishes and the `cask` job fails.
- Optionally, a ruleset on the tap's `main` that blocks force pushes and deletion, with no bypass, limits what a leaked token can rewrite.
