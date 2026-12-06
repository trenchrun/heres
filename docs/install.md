# Install

How to build Heres from source and install it, and what it needs to build and to run.

## Build from source

Requirements: macOS 14 or later on Apple Silicon, and Command Line Tools 16 or later or Xcode 16 or later. At runtime, Heres needs git 2.36 or later, Homebrew's when installed, else Apple's; Apple's git from Command Line Tools 16 or Xcode 16 qualifies.

```
scripts/build.sh release
scripts/install.sh
```

`build.sh` builds `build/Heres.app`. `install.sh` builds it, copies it to `~/Applications`, links the `heres` command into `~/.local/bin`, and prints how to add the [Claude Code plugin](claude-code.md#claude-code-plugin) from the checkout.
