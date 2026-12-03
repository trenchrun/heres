#!/bin/bash

# Builds the release app and installs it in ~/Applications, replacing any previous copy, links its heres command
# into ~/.local/bin, and links the heres and heres-links skills, which Heres writes to its Application Support folder, into
# ~/.claude/skills and $CLAUDE_CONFIG_DIR/skills.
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

bundle_id=$(plutil -extract CFBundleIdentifier raw -o - "$root/resources/Info.plist")
skills="$HOME/Library/Application Support/$bundle_id/skills"
names=(heres heres-links)
configs=("$HOME/.claude")
if [[ -n "${CLAUDE_CONFIG_DIR:-}" ]]; then
	configs+=("$CLAUDE_CONFIG_DIR")
fi
linked=""
for config in "${configs[@]}"; do
	if [[ ! -d "$config" ]]; then
		echo "Skipped the skill links: $config doesn't exist"
		continue
	fi
	resolved=$(cd "$config" && pwd -P)
	if [[ "$linked" == *"|$resolved|"* ]]; then
		continue
	fi
	linked+="|$resolved|"
	mkdir -p "$config/skills"
	for name in "${names[@]}"; do
		if [[ -e "$config/skills/$name" && ! -L "$config/skills/$name" ]]; then
			echo "$config/skills/$name exists and isn't a link; not replacing it" >&2
			exit 1
		fi
	done
	for name in "${names[@]}"; do
		ln -sfn "$skills/$name" "$config/skills/$name"
		echo "Linked $config/skills/$name to $skills/$name"
	done
done
echo "The skill links resolve once Heres has run: it writes the skills at each launch."
