# AirKnob updates

AirKnob uses [Sparkle 2.11.2](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.2) with a signed XML feed called an appcast. The app reads one [GitHub Releases attachment](https://github.com/BrianCyan/AirKnob/releases/latest/download/appcast.xml). GitHub supplies the feed and archives. No separate update service is required.

## What the app does

[UpdateCenter](../App/Updates.swift) starts a single Sparkle controller when the menu bar app launches. The read-only command-line checks do not start the updater. Fresh installations check every 86,400 seconds. Right-click **Check for Updates** in Settings to change this preference. Sparkle schedules the checks.

- A regular background update adds a blue dot beside the gear. Click the dot to open Sparkle’s release notes and installation options. Critical updates and manual checks use Sparkle’s standard UI. See [gentle reminders](https://sparkle-project.org/documentation/gentle-reminders/).
- AirKnob maintains one stable release line. Sparkle’s default channel selection ignores tagged releases. The preparation script also rejects feeds with channel tags or prerelease version strings.
- The blue dot and the versioned update button both open the standard update prompt. The user chooses whether to install the update. `SUAllowsAutomaticUpdates` is false, so a saved preference from an earlier build cannot enable background downloads. System profiling is off.
- A manual check first tests the GitHub attachment URL. Before the first release, a 404 is reported as an unpublished feed. It is also worth checking the repository visibility, asset name and release status if an expected attachment is missing.

## Local tests

Run from the project root with Xcode 27 or later, the macOS 27 SDK and Python 3. [Tools/sparkle.sh](../Tools/sparkle.sh) downloads the official ZIP into the user cache and checks it against the [upstream package checksum](https://github.com/sparkle-project/Sparkle/blob/2.11.2/Package.swift) on every use. For an offline build, set `AIRKNOB_SPARKLE_ARCHIVE` to the path of the identical `Sparkle-for-Swift-Package-Manager.zip`.

```sh
zsh check.sh
zsh Tests/Updates/check.sh
zsh build.sh --ad-hoc
```

The updater tests create an isolated app identifier, disposable test key and local server on 127.0.0.1. They exercise the real update driver, verify that only stable releases are offered, check that prior preferences cannot allow silent downloads, reject changed and misidentified feeds, and check generated archive signatures and embedded notes. They do not use the AirKnob Keychain item or install an update. A full installation and relaunch still needs testing with two properly signed distribution builds.

## Checking permissions

Keep the same bundle identifier to retain preferences and the saved knob binding. Replace the app in `/Applications` so that login items and shortcuts refer to the intended copy. macOS checks privacy permissions separately. [Apple TN3127](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/) explains why an ad hoc signature is tied to one build. Switching from Apple Development or installing a new ad hoc build can require fresh consent, even with the same name and path.

AirKnob includes a read-only check for Input Monitoring and permission to control Music. Open Music first. Launch the installed app through Launch Services so the check runs in the app’s own context. It exits without starting the updater or requesting access.

```sh
report="$(mktemp -t airknob-permissions)"
open -n -g --stdout "$report" -a /Applications/AirKnob.app --args --permission-status
```

After a couple of seconds, run `cat "$report"` in the same terminal. If the file is empty, wait for the diagnostic to finish before interpreting the result.

If needed, click **Connect** in the menu bar panel for Music. When access was previously denied, click **Automation…** to review the setting. For a paired HID knob, click **Request Access** in Settings when prompted. Review **Input Monitoring** under **System Settings → Privacy & Security** and reopen AirKnob if macOS requests it.

If Input Monitoring appears enabled but the check reports a denial after an update, quit AirKnob. Remove **only AirKnob** from Input Monitoring, add it again from Applications, enable it and reopen the app. See [After an update](Install.md#after-an-update).

## Signing responsibilities

Build once per version. Use that exact app for local installation, the disk image and the update ZIP. Keep the previous app intact for rollback. Rebuilding or re-signing can change the code identity. Compare successive signatures with `zsh verify-update.sh /path/to/old/AirKnob.app /path/to/new/AirKnob.app`. This comparison cannot predict every privacy decision. Changing signing identities may require a manual installation.

Sparkle verifies its own EdDSA signatures on update archives and feeds. Only Apple can notarize a build. An ad hoc build may trigger [Gatekeeper warnings](https://support.apple.com/en-us/102445) on first launch or after an update.

Only the public Sparkle key belongs in [Info.plist](../Info.plist). The owner’s private key stays in the local login Keychain under the Sparkle account `AirKnob`. Signing uses that account directly. No signing secret is supplied to GitHub or stored in the repository. The public key can be inspected using the pinned Sparkle tool `bin/generate_keys --account AirKnob -p`.

Feed signatures and the feed bundle identifier are required. Archives are verified before extraction. Signed-feed failures never expire in this configuration. Losing the signing key can require users to install a replacement build manually. Fork maintainers should use their own identity, feed URL and update key before distributing their builds, and adjust the identifier checks in both build scripts. See [Sparkle configuration](https://sparkle-project.org/documentation/customization/).

## Preparing a distribution build

The following steps are for an authorized release maintainer. The scripts stage files locally. Pick a numeric display version such as `1.0.1`, increase the integer `CFBundleVersion` beyond every earlier build, write Markdown release notes and run both test suites.

Both packaging modes require the matching Sparkle key in the local Keychain. Use the app path printed by the build script. **Omit the final `previous-appcast.xml` argument for the first release.** For each subsequent release, supply the previous signed feed.

### Ad hoc

No Apple certificate is needed. Tell users the app is ad hoc signed, the disk image is unsigned and neither has Apple notarization. Use `Tools/verify-adhoc.sh` to check the app and its nested components.

```sh
zsh build.sh --ad-hoc
zsh Tools/verify-adhoc.sh /path/to/AirKnob.app
zsh Tools/prepare-release.sh --ad-hoc /path/to/AirKnob.app /path/to/notes.md /path/to/previous-appcast.xml
```

### Developer ID

Set `AIRKNOB_SIGN_IDENTITY` and `AIRKNOB_TEAM_ID` as described in the [build guide](../README.md#build-from-source) using a Developer ID Application certificate. Run `zsh build.sh --release`. Follow [Apple’s notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) to submit the app in an archive and staple the ticket to the app. Validate the ticket and Gatekeeper assessment. Package the stapled app using

```sh
zsh Tools/prepare-release.sh /path/to/AirKnob.app /path/to/notes.md /path/to/previous-appcast.xml
```

Notarize and staple the signed disk image separately.

### Verify the files

Both modes stage `AirKnob-<version>.zip`, `appcast.xml` and a disk image under `dist/`. The ad hoc image is `AirKnob-<version>-unnotarized.dmg`. The Developer ID image is `AirKnob-<version>.dmg`. Keep the signed ZIP and appcast bytes intact. Test a fresh install from the disk image and an update on a separate Mac or test account. Verify relaunch, login item, preferences, Input Monitoring and Music access.

Ad hoc staging also writes `SHA256SUMS`. To verify all four files offline on a Mac with Swift and Python 3, use a **trusted checkout of the matching tag** and run the following from its root.

```sh
zsh Tools/verify-release.sh /path/to/downloaded/files
```

This checks the three digests, the signed feed and the archive against the public key in the checkout, and the feed’s bundle ID, version, download URL and archive size. It mounts the DMG read-only, compares the application inside with the signed ZIP and verifies the ad hoc signatures of both architectures. It does not run AirKnob or access the signing Keychain. The public key authenticates the update files. The DMG itself is unsigned. This check cannot replace Apple notarization.

## GitHub Releases

After release approval, use tag `v<version>` and the exact filenames above. The signed enclosure links to the **versioned** ZIP. The appcast is read through GitHub’s [latest release link](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases). Publish the referenced archive before making the new appcast visible. Confirm both links work without signing in.

To check the **latest** release, run [Verify a published release](../.github/workflows/verify-release.yml) manually for its tag. For example, the first release uses `gh workflow run verify-release.yml --ref v1.0.0`. There are no scheduled, push or pull-request triggers. The job has no write permissions and uses only public downloads. Signing and publication stay separate and local.

The check runs on fresh Apple silicon and Intel macOS runners. It verifies the release files, starts the app without a saved knob, and builds a temporary test host with the previous build number. Its [test-only driver](../Tests/Release/UpdateHost.m) accepts only the expected versioned archive from the live feed and checks that the updated app relaunches with a saved preference. The driver is never compiled into AirKnob. A hosted test cannot reproduce a Finder download with quarantine, a user granting privacy permissions, or physical AirPlay and HID devices. Test those separately. See [Sparkle publishing](https://sparkle-project.org/documentation/publishing/).
