#!/bin/zsh
# Isolate update checks from the installed app, real feed and signing identity.
set -euo pipefail
umask 077
cd "${0:A:h}/../.."
dir=$(mktemp -d "${TMPDIR:-/tmp}/AirKnob-Updates-XXXXXX")
trap 'rm -rf -- "$dir"' EXIT
zsh Tools/sparkle.sh "$dir/vendor"
frameworks="$dir/vendor/Sparkle.xcframework/macos-arm64_x86_64"
cache="${TMPDIR:-/tmp}/AirKnobModules"
xcrun swiftc -module-cache-path "$cache" Tests/Updates/Key.swift -o "$dir/keygen"
public=$("$dir/keygen" "$dir/test.key")
xcrun swiftc -module-cache-path "$cache" -F "$frameworks" -framework Sparkle \
    -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' \
    App/Updates.swift App/Language.swift Tests/Updates/Probe.swift -o "$dir/Probe"
python3 Tests/Updates/feeds.py "$dir" "$public"
