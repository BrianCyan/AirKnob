#!/bin/zsh
# After fetching Sparkle, tests use local fixtures and never run Music commands.
set -euo pipefail
cd "${0:A:h}"
dir=$(mktemp -d "${TMPDIR:-/tmp}/AirKnobChecks-XXXXXX")
trap 'rm -rf -- "$dir"' EXIT
cache="${TMPDIR:-/tmp}/AirKnobModules"
zsh Tools/sparkle.sh "$dir/vendor"
frameworks="$dir/vendor/Sparkle.xcframework/macos-arm64_x86_64"
plutil -lint Info.plist AirKnob.entitlements Resources/*.lproj/InfoPlist.strings
core=(AppleMusic/*.swift AirPlay/*.swift Hardware/*.swift Hardware/HID/*.swift
      Hardware/Devices/*.swift Hardware/Keyboard/*.swift)
xcrun swiftc -module-cache-path "$cache" -F "$frameworks" -typecheck -target "$(uname -m)-apple-macosx14.0" \
    App/*.swift "${core[@]}"
xcrun swiftc -module-cache-path "$cache" App/InputMode.swift App/Language.swift App/AccessGuidance.swift \
    "${core[@]}" Tests/*.swift -o "$dir/check"
for lang in en zh-Hans; do
    print "Checking $lang"
    "$dir/check" -knobLanguage "$lang"
done
