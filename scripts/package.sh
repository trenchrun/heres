#!/bin/bash

# Builds the release app with a Developer ID, notarizes it, and packages it as dist/heres-<version>-arm64.tar.gz, with LICENSE and README.md, and as a .dmg.
# Usage: scripts/package.sh [--ad-hoc], with the credentials docs/development.md's Releases names; --ad-hoc skips them and notarization, not for release.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

fail() {
	echo "package.sh: $1" >&2
	exit 1
}

adhoc=false
case "${1:-}" in
	"") ;;
	--ad-hoc) adhoc=true ;;
	*) echo "Usage: scripts/package.sh [--ad-hoc]" >&2; exit 1 ;;
esac

notary=()
if $adhoc; then
	unset HERES_SIGN_IDENTITY
else
	[[ -n "${HERES_SIGN_IDENTITY:-}" ]] || fail "HERES_SIGN_IDENTITY isn't set: name a Developer ID Application identity, or pass --ad-hoc"
	if [[ -n "${HERES_NOTARY_PROFILE:-}" ]]; then
		notary=(--keychain-profile "$HERES_NOTARY_PROFILE")
	elif [[ -n "${HERES_NOTARY_KEY:-}" && -n "${HERES_NOTARY_KEY_ID:-}" && -n "${HERES_NOTARY_ISSUER:-}" ]]; then
		notary=(--key "$HERES_NOTARY_KEY" --key-id "$HERES_NOTARY_KEY_ID" --issuer "$HERES_NOTARY_ISSUER")
	else
		fail "no notarytool credentials: set HERES_NOTARY_PROFILE, or HERES_NOTARY_KEY, HERES_NOTARY_KEY_ID and HERES_NOTARY_ISSUER"
	fi
fi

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
	if ! $adhoc; then
		signature=$(codesign --display --verbose=2 "$executable" 2>&1)
		grep -q '^CodeDirectory .*(runtime)' <<<"$signature" || fail "$executable isn't signed with the hardened runtime"
	fi
done

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

# submits a file for notarization and waits; fails with Apple's log unless Apple accepts it
notarize() {
	echo "Notarizing $(basename "$1"); Apple usually answers within minutes"
	# the JSON result, not notarytool's exit status, decides: it names the submission and how it ended
	xcrun notarytool submit "$1" "${notary[@]}" --wait --output-format json >"$stage/notarization.json" || true
	local id status
	id=$(plutil -extract id raw -o - "$stage/notarization.json" 2>/dev/null) ||
		fail "notarytool didn't submit $(basename "$1"): $(cat "$stage/notarization.json")"
	status=$(plutil -extract status raw -o - "$stage/notarization.json")
	if [[ "$status" != Accepted ]]; then
		xcrun notarytool log "$id" "${notary[@]}" >&2 || true
		fail "Apple's notarization of $(basename "$1"), submission $id, ended as $status"
	fi
}

# staples a notarized file's ticket and checks that Gatekeeper, assessing it with the given spctl options, accepts it as notarized
staple() {
	local file=$1 assessment
	shift
	xcrun stapler staple "$file" || fail "stapler couldn't staple the notarization ticket to $file"
	xcrun stapler validate "$file" || fail "the stapled ticket of $file doesn't validate"
	assessment=$(spctl --assess "$@" --verbose=2 "$file" 2>&1) || fail "Gatekeeper rejects $file: $assessment"
	grep -q 'source=Notarized Developer ID' <<<"$assessment" || fail "Gatekeeper doesn't accept $file as notarized: $assessment"
}

if ! $adhoc; then
	ditto -c -k --keepParent "$app" "$stage/Heres.zip"
	notarize "$stage/Heres.zip"
	staple "$app" --type execute
fi

name="heres-$version"
archive="$name-arm64.tar.gz"
dmg="$name-arm64.dmg"
rm -rf dist
mkdir dist

mkdir "$stage/$name"
ditto "$app" "$stage/$name/Heres.app"
cp LICENSE README.md "$stage/$name/"
tar --no-mac-metadata --no-xattrs -czf "dist/$archive" -C "$stage" "$name"

mkdir "$stage/dmg"
ditto "$app" "$stage/dmg/Heres.app"
ln -s /Applications "$stage/dmg/Applications"
# hdiutil create sometimes fails with "Resource busy" on GitHub's macOS runners
for attempt in 1 2 3; do
	if hdiutil create -quiet -ov -volname Heres -srcfolder "$stage/dmg" -format ULFO "dist/$dmg"; then
		break
	elif [[ $attempt == 3 ]]; then
		fail "hdiutil couldn't create the disk image"
	fi
	sleep 5
done
if ! $adhoc; then
	codesign --sign "$HERES_SIGN_IDENTITY" --timestamp "dist/$dmg"
	notarize "dist/$dmg"
	staple "dist/$dmg" --type open --context context:primary-signature
fi

(cd dist && shasum -a 256 "$archive" >"$archive.sha256" && shasum -a 256 "$dmg" >"$dmg.sha256")

if $adhoc; then
	echo "ad hoc signed, not notarized: not for release"
fi
echo "archive: $root/dist/$archive"
echo "sha256:  $(cut -d ' ' -f 1 "dist/$archive.sha256")"
echo "url:     https://github.com/trenchrun/heres/releases/download/v$version/$archive"
echo "dmg:     $root/dist/$dmg"
echo "sha256:  $(cut -d ' ' -f 1 "dist/$dmg.sha256")"
