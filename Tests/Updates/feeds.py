"""Exercise the real updater against a temporary, local, signed appcast."""
import http.server
from pathlib import Path
import plistlib
import subprocess
import sys
import threading
import uuid

root = Path(sys.argv[1])
sign = [str(root / "vendor/bin/sign_update"), "--ed-key-file", str(root / "test.key")]
identifier = "local.airknob.probe." + uuid.uuid4().hex
app = root / "Probe.app/Contents"
(app / "MacOS").mkdir(parents=True)
(root / "Probe").rename(app / "MacOS/Probe")
framework = root / "vendor/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
subprocess.run(["ditto", framework, app / "Frameworks/Sparkle.framework"], check=True)
info = plistlib.loads(Path("Info.plist").read_bytes())
assert info["SUEnableAutomaticChecks"] and not info["SUAutomaticallyUpdate"]
assert info["SUAllowsAutomaticUpdates"] is False
assert info["SURequireSignedFeed"] and info["SURequireFeedBundleIdentifier"]
assert info["SUVerifyUpdateBeforeExtraction"] and info["SUSignedFeedFailureExpirationInterval"] == 0
info.update(CFBundleIdentifier=identifier, CFBundleVersion="1", CFBundleShortVersionString="1.0",
            CFBundleExecutable="Probe", CFBundleName="Probe", CFBundleDisplayName="Probe",
            SUPublicEDKey=sys.argv[2], SUEnableAutomaticChecks=False)
info.pop("CFBundleIconFile", None)
feed = root / "appcast.xml"
archive = root / "fixture.zip"
archive.write_bytes(b"Never installed or served")
signature = subprocess.check_output(sign + ["-p", archive], text=True).strip()


class Feed(http.server.BaseHTTPRequestHandler):
    reads = 0
    unexpected = 0

    def do_GET(self):
        if self.path.split("?")[0] != "/appcast.xml":
            Feed.unexpected += 1
            self.send_error(404)
            return
        Feed.reads += 1
        data = feed.read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", "application/rss+xml")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *_):
        pass


def item(version, display, tagged=False):
    channel = "<sparkle:channel>preview</sparkle:channel>" if tagged else ""
    return f"""<item><title>Demo</title>{channel}
<sparkle:version>{version}</sparkle:version>
<sparkle:shortVersionString>{display}</sparkle:shortVersionString>
<sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
<description>Test release notes</description>
<enclosure url="{base}/fixture.zip" length="{archive.stat().st_size}" type="application/octet-stream"
 sparkle:edSignature="{signature}"/></item>"""


def run(expected, bundle, changed=False, entries=None):
    if entries is None:
        entries = item(3, "2.1.0", True) + item(2, "2.0.0")
    feed.write_text(f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
<channel><title>Probe</title><sparkle:bundleIdentifier>{bundle}</sparkle:bundleIdentifier>
{entries}</channel></rss>
""")
    subprocess.run(sign + [feed], check=True)
    subprocess.run(sign + ["--verify", feed], check=True)
    if changed:
        feed.write_bytes(feed.read_bytes().replace(b"Test release notes", b"Modified content"))
        verification = subprocess.run(sign + ["--verify", feed], capture_output=True)
        assert verification.returncode != 0
    before = Feed.reads
    subprocess.run([app / "MacOS/Probe", expected], check=True, timeout=12)
    assert Feed.reads > before and Feed.unexpected == 0


with http.server.HTTPServer(("127.0.0.1", 0), Feed) as server:
    base = "http://127.0.0.1:" + str(server.server_port)
    info["SUFeedURL"] = base + "/appcast.xml"
    (app / "Info.plist").write_bytes(plistlib.dumps(info))
    subprocess.run(["codesign", "--force", "--sign", "-", app.parent], check=True)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        run("2.0.0", identifier)
        run("reject", identifier + ".other")
        run("reject", identifier, changed=True)
        print("OK: stable only, no automatic downloads, bundle binding and invalid signature")
        # Marketing versions can restart at 1.0.0. Build numbers must keep increasing.
        info.update(CFBundleVersion="14", CFBundleShortVersionString="1.7.2")
        (app / "Info.plist").write_bytes(plistlib.dumps(info))
        subprocess.run(["codesign", "--force", "--sign", "-", app.parent], check=True)
        run("1.0.0", identifier, entries=item(15, "1.0.0"))
        run("reject", identifier, entries=item(14, "2.0.0"))
        print("OK: a higher build upgrades across a version reset, the same build never repeats")
    finally:
        server.shutdown()


# Exercise the release generator with the same disposable app and test key.
# No credentials, disk images or real releases are involved.
repo = "https://example.invalid/owner/AirKnob"
checker = [sys.executable, "Tools/verify-appcast.py", app / "Info.plist"]
info.update(SUFeedURL=repo + "/releases/latest/download/appcast.xml")
for version, build in [("1.0.0", "1"), ("1.0.1", "2")]:
    info.update(CFBundleVersion=build, CFBundleShortVersionString=version)
    (app / "Info.plist").write_bytes(plistlib.dumps(info))
    subprocess.run(["codesign", "--force", "--sign", "-", app.parent], check=True)
    stage = root / version
    stage.mkdir()
    output = stage / "appcast.xml"
    archive = stage / f"AirKnob-{version}.zip"
    if build == "2":
        output.write_bytes((root / "1.0.0/appcast.xml").read_bytes())
        subprocess.run(sign + ["--verify", output], check=True)
        subprocess.run(checker + [output, "previous"], check=True)
    subprocess.run(["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", app.parent, archive], check=True)
    archive.with_suffix(".md").write_text("Test release notes")
    subprocess.run([root / "vendor/bin/generate_appcast", *sign[1:], "--embed-release-notes",
                    "--maximum-deltas", "0", "--maximum-versions", "0", "--download-url-prefix",
                    repo + f"/releases/download/v{version}/", "--link", repo, stage], check=True)
    subprocess.run(sign + ["--verify", output], check=True)
    signature = subprocess.check_output(checker + [output, "current"], text=True).strip()
    subprocess.run(sign + ["--verify", archive, signature], check=True)
    assert subprocess.run(checker + [output, "previous"], capture_output=True).returncode != 0
    if build == "2":
        assert output.read_text().count("<item>") == 2
        tagged = stage / "tagged.xml"
        tagged.write_text(output.read_text().replace("<item>", "<item><sparkle:channel>preview</sparkle:channel>", 1))
        subprocess.run(sign + [tagged], check=True)
        rejected = subprocess.run(checker + [tagged, "current"], capture_output=True, text=True)
        assert rejected.returncode != 0 and "Only stable releases" in rejected.stderr
print("OK: stable release history, channel rejection, release notes, build order and ZIP signatures")
