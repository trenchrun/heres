#!/bin/bash

# Builds the release app and installs it in ~/Applications, replacing any previous copy,
# and links the gitview launcher into ~/.local/bin.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
"$root/scripts/build.sh" release

dest="$HOME/Applications"
mkdir -p "$dest"
rm -rf "$dest/gitview.app"
ditto "$root/build/gitview.app" "$dest/gitview.app"
echo "Installed $dest/gitview.app"

links="$HOME/.local/bin"
mkdir -p "$links"
if [[ -e "$links/gitview" && ! -L "$links/gitview" ]]; then
	echo "$links/gitview exists and isn't a link; not replacing it" >&2
	exit 1
fi
ln -sfn "$root/bin/gitview" "$links/gitview"
echo "Linked $links/gitview"
