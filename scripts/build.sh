#!/bin/bash

# Builds the app and its heres command and assembles build/Heres.app, signed ad hoc.
# Usage: scripts/build.sh [debug|release], debug by default.
set -euo pipefail

config=${1:-debug}
case "$config" in
	debug | release) ;;
	*) echo "Usage: scripts/build.sh [debug|release]" >&2; exit 1 ;;
esac

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

swift build -c "$config" --product Heres
swift build -c "$config" --product heres-cli
bin=$(swift build -c "$config" --show-bin-path)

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

codesign --force --sign - "$app/Contents/Helpers/heres"
codesign --force --sign - "$app"
echo "$app"
