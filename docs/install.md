# Install

How to install Heres with Homebrew, from a download or by building it from source, what it needs to build and to run, and how to update and uninstall it.

## Homebrew

```sh
brew install trenchrun/tap/heres
```

Requirements: macOS 14 or later on Apple Silicon. At runtime, Heres needs git 2.36 or later, as under [Build from source](#build-from-source).

The cask installs Heres in `/Applications` and links the `heres` command into Homebrew's `bin`. To switch from the formula, which Heres used before 0.1.1, run `brew uninstall heres`, then the command above.

If `heres` is on your PATH twice, from `scripts/install.sh`'s link in `~/.local/bin` and from Homebrew, the first in PATH wins. `which -a heres` lists both.

## Download

Download `heres-<version>-arm64.dmg` from [GitHub Releases](https://github.com/trenchrun/heres/releases/latest), open it and drag Heres to Applications. The app and the disk image are signed with a Developer ID and notarized by Apple, so they open without a warning. Requirements as for Homebrew.

The [Claude Code plugin](claude-code.md#claude-code-plugin) runs the `heres` command inside the app. To use `heres` in a terminal, link it into a folder on your PATH, such as `~/.local/bin`:

```sh
ln -s /Applications/Heres.app/Contents/Helpers/heres ~/.local/bin/heres
```

## Build from source

Requirements: macOS 14 or later on Apple Silicon, and Command Line Tools 16 or later or Xcode 16 or later. At runtime, Heres needs git 2.36 or later, Homebrew's when installed, else Apple's; Apple's git from Command Line Tools 16 or Xcode 16 qualifies.

```
scripts/build.sh release
scripts/install.sh
```

`build.sh` builds `build/Heres.app`, signed ad hoc; built on your Mac, it opens normally. `install.sh` builds it, copies it to `~/Applications`, links the `heres` command into `~/.local/bin`, and prints how to add the [Claude Code plugin](claude-code.md#claude-code-plugin) from the checkout.

## Updating

Heres checks GitHub Releases for a new version at launch and once a day, unless you turn the switch off in [Settings](settings.md#setup)' Updates row, and Heres ▸ Check for Updates… or that row's Check Now checks at any time. A new version opens a window with its release notes and Install and Relaunch, which downloads the new version, checks that it is the release GitHub lists and is signed by Heres' developer, replaces Heres with it and reopens it. Heres asks first when windows hold comments not sent yet. Skip This Version stops the automatic checks from showing it. If the install fails, Heres stays as it was and offers Download…, which opens the new version's disk image.

A copy that can't update itself has automatic checks off, and Check for Updates… says why: installed with Homebrew, built from source, or running from its disk image or a folder you can't change. Update it with `brew upgrade heres`; for a download, the new version's disk image, its app dragged over the old one; or for a build from source, `git pull` and `scripts/install.sh`. The [Claude Code plugin](claude-code.md#claude-code-plugin) follows in the next Claude Code session.

## Uninstalling

1. Remove the Claude Code plugin first, as [Uninstalling](claude-code.md#uninstalling) describes.
2. `brew uninstall heres`; for a download, delete `/Applications/Heres.app` and the `heres` link you made; or for a build from source, delete `~/Applications/Heres.app` and the `~/.local/bin/heres` link.
3. Optionally, remove `~/Library/Application Support/io.github.trenchrun.heres`, which holds the settings, the skills and the session records, and run `defaults delete io.github.trenchrun.heres`. `brew uninstall --zap heres` does both, and removes Heres' caches.
