#!/bin/zsh
# Check the sealed app, Sparkle and its helpers without launching them.
# With two inputs this also tests for the same signed code in both copies.
set -euo pipefail
export LC_ALL=C
if (( $# < 1 || $# > 2 )); then
    print -u2 'Usage: zsh Tools/verify-adhoc.sh /path/AirKnob.app [other.app]'
    exit 2
fi
first=
for input in "$@"; do
    app=${input:A}
    framework="$app/Contents/Frameworks/Sparkle.framework"
    helper="$framework/Versions/B"
    /usr/bin/codesign --verify --deep --strict --all-architectures \
        -R='identifier "local.antimusic.MusicKnob"' "$app"
    [[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" == local.antimusic.MusicKnob ]] || {
        print -u2 'Unexpected application identifier.'
        exit 1
    }
    hashes=()
    for component in "$app" "$framework" "$helper/Autoupdate" "$helper/Updater.app" \
                     "$helper/XPCServices/Installer.xpc" "$helper/XPCServices/Downloader.xpc"; do
        for arch in arm64 x86_64; do
            # -r- shows the implicit, per-slice designated requirement as a
            # comment. Reject a missing slice or a custom designated requirement.
            if ! hash=$(/usr/bin/codesign --display --arch "$arch" --verbose=4 -r- "$component" 2>&1 |
                /usr/bin/awk '
                    /^Signature=adhoc$/ { adhoc = 1 }
                    /^TeamIdentifier=not set$/ { noTeam = 1 }
                    /^CDHash=/ { digest = substr($0, 8) }
                    /^# designated => / { dr = $0 }
                    END {
                        if (!adhoc || !noTeam || length(digest) != 40 ||
                            dr != "# designated => cdhash H\"" digest "\"") exit 1
                        print digest
                    }'); then
                print -u2 "Expected a default ad hoc signature on $component ($arch)."
                exit 1
            fi
            hashes+=("$hash")
        done
    done
    if [[ -n "$first" && "$first" != "$hashes[*]" ]]; then
        print -u2 'Ad hoc signatures changed. macOS may ask again for Automation and Input Monitoring.'
        exit 2
    fi
    first="$hashes[*]"
done
print 'Verified ad hoc signatures for AirKnob and all five Sparkle components on arm64 and x86_64.'
