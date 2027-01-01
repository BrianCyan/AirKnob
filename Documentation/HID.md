# HID adapters

AirKnob ships one adapter, [ANTICATER MINI](../Hardware/Devices/AnticaterMini.swift), for a measured Bluetooth Low Energy interface. Other brands and unverified hardware variants have no adapter. Pair the device in macOS first. AirKnob leaves Bluetooth pairing, firmware and onboard button settings untouched.

## Selection and permissions

The picker calls `KnobDevice.candidates()`. Discovery reads IORegistry properties for the registered hardware profiles. It neither opens an input stream nor requests Input Monitoring. A profile checks the product, manufacturer, model, transport, vendor and product IDs, primary usage and required entry in `DeviceUsagePairs`. This product shares numerical IDs with unrelated keyboards.

The picker shows each eligible device with its local hexadecimal location. Two devices at distinct locations can coexist. A duplicated location is excluded from the picker and any existing capture at that location stops on the next scan. Other unique locations remain available. All location examples in tests are synthetic.

1. Stop the current input mode before changing devices.
2. Pass the chosen candidate to `KnobDevice.bind(_:)`. It rechecks the live registry ID so a stale menu item cannot bind a replacement connection. Cancelling the picker leaves the existing selection in place.
3. Start capture separately. A fresh installation requires an explicit selection, even when exactly one knob is available. Previously saved integer locations continue to identify ANTICATER MINI devices.
4. Call `KnobDevice.forget()` after stopping capture to remove the binding. The app also clears its learned layout when forgetting a device.

The local preference records the adapter ID and location. A registry ID lasts for one connection. Reconnection resolves the stored location and adapter against a fresh scan. If pairing changes the location, select the knob again. These properties identify a device for routing and do not authenticate hardware.

## Direct input

[KnobInput](../Hardware/HID/KnobInput.swift) checks Input Monitoring access before opening the selected interface exclusively. Only a user action can call `ask()`. When access is missing, the input mode waits. If exclusive access fails, it releases resources and reports the error. macOS grants Input Monitoring at app scope. The code limits the stream to the selected device.

The measured ANTICATER report ID is `03`. The two-byte body is a little-endian usage on Consumer Control page `0x0C`. The decoder accepts both a separate ID and a repeated leading `03` in a three-byte buffer.

| Physical control | Body | Decoded signal |
| --- | --- | --- |
| Turn left | `EA 00` | `.left` |
| Turn right | `E9 00` | `.right` |
| Press | `CD 00` | `.press` |
| Hold and turn left | `B6 00` | `.previous` |
| Hold and turn right | `B5 00` | `.next` |

A zero body releases the current usage. Repeated copies of the held usage produce one event. Mouse reports, ordinary keyboard reports, unknown usages and malformed frames are ignored. Each connection gets a fresh decoder.

The main-thread `KnobInput.perform` callback emits a physical `Turn` before applying any learned layout. During learning the app feeds those same signals to `KnobLesson` and suppresses playback commands. The layout stores a permutation of the five signals. There is no global input hook or raw report log.

The optional function-key mode requires an adapter with a verified `serviceIdentity`. It checks that the event service descends from the selected registry entry and refuses to overwrite an existing mapping. Its F16–F20 shortcuts are global. Direct input leaves F16–F20 alone.

## Press timing and output numbers

[KnobGestures](../Hardware/HID/KnobGestures.swift) runs after the saved gesture layout in direct mode. A second press within 320 ms opens the popover, consuming both presses. An explicit hold-turn wins over a pending press. Pausing, changing modes, learning or losing the connection cancels a pending command. The optional compatibility modes keep their original one-press behavior.

While direct capture is live, [SpeakerKeys](../Hardware/Keyboard/SpeakerKeys.swift) optionally registers Option plus 1–9 on both the number row and keypad using Carbon hotkey IDs. There is no keyboard event tap. Plain digits keep their usual behavior. AirKnob requests exclusive delivery. A competing exclusive registration causes the entire set to roll back. Other apps using shared registrations can temporarily lose these shortcuts. Learning, disconnection, pause and shutdown all release the set.

For a manual conflict test, reserve one combination exclusively in a separate test process before enabling AirKnob. Check the warning and confirm that an exclusive probe can still acquire all the other slots. Release the test registration and re-enable the speaker shortcuts. While connected an exclusive probe should now fail for all 18 slots. Check that the Option combinations work in a text field without adding text, then disable the feature and check normal symbol entry.

[OutputSelection](../AirPlay/VolumeSession.swift) maps a number only to a selected, available Music output. A missing slot, changed process, displaced ID or fixed volume blocks the write. The HUD and the panel share the numbered order. A master turn starts a snapshot. Until it completes the HUD retains the latest master level without drawing a partial group. [SpeakerSnap](../AirPlay/SpeakerSnap.swift) uses only adjustable peers. The knob snaps by at most half a step, rounded down and capped at two points. Sliders enter a match within one point and leave it beyond two. See [gesture and routing tests](../Tests/KnobGestureChecks.swift) and [volume tests](../Tests/VolumeChecks.swift).

## Adding an adapter

The extension points live in [KnobDevice.swift](../Hardware/HID/KnobDevice.swift). They are Swift source interfaces compiled with the app.

1. Add a type under `Hardware/Devices` conforming to `KnobAdapter`. Define `name`, an exact `identity` dictionary, the required `usage` pair and `makeDecoder()`. Keep all product-specific identifiers and wire-format details in the adapter. Avoid machine-specific locations, serial numbers and Bluetooth addresses.
2. Implement `KnobReportDecoder.decode(id:payload:)`. Check the ID and length before indexing. Consume the borrowed bytes synchronously and emit only supported `Turn` values. Discard unsupported inputs. The current transport provides a buffer of up to 64 bytes.
3. Add a distinct case with a permanent raw string in `KnobModel` and return the adapter type from `adapter`. The picker and connection watcher iterate registered models. Ensure a new profile cannot also match an existing model.
4. Leave `serviceIdentity` at its default of `nil` unless the device uses the same five standard media usages and the service relationship has been verified. Other report formats may require direct input only.
5. Extend [DeviceChecks](../Tests/DeviceChecks.swift). Use synthetic property fixtures and short gesture packets. Cover missing or conflicting IDs, unrelated keyboards, reconnects, invalid lengths, releases, duplicate presses and decoder reset. Run `zsh check.sh` before hardware testing.

For a physical check, use a device you control. Verify selection with two distinct locations, then disconnect the selected device while the other remains attached. Confirm no fallback to the second device. Reconnect and check the five gestures, normal keyboard behavior and system volume. Pause and quit to verify release. Keep hardware results separate from simulated test results.
