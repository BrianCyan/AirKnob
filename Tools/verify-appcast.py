"""Validate the metadata of an already signature-checked AirKnob appcast."""
from pathlib import Path
import plistlib
import re
import sys
import xml.etree.ElementTree as ET

plist, feed, mode = sys.argv[1:]
info = plistlib.loads(Path(plist).read_bytes())
channel = ET.parse(feed).find("channel")
ns = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
if channel is None or channel.findtext(ns + "bundleIdentifier") != info["CFBundleIdentifier"]:
    raise SystemExit("Wrong appcast identity")

items = channel.findall("item")
build = info["CFBundleVersion"]
numbers = [item.findtext(ns + "version", "") for item in items]
if not numbers or not all(n.isdigit() for n in numbers) or len(set(numbers)) != len(numbers):
    raise SystemExit("Missing, invalid or duplicate build number")
if any(item.find(ns + "channel") is not None or
       not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", item.findtext(ns + "shortVersionString", ""))
       for item in items):
    raise SystemExit("Only stable releases are supported")
if mode == "previous":
    if max(map(int, numbers)) >= int(build):
        raise SystemExit("Increase CFBundleVersion above every earlier build")
    sys.exit(0)

version = info["CFBundleShortVersionString"]
archive = Path(feed).with_name(f"AirKnob-{version}.zip")
repo = info["SUFeedURL"].split("/releases/latest/download/")[0]
url = f"{repo}/releases/download/v{version}/{archive.name}"
if mode != "current" or build not in numbers or int(build) != max(map(int, numbers)):
    raise SystemExit("Unexpected verification mode or latest build")
item = items[numbers.index(build)]
enclosure = item.find("enclosure")
if (item.findtext(ns + "shortVersionString") != version or
        not (item.findtext("description") or "").strip() or
        enclosure is None or enclosure.get("url") != url or
        enclosure.get("length") != str(archive.stat().st_size) or
        not enclosure.get(ns + "edSignature")):
    raise SystemExit("Check version, notes, archive URL, length and signature")
# The caller verifies these exact archive bytes with Sparkle.
print(enclosure.get(ns + "edSignature"))
