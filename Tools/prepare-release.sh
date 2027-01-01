#!/bin/zsh
# Stage a local release only. No account login, network upload or GitHub mutation.
set -euo pipefail
adhoc=false
if [[ "${1:-}" == --ad-hoc ]]; then
    adhoc=true
    shift
fi
if (( $# < 2 || $# > 3 )); then
    print -u2 'Usage: zsh Tools/prepare-release.sh [--ad-hoc] /path/AirKnob.app notes.md [previous-appcast.xml]'
    exit 2
fi
app=${1:A}
notes=${2:A}
prior=${3:-}
if [[ -n "$prior" ]]; then prior=${prior:A}; fi
cd "${0:A:h}/.."
function release_error() { print -u2 -- "$1"; exit 1; }
[[ "${app:t}" == AirKnob.app && -f "$app/Contents/Info.plist" ]] || release_error "Expected AirKnob.app"
[[ -s "$notes" && "$notes" == *.md ]] || release_error "Provide Markdown release notes."
[[ -z "$prior" || ( -f "$prior" && -s "$prior" ) ]] || release_error "Provide the previous signed appcast."
plist="$app/Contents/Info.plist"
function release_value() { /usr/bin/plutil -extract "$1" raw "$plist"; }
version=$(release_value CFBundleShortVersionString)
build=$(release_value CFBundleVersion)
feed=$(release_value SUFeedURL)
key=$(release_value SUPublicEDKey)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$build" == <-> ]] || release_error "Expected a stable version such as 1.0.1."
[[ "$feed" == https://github.com/*/*/releases/latest/download/appcast.xml ]] || release_error "Check SUFeedURL."
repo=${feed%/releases/latest/download/appcast.xml}
for field in CFBundleIdentifier CFBundleShortVersionString CFBundleVersion SUFeedURL SUPublicEDKey; do
    [[ "$(release_value "$field")" == "$(plutil -extract "$field" raw Info.plist)" ]] || release_error "Mismatched $field"
done
for field in SURequireSignedFeed SUVerifyUpdateBeforeExtraction SURequireFeedBundleIdentifier; do
    [[ "$(release_value "$field")" == true ]] || release_error "Missing $field"
done
for field in SUAllowsAutomaticUpdates SUAutomaticallyUpdate SUAllowsPackageUpdates; do
    [[ "$(release_value "$field")" == false ]] || release_error "Unexpected $field"
done
[[ "$(release_value SUSignedFeedFailureExpirationInterval)" == 0 ]] || release_error "Signed feed verification must not expire."
dir=$(mktemp -d "${TMPDIR:-/tmp}/AirKnob-Release-XXXXXX")
trap 'rm -rf -- "$dir"' EXIT
if [[ "$adhoc" == true ]]; then
    zsh Tools/verify-adhoc.sh "$app"
else
    codesign --verify --deep --strict --all-architectures "$app"
    identity=${AIRKNOB_SIGN_IDENTITY:?Set the Developer ID Application signing fingerprint}
    [[ "$identity" =~ ^[A-Fa-f0-9]{40}$ ]] || release_error "Invalid signing identity."
    codesign -d --extract-certificates="$dir/cert" "$app"
    leaf=$(/usr/bin/shasum -a 1 "$dir/cert0" | awk '{print $1}')
    [[ "${(U)identity}" == "${(U)leaf}" ]] || release_error "Signing identity differs from the app."
    /usr/bin/openssl x509 -inform DER -in "$dir/cert0" -noout -subject -nameopt sep_multiline |
        grep -E '^[[:space:]]*CN[[:space:]]*=[[:space:]]*Developer ID Application:' >/dev/null ||
        release_error "A Developer ID Application signature is required."
    xcrun stapler validate "$app"
fi
# Ad hoc and certificate builds use the same mandatory Sparkle signatures.
zsh Tools/sparkle.sh "$dir/vendor"
tools="$dir/vendor/bin"
account=${AIRKNOB_SPARKLE_ACCOUNT:-AirKnob}
[[ "$("$tools/generate_keys" --account "$account" -p)" == "$key" ]] || release_error "Sparkle public key mismatch."
stage="$dir/artifacts"
mkdir -p "$stage" "$dir/image"
if [[ -n "$prior" ]]; then
    cp "$prior" "$stage/appcast.xml"
    "$tools/sign_update" --account "$account" --verify "$stage/appcast.xml"
    python3 Tools/verify-appcast.py "$plist" "$stage/appcast.xml" previous
fi
name="AirKnob-$version"
ditto -c -k --sequesterRsrc --keepParent "$app" "$stage/$name.zip"
cp "$notes" "$stage/$name.md"
"$tools/generate_appcast" --account "$account" --embed-release-notes --maximum-deltas 0 --maximum-versions 0 \
    --download-url-prefix "$repo/releases/download/v$version/" --link "$repo" "$stage"
"$tools/sign_update" --account "$account" --verify "$stage/appcast.xml"
signature=$(python3 Tools/verify-appcast.py "$plist" "$stage/appcast.xml" current)
"$tools/sign_update" --account "$account" --verify "$stage/$name.zip" "$signature"
ditto "$app" "$dir/image/AirKnob.app"
ln -s /Applications "$dir/image/Applications"
disk="$dir/$name.dmg"
if [[ "$adhoc" == true ]]; then disk="$dir/$name-unnotarized.dmg"; fi
hdiutil create -quiet -volname AirKnob -format UDZO -srcfolder "$dir/image" "$disk"
if [[ "$adhoc" == false ]]; then
    codesign --timestamp --sign "$identity" "$disk"
    codesign --verify --strict "$disk"
fi
hdiutil verify -quiet "$disk"
mkdir -p dist
out=$(mktemp -d "$PWD/dist/$name-XXXXXX")
mv "$stage/$name.zip" "$stage/appcast.xml" "$disk" "$out/"
if [[ "$adhoc" == true ]]; then
    (cd "$out" && /usr/bin/shasum -a 256 "$name-unnotarized.dmg" "$name.zip" appcast.xml > SHA256SUMS)
    print -u2 'Staged locally. Ad hoc app in an unsigned DMG, not notarized by Apple. macOS may block launch or request access again.'
else
    print "Staged locally. Notarize and staple the disk image before distribution."
fi
print -r -- "$out"
