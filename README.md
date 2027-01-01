![AirKnob — Control Apple Music across multiple AirPlay speakers.](Documentation/AirKnob-en.png)

# AirKnob

**Control Apple Music across multiple AirPlay speakers from your Mac’s menu bar.**

Play the same song in the living room and the studio. Turn down just the studio speaker, match both levels in one click, or lower Apple Music without changing your Mac’s system volume. Use the menu on its own or add a physical knob.

**[Download for macOS](https://github.com/BrianCyan/AirKnob/releases/latest)** · [Installation](Documentation/Install.md) · [简体中文](Documentation/使用说明.md) · [Build from source](#build-from-source) · [Contributing](CONTRIBUTING.md)

macOS 14 or later · Apple silicon and Intel · Free and open source · [MIT](LICENSE)

<p align="center">
  <picture>
    <source media="(max-width: 560px) and (prefers-color-scheme: dark)" srcset="Documentation/Scenes/Menu-en-dark-narrow.webp">
    <source media="(max-width: 560px)" srcset="Documentation/Scenes/Menu-en-narrow.webp">
    <source media="(prefers-color-scheme: dark)" srcset="Documentation/Scenes/Menu-en-dark.webp">
    <img src="Documentation/Scenes/Menu-en.webp" width="624" alt="AirKnob opens under the dial in the Mac menu bar. Living Room is playing at 46% and Studio at 32%.">
  </picture>
</p>

<p align="center"><em>The desktop scenes use a fictional track and example speakers.</em></p>

## First run

The app is **ad hoc signed and has no Apple notarization**. Download the DMG from [Releases](https://github.com/BrianCyan/AirKnob/releases/latest), [verify the download](Documentation/Install.md), then drag **AirKnob.app** to **Applications**. Quit any older copy first.

1. Open AirKnob from Applications. On a fresh install, the panel opens automatically. Click the dial in the menu bar to reopen it. AirKnob has no Dock window.
2. Click **Open Music** if needed, then **Connect**. Allow AirKnob to control Music when macOS asks. To review that choice, go to **System Settings → Privacy & Security → Automation**.
3. Start a song. Select the speakers you want under **AirPlay**, then use their individual sliders or the main Music slider. With no AirPlay speakers, you can still use the playback and Music volume controls.
4. Click the gear at the lower left for Settings. Choose a language, enable **Show song and artist in menu bar**, or turn on **Open at login**.

Click the **star** to add the current song to Favorites or remove it. The star fills when Music confirms the change. It stays dimmed if Music can’t identify the song or report its favorite status. **Shuffle** on the right toggles random playback in Music.

A fresh installation starts in **Menu only**. You can use all of the above without a hardware device, global shortcuts, or Input Monitoring.

## Playing in multiple rooms

AirKnob uses the outputs reported by the Mac’s Music app. Select a speaker to add it, or select another available output before removing the last one. Adjustable outputs have their own sliders. Fixed-volume and unavailable devices are labelled. If an output is missing, check the AirPlay menu in Music first, then refresh AirKnob. For a read-only count, run `/Applications/AirKnob.app/Contents/MacOS/AirKnob --check-airplay` after connecting. The check reports no device names or identifiers.

Rows stay in place while you choose speakers. A small spinner replaces the checkmark until Music confirms the change. You can select other speakers while you wait. If a warning appears in place of Refresh, hover over it for details or click to retry the read.

Next time you open the panel, connected outputs appear first, followed by available speakers from the last group you used together. This only changes the order. It never reconnects a speaker. AirKnob keeps a local fingerprint of each member of that one group. Renamed devices or devices with new Music IDs are remembered again when you group them.

**Match volumes** works with at least two selected, available outputs that have adjustable levels. It uses the highest current speaker percentage, capped at the Music volume. **This can raise quieter speakers.** The operation runs once and reports the levels Music returns. A receiver can round the value or reject a change. Matching percentages does not equalize perceived loudness or change playback timing.

To align just one speaker, drag its slider or turn the knob for that speaker. **Snap to other speakers’ volume** gently catches a nearby level from another adjustable output. With a two-point step, turning up from 42% lands on 45% if another speaker is at 45%. The next turn moves on to 47%. Matching volume bars brighten together in the floating display. The panel emphasizes the corresponding percentages. The Music master and the 0% and 100% stops are excluded. Turn snapping off in Settings for exact steps.

Apple Music is the only supported player. Music handles streaming. AirKnob has no audio capture or system-wide audio routing.

## Optional controls

<p align="center">
  <picture>
    <source media="(max-width: 560px) and (prefers-color-scheme: dark)" srcset="Documentation/Scenes/Settings-en-dark-narrow.webp">
    <source media="(max-width: 560px)" srcset="Documentation/Scenes/Settings-en-narrow.webp">
    <source media="(prefers-color-scheme: dark)" srcset="Documentation/Scenes/Settings-en-dark.webp">
    <img src="Documentation/Scenes/Settings-en.webp" width="624" alt="AirKnob Settings with an ANTICATER MINI connected, speaker shortcuts on and the volume step set to 3%.">
  </picture>
</p>

AirKnob started with a simple idea. I wanted a physical knob that could turn down my music without turning down everything else on my Mac.

The **ANTICATER MINI** on Bluetooth Low Energy is the only hardware profile tested so far. Start with its standard media controls. Pair it in macOS, choose **HID knob** in settings, refresh the list, select the knob, and click **Enable knob**. If requested, allow AirKnob under **Privacy & Security → Input Monitoring** and reopen it. Wait for **Knob connected** before turning it.

| Gesture | Default action in Music | Function keys | Default shortcuts |
| --- | --- | --- | --- |
| Turn left | Volume down | F18 | ⌃⌥⇧J |
| Turn right | Volume up | F20 | ⌃⌥⇧L |
| Press | Play or pause | F19 | ⌃⌥⇧K |
| Hold and turn left | Previous track | F16 | ⌃⌥⇧U |
| Hold and turn right | Next track | F17 | ⌃⌥⇧O |

### Direct HID gestures

<p align="center">
  <picture>
    <source media="(max-width: 560px) and (prefers-color-scheme: dark)" srcset="Documentation/Scenes/Volume-en-dark-narrow.webp">
    <source media="(max-width: 560px)" srcset="Documentation/Scenes/Volume-en-narrow.webp">
    <source media="(prefers-color-scheme: dark)" srcset="Documentation/Scenes/Volume-en-dark.webp">
    <img src="Documentation/Scenes/Volume-en.webp" width="624" alt="The volume display appears below the menu bar. Holding ⌥2 while turning the knob adjusts Studio alone.">
  </picture>
</p>

- **Turn** to change the Music volume. The floating display shows the master volume as a segmented bar with a percentage. Connected speakers appear at the same time, each with a thin bar. Open the menu bar panel for individual speaker percentages. While the panel is open, changes appear there. The floating display leaves keyboard focus in your current app and disappears 1.8 seconds after the last turn.
- **Hold Option (⌥), then hold 1–9 and turn** to adjust one speaker. Release both keys to return to the master. The menu and floating display use the same numbers. Missing, unavailable or fixed-volume targets and multiple different numbers block the change. If an output moves during a burst, stop turning, check its new number, and try again. Music may recalculate its group level when you adjust a speaker.
- **Double-press** to open the menu bar panel without toggling playback. A single press waits 0.32 seconds for a possible second press. Disable double-press in settings for immediate single presses.

These three options can be switched off independently under **HID knob**. When speaker shortcuts are enabled and the knob is connected, AirKnob reserves ⌥1–⌥9 on both the number row and the keypad across keyboards. Plain digits still type normally. Disable speaker shortcuts to get the corresponding Option symbols back. While active, these shortcuts take priority over other apps’ shared bindings. If macOS refuses any registration, the whole set is released and a warning appears. Check the ⌥ labels before using a shortcut. Some secure input contexts can restrict global shortcuts.

### Input modes

Choose one input mode at a time. Step size ranges from 1 to 10 percentage points and defaults to 3. You can change a press to mute or unmute Music.

- **HID knob** opens only the selected interface exclusively. Expand **Test controls** for gesture counters. **Learn gestures…** can reassign the five known signals. Confirm each one, then save. Pause to release the interface and speaker shortcuts. The device menu’s **Forget…** action removes the saved device and learned layout while keeping Bluetooth pairing.
- **Function keys** temporarily remaps the selected knob. While active, F16 through F20 on **any** keyboard also control Music. AirKnob refuses to replace existing device mappings. Pause or quit normally to release the keys.
- **Shortcuts** registers five global combinations on any keyboard. Pause to edit the letter and modifier combination for each action. The labels use US keyboard positions. Registration fails if a combination is unavailable.

After disconnection or a pause, the knob can send its normal media commands to macOS again. Only direct HID mode can reconnect automatically at startup, and only with a saved selection and the reconnect option enabled.

## Software updates

Click **Check for Updates** at the bottom of Settings. AirKnob checks GitHub Releases daily for stable builds by default. Right-click the button to change automatic checks. Hover over it to see the last check time.

When a new version is available, click the blue dot beside the gear or the versioned update button to review its release notes. Choose whether to install it or wait. Downloads require your approval.

**After an update**, your settings and knob binding can remain intact even if macOS asks for access again. An ad hoc signature identifies a specific build. If needed, open Music and click **Connect** in AirKnob, or **Automation…** if previously denied. For a paired knob waiting for permission, use **Request Access** under **HID knob**. See [how to check both permissions](Documentation/Updates.md#checking-permissions).

If Input Monitoring is already on and the knob still cannot connect, [remove and add only AirKnob again](Documentation/Install.md#after-an-update). See [Updates and release preparation](Documentation/Updates.md) for signing, testing and publishing details.

## Build from source

Build with Xcode 27 or later and the macOS 27 SDK. The app runs on macOS 14 or later, with standard macOS materials on versions before 26. It uses SwiftUI, AppKit and [Sparkle 2.11.2](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.2). The first build or check downloads the official Sparkle archive and verifies its pinned SHA-256 checksum. For offline use, set `AIRKNOB_SPARKLE_ARCHIVE` to a local copy of the same ZIP. From the project root on a Mac, run

```sh
zsh check.sh
zsh Tests/Updates/check.sh
zsh build.sh --ad-hoc
```

The checks use synthetic inputs, compile Music scripts without sending playback commands, and run in both languages. The separate updater test uses Python 3, a temporary test key and a loopback server. The build prints the path to a universal `AirKnob.app` under `build/` with arm64 and x86_64 slices.

With both signing variables unset, `zsh build.sh` uses ad hoc signing. No Apple developer account is needed. Use `--ad-hoc` to choose it explicitly. The older `--test-build` flag remains an alias. This build omits the hardened runtime because it has no Team ID for library validation. Certificate builds retain the hardened runtime.

To reinstall a particular version, reuse the same built app. Rebuilding or signing it again can change the identity macOS uses for permissions.

For repeat local builds, select your own Apple Development identity from `security find-identity -v -p codesigning`. Supply its 40-character SHA-1 fingerprint and 10-character team identifier locally. Keep credentials and signing values out of version control.

```sh
export AIRKNOB_SIGN_IDENTITY='YOUR_CERTIFICATE_FINGERPRINT'
export AIRKNOB_TEAM_ID='YOUR_TEAM_ID'
zsh build.sh
```

For certificate builds, the script validates the chosen identity and compares signing requirements against an installed AirKnob or its predecessor, Knob. For an intentional change of identity, `zsh build.sh --migrate` skips the comparison. The `--release` option requires a Developer ID Application certificate. [Packaging](Documentation/Updates.md#preparing-a-distribution-build) is a separate step.

## Privacy and licensing

AirKnob requires no account and has no ads, telemetry, or analytics. It keeps preferences, the selected device’s local identifier, and gesture assignments on your Mac. It does not save raw input reports or listening history. macOS grants Input Monitoring to an application as a whole. AirKnob restricts direct reading to a selected, supported device and ignores unrecognized reports.

Update checks contact GitHub and its asset servers. Sparkle system profiling is disabled. AirKnob sends no track names, speaker names, knob identifiers or input events with an update request. You can turn off daily checks. The app bundle includes Sparkle’s license in `Contents/Resources/Sparkle-LICENSE.txt`.

New hardware contributions are welcome. See the [adapter guide](Documentation/HID.md) and [contribution checklist](CONTRIBUTING.md).

[MIT License](LICENSE) © 2026 Bo Shui
