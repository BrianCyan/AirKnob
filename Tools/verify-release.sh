#!/bin/zsh
# Verify a downloaded ad hoc release against a trusted checkout of its source.
# Never runs either copy of AirKnob or asks for access to a signing key.
set -euo pipefail
umask 077
if (( $# != 1 )); then
    print -u2 'Usage: zsh Tools/verify-release.sh /directory/containing/release/assets'
    exit 2
fi
release=${1:A}
cd "${0:A:h}/.."
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
key=$(plutil -extract SUPublicEDKey raw Info.plist)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
name="AirKnob-$version"
dmg="$name-unnotarized.dmg"
zip="$name.zip"
work=$(mktemp -d "${TMPDIR:-/tmp}/AirKnob-Media-XXXXXX")
mounted=false
function cleanup_media() {
    if [[ "$mounted" == true ]]; then
        hdiutil detach -quiet "$work/disk" || return 1
    fi
    rm -rf -- "$work"
}
trap cleanup_media EXIT

# Compute exactly these paths. Never use filenames supplied by a remote manifest.
(cd "$release" && shasum -a 256 "$dmg" "$zip" appcast.xml) > "$work/expected"
cmp "$work/expected" "$release/SHA256SUMS"
signature=$(python3 Tools/verify-appcast.py Info.plist "$release/appcast.xml" current)
xcrun swift -module-cache-path "$work/modules" Tools/VerifySignatures.swift \
    "$key" "$release/appcast.xml" "$release/$zip" "$signature"

mkdir "$work/disk" "$work/archive"
# ditto applies the process umask to symlinks extracted from a ZIP. Use the
# normal Finder mask for both copies, inside the private temporary directory.
(umask 022 && ditto -x -k "$release/$zip" "$work/archive")
hdiutil verify -quiet "$release/$dmg" > /dev/null
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$work/disk" "$release/$dmg" > /dev/null
mounted=true
[[ "$(readlink "$work/disk/Applications")" == /Applications ]]
(umask 022 && ditto "$work/disk/AirKnob.app" "$work/AirKnob.app")
zsh Tools/verify-adhoc.sh "$work/AirKnob.app" "$work/archive/AirKnob.app"
python3 - "$work" <<'PY'
import hashlib
import os
from pathlib import Path
import plistlib
import stat
import sys


def inventory(root):
    result = {}
    for p in root.rglob("*"):
        mode = p.lstat().st_mode
        if p.is_symlink():
            target = os.readlink(p)
            if os.path.isabs(target) or root not in p.resolve(strict=True).parents:
                raise SystemExit("App contains an external symlink")
            value = target
        elif stat.S_ISREG(mode):
            value = hashlib.sha256(p.read_bytes()).digest()
        elif stat.S_ISDIR(mode):
            value = None
        else:
            raise SystemExit("Unexpected type of file in application")
        result[p.relative_to(root)] = mode, value
    return result


work = Path(sys.argv[1]).resolve()
app = work / "AirKnob.app"
archive = work / "archive/AirKnob.app"
if app.is_symlink() or archive.is_symlink() or inventory(app) != inventory(archive):
    raise SystemExit("Application files, permissions or links differ")
if plistlib.loads((app / "Contents/Info.plist").read_bytes()) != plistlib.loads(Path("Info.plist").read_bytes()):
    raise SystemExit("The app does not match the source configuration")
print("Verified matching DMG and ZIP apps, the source Info.plist and both CPU architectures.")
PY
