#!/bin/zsh
# Compare code identities without starting either application or touching TCC.
set -euo pipefail
export LC_ALL=C
old=${1:-/Applications/AirKnob.app}
new=${2:-AirKnob.app}
requirement() {
    /usr/bin/codesign -d -r- "$1" 2>&1 | /usr/bin/sed -n 's/^designated => //p'
}
adhocCount=0
for app in "$old" "$new"; do
    /usr/bin/codesign --verify --deep --strict --all-architectures "$app"
    [[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" == local.antimusic.MusicKnob ]] || {
        print -u2 "The app's bundle identifier does not match AirKnob."
        exit 1
    }
    signature=$(/usr/bin/codesign -d --verbose=3 "$app" 2>&1 | /usr/bin/sed -n 's/^Signature=//p')
    if [[ "$signature" == adhoc ]]; then
        (( ++adhocCount ))
    fi
done
if (( adhocCount == 2 )); then
    zsh "${0:A:h}/Tools/verify-adhoc.sh" "$old" "$new"
    print 'Identical ad hoc code hashes. This does not check or grant macOS permissions.'
    exit 0
elif (( adhocCount == 1 )); then
    print -u2 'Signing identity changed between ad hoc and certificate signing. macOS may ask again for Automation and Input Monitoring.'
    exit 2
fi
oldRequirement=$(requirement "$old")
newRequirement=$(requirement "$new")
if [[ -z "$oldRequirement" || -z "$newRequirement" ||
      "$oldRequirement" == cdhash* || "$newRequirement" == cdhash* ]]; then
    print -u2 "Cannot compare signing requirements. macOS may ask for access again."
    exit 2
fi
if ! /usr/bin/codesign --verify --strict --all-architectures -R="$oldRequirement" "$new" ||
   ! /usr/bin/codesign --verify --strict --all-architectures -R="$newRequirement" "$old"; then
    print -u2 "Signing requirements differ. Keep the installed version."
    exit 1
fi
print "AirKnob passed both signing requirement checks."
