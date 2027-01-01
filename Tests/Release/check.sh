#!/bin/zsh
# Manually run only on a clean hosted Mac. No production keys or upload access.
set -euo pipefail
[[ "${RUNNER_ENVIRONMENT:-}" == github-hosted && "${RUNNER_OS:-}" == macOS &&
   "${GITHUB_REPOSITORY:-}" == BrianCyan/AirKnob && "${GITHUB_EVENT_NAME:-}" == workflow_dispatch &&
   -d "${RUNNER_TEMP:-}" && ! -e /Applications/AirKnob.app ]] || {
    print -u2 'This test is restricted to a fresh GitHub-hosted Mac.'
    exit 2
}
cd "${0:A:h}/../.."
work=$(mktemp -d "$RUNNER_TEMP/AirKnob-test-XXXXXX")
bundle=$(plutil -extract CFBundleIdentifier raw Info.plist)
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
export AIRKNOB_TEST_BUILD=$(plutil -extract CFBundleVersion raw Info.plist)
export AIRKNOB_TEST_HOST="$work/previous/AirKnob.app"
base="https://github.com/$GITHUB_REPOSITORY/releases/download/v$version"
export AIRKNOB_TEST_ZIP="$base/AirKnob-$version.zip"
[[ "$GITHUB_REF" == "refs/tags/v$version" ]]
if pgrep -x AirKnob >/dev/null || defaults read "$bundle" >/dev/null 2>&1; then
    print -u2 'The runner already has an AirKnob installation or preferences.'
    exit 2
fi
sw_vers
uname -m
for asset in SHA256SUMS appcast.xml "AirKnob-$version.zip" "AirKnob-$version-unnotarized.dmg"; do
    curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 --max-time 90 \
        "$base/$asset" -o "$work/$asset"
done
feed=$(plutil -extract SUFeedURL raw Info.plist)
curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 --max-time 45 "$feed" -o "$work/latest.xml"
cmp "$work/latest.xml" "$work/appcast.xml"
zsh Tools/verify-release.sh "$work"

# Launch the exact signed payload without Music, a knob or any saved settings.
ditto -x -k "$work/AirKnob-$version.zip" "$work/fresh"
app="$work/fresh/AirKnob.app"
bin="$app/Contents/MacOS/AirKnob"
"$bin" --permission-status
"$bin" &
first=$!
sleep 5
kill -0 "$first"
if defaults read "$bundle" hasOpenedAirKnob 2>/dev/null; then
    print 'The first-run panel opened.'
else
    print 'App is running. The runner did not confirm a visible menu panel.'
fi
if defaults read "$bundle" boundKnobLocation >/dev/null 2>&1; then
    print -u2 'Unexpected hardware binding.'
    exit 1
fi
kill -TERM "$first"
wait "$first" || true

# Build a disposable host with the previous build number. Its test driver accepts
# only this tag’s exact GitHub ZIP, then lets Sparkle replace and relaunch it.
contents="$AIRKNOB_TEST_HOST/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
ditto "$app/Contents/Frameworks" "$contents/Frameworks"
cp Info.plist "$contents/Info.plist"
plutil -insert AirKnobTestHost -bool true "$contents/Info.plist"
plutil -replace CFBundleVersion -string "$((AIRKNOB_TEST_BUILD - 1))" "$contents/Info.plist"
plutil -replace CFBundleShortVersionString -string '1.7.2' "$contents/Info.plist"
plutil -remove CFBundleIconFile "$contents/Info.plist"
xcrun clang -fobjc-arc -Wall -Werror -F "$contents/Frameworks" -framework AppKit -framework Sparkle \
    -Wl,-rpath,@executable_path/../Frameworks Tests/Release/UpdateHost.m -o "$contents/MacOS/AirKnob"
codesign --force --sign - --timestamp=none "$AIRKNOB_TEST_HOST"
codesign --verify --deep --strict "$AIRKNOB_TEST_HOST"
"$contents/MacOS/AirKnob"
for attempt in {1..60}; do
    if [[ "$(plutil -extract CFBundleVersion raw "$contents/Info.plist" 2>/dev/null || true)" == "$AIRKNOB_TEST_BUILD" ]] &&
       pgrep -f "^$contents/MacOS/AirKnob( |$)" >/dev/null; then
        sleep 3
        pgrep -f "^$contents/MacOS/AirKnob( |$)" >/dev/null
        zsh Tools/verify-adhoc.sh "$app" "$AIRKNOB_TEST_HOST"
        [[ "$(defaults read "$bundle" step)" == 7 ]]
        print "OK: Sparkle upgraded the temporary host to $version, relaunched and preserved preferences."
        exit 0
    fi
    sleep 1
done
print -u2 'Timed out waiting for the verified app to relaunch.'
exit 1
