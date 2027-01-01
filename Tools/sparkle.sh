#!/bin/zsh
# Pin the same archive and checksum used by the official Swift package.
# https://github.com/sparkle-project/Sparkle/blob/2.11.2/Package.swift
set -euo pipefail
version=2.11.2
checksum=0510ce38ba0f7404ea1898c90eb6126990f995fca74e6d0e6145651e5896fa68
url="https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-for-Swift-Package-Manager.zip"
destination=${1:?Specify an empty destination for Sparkle}
[[ ! -e "$destination" && ! -L "$destination" ]] || { print -u2 "Destination exists"; exit 1; }
archive=${AIRKNOB_SPARKLE_ARCHIVE:-"$HOME/Library/Caches/AirKnob/Sparkle-$version.zip"}
temp=$(mktemp -d "${TMPDIR:-/tmp}/AirKnob-Sparkle-XXXXXX")
trap 'rm -rf -- "$temp"' EXIT
if [[ -f "$archive" ]]; then
    /bin/cp "$archive" "$temp/package.zip"
elif [[ -n "${AIRKNOB_SPARKLE_ARCHIVE:-}" ]]; then
    print -u2 "AIRKNOB_SPARKLE_ARCHIVE is missing."
    exit 2
else
    /usr/bin/curl --fail --location --silent --show-error --retry 2 --max-time 120 \
        --proto '=https' --proto-redir '=https' "$url" -o "$temp/package.zip"
fi
actual=$(/usr/bin/shasum -a 256 "$temp/package.zip" | /usr/bin/awk '{print $1}')
[[ "$actual" == "$checksum" ]] || { print -u2 "Sparkle checksum mismatch. Build stopped."; exit 3; }
if [[ ! -e "$archive" && -z "${AIRKNOB_SPARKLE_ARCHIVE:-}" ]]; then
    /bin/mkdir -p "${archive:h}"
    /bin/cp -n "$temp/package.zip" "$archive"
fi
/usr/bin/ditto -x -k "$temp/package.zip" "$destination"
[[ -f "$destination/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/Sparkle" ]]
