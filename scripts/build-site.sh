#!/bin/bash

# Assembles the website from site/ and the branding images into build/site/, which pages.yml deploys to GitHub Pages.
# Usage: scripts/build-site.sh [--serve [port]], serving the result on 127.0.0.1, 8766 by default.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
out="$root/build/site"

rm -rf "$out"
mkdir -p "$out/screenshots"
cp -R "$root/site/." "$out/"
cp "$root"/branding/screenshots/*.png "$out/screenshots/"
cp "$root"/branding/{icon,wordmark-light,wordmark-dark}.svg "$root/branding/social-preview.png" "$out/"
echo "$out"

if [[ "${1:-}" == --serve ]]; then
	port=${2:-8766}
	if [[ ! "$port" =~ ^[0-9]+$ ]]; then
		echo "Usage: scripts/build-site.sh [--serve [port]]" >&2
		exit 1
	fi
	echo "http://127.0.0.1:$port/"
	exec python3 -m http.server "$port" --bind 127.0.0.1 --directory "$out"
elif [[ $# -gt 0 ]]; then
	echo "Usage: scripts/build-site.sh [--serve [port]]" >&2
	exit 1
fi
