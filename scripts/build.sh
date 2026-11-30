#!/bin/bash

# Builds the app and assembles build/gitview.app, signed ad hoc.
# Usage: scripts/build.sh [debug|release], debug by default.
set -euo pipefail

config=${1:-debug}
case "$config" in
	debug | release) ;;
	*) echo "Usage: scripts/build.sh [debug|release]" >&2; exit 1 ;;
esac

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

swift build -c "$config" --product gitview
bin=$(swift build -c "$config" --show-bin-path)

app="$root/build/gitview.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/gitview" "$app/Contents/MacOS/gitview"
cp resources/Info.plist "$app/Contents/Info.plist"
cp -R web "$app/Contents/Resources/web"
rm -rf "$app/Contents/Resources/web/test" "$app/Contents/Resources/web/dev-fixtures"

codesign --force --sign - "$app"
echo "$app"
