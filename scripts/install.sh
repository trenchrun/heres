#!/bin/bash

# Builds the release app and installs it in ~/Applications, replacing any previous copy, links its gitview command
# into ~/.local/bin, and links the gitview skill into ~/.claude/skills and $CLAUDE_CONFIG_DIR/skills.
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
ln -sfn "$dest/gitview.app/Contents/Helpers/gitview" "$links/gitview"
echo "Linked $links/gitview"

configs=("$HOME/.claude")
if [[ -n "${CLAUDE_CONFIG_DIR:-}" ]]; then
	configs+=("$CLAUDE_CONFIG_DIR")
fi
linked=""
for config in "${configs[@]}"; do
	if [[ ! -d "$config" ]]; then
		echo "Skipped the skill link: $config doesn't exist"
		continue
	fi
	resolved=$(cd "$config" && pwd -P)
	if [[ "$linked" == *"|$resolved|"* ]]; then
		continue
	fi
	linked+="|$resolved|"
	mkdir -p "$config/skills"
	if [[ -e "$config/skills/gitview" && ! -L "$config/skills/gitview" ]]; then
		echo "$config/skills/gitview exists and isn't a link; not replacing it" >&2
		exit 1
	fi
	ln -sfn "$root/skills/gitview" "$config/skills/gitview"
	echo "Linked $config/skills/gitview"
done
