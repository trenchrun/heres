#!/bin/bash

# Builds the release app and installs it in ~/Applications, replacing any previous copy, links its heres command
# into ~/.local/bin, and links the heres skill into ~/.claude/skills and $CLAUDE_CONFIG_DIR/skills.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
"$root/scripts/build.sh" release

dest="$HOME/Applications"
mkdir -p "$dest"
rm -rf "$dest/Heres.app"
ditto "$root/build/Heres.app" "$dest/Heres.app"
echo "Installed $dest/Heres.app"

links="$HOME/.local/bin"
mkdir -p "$links"
if [[ -e "$links/heres" && ! -L "$links/heres" ]]; then
	echo "$links/heres exists and isn't a link; not replacing it" >&2
	exit 1
fi
ln -sfn "$dest/Heres.app/Contents/Helpers/heres" "$links/heres"
echo "Linked $links/heres"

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
	if [[ -e "$config/skills/heres" && ! -L "$config/skills/heres" ]]; then
		echo "$config/skills/heres exists and isn't a link; not replacing it" >&2
		exit 1
	fi
	ln -sfn "$root/skills/heres" "$config/skills/heres"
	echo "Linked $config/skills/heres"
done
