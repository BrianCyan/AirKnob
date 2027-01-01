# Contributing to AirKnob

AirKnob focuses on the Music app on macOS. Changes should keep menu-only use fully functional, keep system volume independent, and let people choose whether to enable a physical device or global shortcuts.

## Local workflow

Start from a clean copy of the source on a Mac with Xcode installed.

```sh
zsh check.sh
zsh build.sh --ad-hoc
```

The first command type-checks the app, validates resources and runs the test executable in English and Simplified Chinese. The second builds a universal app without an Apple certificate. Both use the verified Sparkle archive described in the [build instructions](README.md#build-from-source). They leave Music playback, speaker selection and physical input devices alone.

Quit any installed copy before launching a test build. Builds share preferences. Keep an untouched copy of the installed app for rollback. When testing upgrades, [check permissions](Documentation/Updates.md#checking-permissions) before and after replacing the app. Distinguish reopening the same build from installing a different ad hoc build.

Run `zsh Tests/Updates/check.sh` for updater and packaging changes. It creates its own test credentials. Keep real signing keys in the local Keychain. See the [release guide](Documentation/Updates.md).

## Where to make changes

| Area | Entry points |
| --- | --- |
| Menu, settings and localization | [App](App), [permission descriptions](Resources) |
| Playback, volume and artwork | [AppleMusic](AppleMusic) |
| Output selection, level matching and refresh | [AirPlay](AirPlay) |
| Gesture model, device adapters and shortcuts | [Hardware](Hardware), [HID adapter guide](Documentation/HID.md) |
| Software updates and release preparation | [Update center](App/Updates.swift), [release tools](Tools) |
| Offline checks and fixtures | [Tests](Tests) |

For a new control, cover the path from input to a Music action. For a hardware adapter, first document the transport, measured usage page, supported gestures and how an unrelated keyboard is excluded. Add only sanitized synthetic fixtures. Keep ordinary keyboards available when using HID mode. Keep gesture learning limited to the selected device.

For AirPlay changes, use Music’s numeric device IDs and recheck selection and availability before writing. Exercise duplicate names, the last available output, fixed levels, unavailable devices, partial failures, volume rounding and changes during an operation. Treat output names and track metadata as display data.

## Before submitting

- Explain the user-visible change, the macOS version and the scenarios you checked. Distinguish simulated results from real hardware tests. Include a small regression test for each bug fix.
- Check both interface languages and light and dark appearances. Keep labels readable at narrow widths. Update the [README](README.md) and [Chinese guide](Documentation/使用说明.md) for user-facing changes.
- For manual tests, use devices you control, start at a low volume, and restore the original group and levels. Check quitting and reconnecting as well as the successful path. Report missing permissions without requesting them at startup.
- Exclude location IDs from real devices, serial numbers, Bluetooth addresses, private room names, listening history, local paths, signed apps, certificates, build output and logs. Use fictional examples in screenshots.
- Keep changes focused and compatible with the [MIT License](LICENSE). Only submit material you have the right to share.
