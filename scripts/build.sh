#!/bin/bash

# Builds the app and its heres command and assembles build/Heres.app, signed ad hoc, or by HERES_SIGN_IDENTITY, a Developer ID, with the hardened runtime.
# Usage: scripts/build.sh [debug|release] [--disable-sandbox], debug by default; --disable-sandbox builds inside a sandbox, such as Homebrew's.
set -euo pipefail

config=debug
flags=()
for arg in "$@"; do
	case "$arg" in
		debug | release) config=$arg ;;
		--disable-sandbox) flags+=(--disable-sandbox) ;;
		*) echo "Usage: scripts/build.sh [debug|release] [--disable-sandbox]" >&2; exit 1 ;;
	esac
done

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

# bash 3.2 treats an empty array as unbound under set -u
swift build -c "$config" ${flags[@]+"${flags[@]}"} --product Heres
swift build -c "$config" ${flags[@]+"${flags[@]}"} --product heres-cli
bin=$(swift build -c "$config" ${flags[@]+"${flags[@]}"} --show-bin-path)

app="$root/build/Heres.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
cp "$bin/Heres" "$app/Contents/MacOS/Heres"
cp "$bin/heres-cli" "$app/Contents/Helpers/heres"
cp resources/Info.plist "$app/Contents/Info.plist"
cp resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp -R web "$app/Contents/Resources/web"
rm -rf "$app/Contents/Resources/web/test" "$app/Contents/Resources/web/dev-fixtures"
cp -R skills "$app/Contents/Resources/skills"
cp -R plugin "$app/Contents/Resources/plugin"
mkdir -p "$app/Contents/Resources/plugin/skills"
cp -R skills/heres "$app/Contents/Resources/plugin/skills/heres"

if [[ -n "${HERES_SIGN_IDENTITY:-}" ]]; then
	sign=(--sign "$HERES_SIGN_IDENTITY" --options runtime --timestamp)
else
	sign=(--sign -)
fi
# the helper first: the app's signature seals its nested code
codesign --force "${sign[@]}" "$app/Contents/Helpers/heres"
codesign --force "${sign[@]}" "$app"
echo "$app"
