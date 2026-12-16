#!/bin/bash

# Sets the release version: CFBundleShortVersionString and CFBundleVersion in resources/Info.plist, and version in the plugin and MCP bundle manifests.
# Usage: scripts/bump-version.sh <major>.<minor>.<patch>, higher than the current version; it edits the files only, without git.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

info=resources/Info.plist
manifests=(plugin/.claude-plugin/plugin.json mcpb/manifest.json)
form='<major>.<minor>.<patch>, each part 0 or a number without a leading zero'
pattern='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
key_line='"version"[[:space:]]*:'
value_line='^([[:space:]]*"version"[[:space:]]*:[[:space:]]*")[^"]*("[[:space:]]*,?[[:space:]]*)$'

fail() {
	echo "bump-version.sh: $1" >&2
	exit 1
}

if [[ $# -ne 1 ]]; then
	echo "Usage: scripts/bump-version.sh <major>.<minor>.<patch>" >&2
	exit 1
fi
version=$1
[[ $version =~ $pattern ]] || fail "\"$version\" isn't a version: expected $form"
new=("${BASH_REMATCH[@]:1}")

current=$(plutil -extract CFBundleShortVersionString raw -o - "$info") || fail "$info has no CFBundleShortVersionString"
[[ $current =~ $pattern ]] || fail "$info's CFBundleShortVersionString \"$current\" isn't $form"
old=("${BASH_REMATCH[@]:1}")

# Parts have no leading zeros, so the longer of two parts is the higher number, and parts of equal length compare as text.
higher=false
for i in 0 1 2; do
	a=${new[i]} b=${old[i]}
	[[ $a == "$b" ]] && continue
	if ((${#a} > ${#b})) || { ((${#a} == ${#b})) && [[ $a > $b ]]; }; then
		higher=true
	fi
	break
done
$higher || fail "$version isn't higher than the current version $current"

for manifest in "${manifests[@]}"; do
	if [[ $(grep -c "$key_line" "$manifest") != 1 ]] || ! grep -Eq "$value_line" "$manifest" \
		|| ! plutil -extract version raw -o - "$manifest" >/dev/null 2>&1; then
		fail "$manifest must have exactly one line holding its top-level \"version\" key and string value"
	fi
done

plutil -replace CFBundleShortVersionString -string "$version" "$info"
plutil -replace CFBundleVersion -string "$version" "$info"

# Only the value on a manifest's version line changes, keeping the rest of its bytes.
edited=$(mktemp)
trap 'rm -f "$edited"' EXIT
for manifest in "${manifests[@]}"; do
	sed -E "s/$value_line/\\1$version\\2/" "$manifest" >"$edited"
	cat "$edited" >"$manifest"
done

for check in "$info CFBundleShortVersionString" "$info CFBundleVersion" "${manifests[@]/%/ version}"; do
	read -r file key <<<"$check"
	found=$(plutil -extract "$key" raw -o - "$file") || fail "$file has no $key after the edit"
	[[ $found == "$version" ]] || fail "$file's $key is \"$found\" after the edit, not $version"
done

echo "$current → $version"
