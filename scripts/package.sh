#!/bin/bash

# Builds the release app with a Developer ID, notarizes, staples and checks it, and packages it with LICENSE and README.md as dist/heres-<version>-arm64.tar.gz.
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

if ! $adhoc; then
	ditto -c -k --keepParent "$app" "$stage/Heres.zip"
	echo "Notarizing; Apple usually answers within minutes"
	# the JSON result, not notarytool's exit status, decides: it names the submission and how it ended
	xcrun notarytool submit "$stage/Heres.zip" "${notary[@]}" --wait --output-format json >"$stage/notarization.json" || true
	id=$(plutil -extract id raw -o - "$stage/notarization.json" 2>/dev/null) ||
		fail "notarytool didn't submit the app: $(cat "$stage/notarization.json")"
	status=$(plutil -extract status raw -o - "$stage/notarization.json")
	if [[ "$status" != Accepted ]]; then
		xcrun notarytool log "$id" "${notary[@]}" >&2 || true
		fail "Apple's notarization of submission $id ended as $status"
	fi
	xcrun stapler staple "$app" || fail "stapler couldn't staple the notarization ticket to the app"
	xcrun stapler validate "$app" || fail "the app's stapled ticket doesn't validate"
	assessment=$(spctl --assess --type execute --verbose=2 "$app" 2>&1) || fail "Gatekeeper rejects the app: $assessment"
	grep -q 'source=Notarized Developer ID' <<<"$assessment" || fail "Gatekeeper doesn't accept the app as notarized: $assessment"
fi

name="heres-$version"
archive="$name-arm64.tar.gz"
mkdir "$stage/$name"
ditto "$app" "$stage/$name/Heres.app"
cp LICENSE README.md "$stage/$name/"

rm -rf dist
mkdir dist
tar --no-mac-metadata --no-xattrs -czf "dist/$archive" -C "$stage" "$name"
(cd dist && shasum -a 256 "$archive" >"$archive.sha256")

if $adhoc; then
	echo "ad hoc signed, not notarized: not for release"
fi
echo "archive: $root/dist/$archive"
echo "sha256:  $(cut -d ' ' -f 1 "dist/$archive.sha256")"
echo "url:     https://github.com/trenchrun/heres/releases/download/v$version/$archive"
