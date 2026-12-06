#!/bin/bash

# Builds the release app, installs it in ~/Applications and links its heres command into ~/.local/bin, removes the skill
# links install.sh used to make, and prints how to add the Claude Code plugin from this checkout.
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

# the old skill links pointed at the skills Heres writes to its Application Support folder
bundle_id=$(plutil -extract CFBundleIdentifier raw -o - "$root/resources/Info.plist")
skills="$HOME/Library/Application Support/$bundle_id/skills"
configs=("$HOME/.claude")
if [[ -n "${CLAUDE_CONFIG_DIR:-}" ]]; then
	configs+=("$CLAUDE_CONFIG_DIR")
fi
seen=""
for config in "${configs[@]}"; do
	[[ -d "$config" ]] || continue
	resolved=$(cd "$config" && pwd -P)
	if [[ "$seen" == *"|$resolved|"* ]]; then
		continue
	fi
	seen+="|$resolved|"
	for name in heres heres-links; do
		link="$config/skills/$name"
		if [[ -L "$link" && "$(readlink "$link")" == "$skills/$name" ]]; then
			rm "$link"
			echo "Removed the skill link $link"
		elif [[ -e "$link" || -L "$link" ]]; then
			echo "Left $link: install.sh didn't make it"
		fi
	done
done

cat <<EOF

To add the Claude Code plugin from this checkout:
  claude plugin marketplace add "$root"
  claude plugin install heres@heres
Each later install.sh reaches the plugin from the next Claude Code session.
Hooks or a heres MCP server added by hand run beside the plugin's; the migration in the docs removes them:
  $root/docs/claude-code.md#migrating-from-the-hand-added-setup
EOF
