#!/bin/bash

# Builds the release app, checks its signatures, architecture and minimum macOS, and packages it with LICENSE and README.md
# as dist/heres-<version>-arm64.tar.gz with its sha256, for the GitHub release the Homebrew formula downloads.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

fail() {
	echo "package.sh: $1" >&2
	exit 1
}

version=$(plutil -extract CFBundleShortVersionString raw -o - resources/Info.plist)
scripts/build.sh release

app="$root/build/Heres.app"
helper="$app/Contents/Helpers/heres"
codesign --verify --deep --strict "$app" || fail "the app's signature doesn't verify"
[[ -f "$helper" ]] || fail "the app has no Contents/Helpers/heres"
codesign --verify --strict "$helper" || fail "Contents/Helpers/heres isn't signed"
[[ -d "$app/Contents/Resources/plugin" ]] || fail "the app has no Contents/Resources/plugin"
for executable in "$app/Contents/MacOS/Heres" "$helper"; do
	archs=$(lipo -archs "$executable")
	[[ "$archs" == arm64 ]] || fail "$executable is built for $archs, not arm64 only"
	minos=$(vtool -show-build "$executable" | awk '$1 == "minos" { print $2 }')
	[[ "$minos" == 14.0 ]] || fail "$executable needs macOS ${minos:-(unknown)}, not 14.0"
done

name="heres-$version"
archive="$name-arm64.tar.gz"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/$name"
ditto "$app" "$stage/$name/Heres.app"
cp LICENSE README.md "$stage/$name/"

rm -rf dist
mkdir dist
tar --no-mac-metadata --no-xattrs -czf "dist/$archive" -C "$stage" "$name"
(cd dist && shasum -a 256 "$archive" >"$archive.sha256")

echo "archive: $root/dist/$archive"
echo "sha256:  $(cut -d ' ' -f 1 "dist/$archive.sha256")"
echo "url:     https://github.com/trenchrun/heres/releases/download/v$version/$archive"
