#!/bin/zsh
# Build exactly one universal application. Signing does not change the source or compiler options.
set -euo pipefail
cd "${0:A:h}"
export LC_ALL=C
if (( $# > 1 )); then
    print -u2 'Usage: zsh build.sh [--ad-hoc | --test-build | update | --migrate | --release]'
    exit 2
fi
# Even an empty signing variable signals intent to use a certificate. Never
# silently switch a misconfigured certificate build to ad hoc signing.
mode=${1-update}
if (( $# == 0 && ! ${+AIRKNOB_SIGN_IDENTITY} && ! ${+AIRKNOB_TEAM_ID} )); then
    mode=--ad-hoc
fi
identity=${AIRKNOB_SIGN_IDENTITY:-}
team=${AIRKNOB_TEAM_ID:-}
signer=
version=$(/usr/bin/plutil -extract CFBundleShortVersionString raw Info.plist)
installed=/Applications/AirKnob.app
if [[ ! -d "$installed" && -d /Applications/Knob.app ]]; then
    if [[ "$(plutil -extract CFBundleIdentifier raw /Applications/Knob.app/Contents/Info.plist 2>/dev/null)" == local.antimusic.MusicKnob ]]; then
        installed=/Applications/Knob.app
    fi
fi
cache="${TMPDIR:-/tmp}/AirKnobModules"
dir=$(mktemp -d "${TMPDIR:-/tmp}/AirKnob-XXXXXX")
app="$dir/AirKnob.app"
trap 'rm -rf -- "$dir"' EXIT
case "$mode" in
    --ad-hoc|--test-build) identity=- ;;
    update|--migrate|--release)
        # Do not infer a signing identity from a previous installation or another team.
        [[ "$identity" =~ ^[a-fA-F0-9]{40}$ && "$team" =~ ^[A-Z0-9]{10}$ ]] || {
            print -u2 "Specify AIRKNOB_SIGN_IDENTITY (SHA-1) and AIRKNOB_TEAM_ID. See README.md."
            exit 2
        }
        identity=${(U)identity}
        signer=$(/usr/bin/security find-identity -v -p codesigning | /usr/bin/awk -v key="$identity" '$2==key { print $0 }')
        [[ -n "$signer" ]] || { print -u2 "No valid signing identity for the specified fingerprint."; exit 2; }
        if [[ "$mode" == --release && "$signer" != *'"Developer ID Application:'* ]]; then
            print -u2 "A Developer ID Application certificate is required for --release."
            exit 2
        fi
        # Match the public leaf against the selected team before any private-key operation.
        /usr/bin/security find-certificate -a -p -c 'Apple Development:' > "$dir/leaves.pem" || true
        /usr/bin/security find-certificate -a -p -c 'Developer ID Application:' >> "$dir/leaves.pem" || true
        /usr/bin/awk -v base="$dir/" '/BEGIN CERTIFICATE/{n++; f=base n ".pem"} f{print > f} /END CERTIFICATE/{close(f);f=""}' "$dir/leaves.pem"
        matched=false
        for cert in "$dir"/[0-9]*.pem(N); do
            fingerprint=$(/usr/bin/openssl x509 -in "$cert" -noout -fingerprint -sha1 | /usr/bin/cut -d= -f2 | /usr/bin/tr -d :)
            [[ "$fingerprint" == "$identity" ]] || continue
            subject=$(/usr/bin/openssl x509 -in "$cert" -noout -subject -nameopt sep_multiline)
            if print -r -- "$subject" | /usr/bin/grep -Eq "^[[:space:]]*OU[[:space:]]*=[[:space:]]*$team$"; then
                matched=true
                break
            fi
        done
        [[ "$matched" == true ]] || { print -u2 "Certificate does not belong to the selected team."; exit 2; }
        ;;
    *) print -u2 'Usage: zsh build.sh [--ad-hoc | --test-build | update | --migrate | --release]'; exit 2 ;;
esac

zsh Tools/sparkle.sh "$dir/vendor"
frameworks="$dir/vendor/Sparkle.xcframework/macos-arm64_x86_64"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$dir/AirKnob.iconset" "$app/Contents/Frameworks"
framework="$app/Contents/Frameworks/Sparkle.framework"
/usr/bin/ditto "$frameworks/Sparkle.framework" "$framework"
cp -X "$dir/vendor/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE.txt"
xcrun swiftc -module-cache-path "$cache" -parse-as-library Tools/Icon.swift -o "$dir/icon"
"$dir/icon" Resources/AirKnob.png "$dir/AirKnob.iconset"
iconutil -c icns "$dir/AirKnob.iconset" -o "$app/Contents/Resources/AirKnob.icns"
cp -X Info.plist "$app/Contents/"
cp -X LICENSE "$app/Contents/Resources/LICENSE.txt"
for lang in en zh-Hans; do
    mkdir -p "$app/Contents/Resources/$lang.lproj"
    plutil -convert binary1 -o "$app/Contents/Resources/$lang.lproj/InfoPlist.strings" \
        "Resources/$lang.lproj/InfoPlist.strings"
done
sources=(App/*.swift AppleMusic/*.swift AirPlay/*.swift Hardware/*.swift
         Hardware/HID/*.swift Hardware/Devices/*.swift Hardware/Keyboard/*.swift)
for arch in arm64 x86_64; do
    xcrun swiftc -O -module-name AirKnob -file-prefix-map "$PWD"=. -module-cache-path "$cache" \
        -F "$frameworks" -framework Sparkle -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' \
        -target "$arch-apple-macosx14.0" "${sources[@]}" -o "$dir/AirKnob-$arch"
done
xcrun lipo -create "$dir/AirKnob-arm64" "$dir/AirKnob-x86_64" -output "$app/Contents/MacOS/AirKnob"
for arch in arm64 x86_64; do
    xcrun lipo "$app/Contents/MacOS/AirKnob" -verify_arch "$arch"
done
timestamp=(--timestamp=none)
if [[ "$mode" == --release || "${signer:-}" == *'"Developer ID Application:'* ]]; then timestamp=(--timestamp); fi
# Ad hoc signatures have no Team ID for matching the embedded framework.
# Keep hardened runtime and library validation on every identity-signed build.
runtime=(--options runtime)
if [[ "$identity" == - ]]; then runtime=(); fi
helper="$framework/Versions/B"
for component in "$helper/XPCServices/Installer.xpc" "$helper/XPCServices/Downloader.xpc" \
                 "$helper/Autoupdate" "$helper/Updater.app" "$framework"; do
    preserve=()
    if [[ "$component" == */Downloader.xpc ]]; then preserve=(--preserve-metadata=entitlements); fi
    codesign --force --sign "$identity" "${runtime[@]}" "${timestamp[@]}" "${preserve[@]}" "$component"
done
codesign --force --sign "$identity" "${runtime[@]}" --entitlements AirKnob.entitlements \
    "${timestamp[@]}" "$app"
if [[ "$identity" == - ]]; then
    zsh Tools/verify-adhoc.sh "$app"
    print -u2 'Ad hoc build. No Apple notarization. macOS may ask for access again after an update.'
else
    codesign --verify --deep --strict --all-architectures "$app"
    codesign --verify --strict --all-architectures -R="anchor apple generic and identifier \"local.antimusic.MusicKnob\" and certificate leaf[subject.OU] = \"$team\"" "$app"
    if [[ "$mode" == update && -d "$installed" ]]; then
        zsh verify-update.sh "$installed" "$app"
    fi
fi
mkdir -p build
out=$(mktemp -d "$PWD/build/AirKnob-$version-XXXXXX")
mv "$app" "$out/AirKnob.app"
print -r -- "$out/AirKnob.app"
