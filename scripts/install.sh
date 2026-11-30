#!/bin/bash

# Builds the release app and installs it in ~/Applications, replacing any previous copy.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
"$root/scripts/build.sh" release

dest="$HOME/Applications"
mkdir -p "$dest"
rm -rf "$dest/gitview.app"
ditto "$root/build/gitview.app" "$dest/gitview.app"
echo "Installed $dest/gitview.app"
