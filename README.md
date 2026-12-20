<img src="docs/icon.png" width="96" align="left" alt="SiriMote Amp icon">

# SiriMote Amp

A tiny macOS menu-bar app that turns an **Apple Siri Remote** into a Mac media
remote **and** a remote for a hi-fi amplifier. Media and transport keys control
macOS, the mic button talks to a voice assistant, and the volume / ring keys
control an amplifier by **infrared** through a Logitech Harmony Hub (running the
community [Melodious](https://github.com/schlambos/harmony-hub-control) firmware), a Broadlink
blaster, or any HTTP/shell IR bridge.

<br clear="left">

It was written for a **Pro-Ject MaiA S2** driven through a Harmony Hub, but the
amplifier side is configurable, so any device you can teach to the hub (or blast
over HTTP) works.

> Not affiliated with Apple, Logitech, Pro-Ject, or Eternal Storms Software
> (makers of the original *SiriMote*). "Siri Remote" and the product names are
> trademarks of their respective owners; used here only to describe compatibility.

## Features

- Maps every Siri Remote button to a Mac action or an IR command, with separate
  **press** and **hold** actions and an adjustable hold threshold.
- Controls an amplifier's volume, mute and power over IR.
- **State-aware power:** one TV-hold turns the amp on or off the right way, by
  checking whether the amp's USB audio interface is currently present.
- **Push-to-talk:** hold the mic button to dictate into a voice assistant
  (the app's own mic button, or macOS Dictation).
- Robust, connectionless IR sending over the hub's local HTTP API — no cloud.
- Everything is configured in a **Settings window**; changes apply live, no restart.
- Suppresses the matching macOS media keys so the Mac's own volume/mute don't
  double-fire when the remote already handles them.

### Default button map

| Button | Press | Hold |
|---|---|---|
| Power | **Amp power on / off** | macOS default |
| Ring left | Previous track | Rewind |
| Ring right | Next track | Fast-forward |
| Ring up / down | Amp volume ± (IR), one step per press | — |
| Ring center | Play / Pause | — |
| Play / Pause | macOS default | — |
| Volume + / − | macOS default | — |
| Mute | macOS default | — |
| Menu | Open Apple Music | Music's full-screen Now Playing view, on / off |
| TV | Sleep the Mac | — |
| Siri / mic | Hold to talk (voice) | — |

**macOS default** means the app sends nothing for that button — macOS's own
Bluetooth handling takes care of it (volume, mute, play / pause, and the Shut Down
dialog on a long Power hold). **Not set** means the button does nothing.

Any button can be remapped to any action in Settings. Available actions:
`none, sleep, sleepOptions, previousTrack, nextTrack, rewind, fastForward,
playPause, openApp, musicNowPlaying, toggleWindow, claudeVoice, ampVolumeUp, ampVolumeDown,
ampMute, ampPower, ampChannelUp, ampChannelDown, macVolumeUp, macVolumeDown,
macMute`.

A **Power tap** toggles the amp on or off (`ampPower` checks the amp's USB audio
interface and sends the right command). The app suppresses the remote's power key
so a tap doesn't also sleep the Mac. A long **Power hold** does nothing in the app,
but macOS raises its own Shut Down / Restart dialog on a sustained power-key hold —
a level the app can't intercept — so use a quick tap for amp power.

## Screenshots

| | |
|---|---|
| ![Buttons tab](docs/screenshots/buttons.png) | ![Amplifier tab](docs/screenshots/amplifier.png) |
| ![Voice tab](docs/screenshots/voice.png) | ![Apps & System tab](docs/screenshots/apps-system.png) |

The Settings window: per-button mapping, amplifier / IR setup, push-to-talk, and
the app the Menu button opens. Changes apply live, no restart.

## Requirements

- macOS 13 (Ventura) or later
- An Apple Siri Remote (the HID remote; pair it over Bluetooth first)
- Xcode or the Xcode Command Line Tools (`xcode-select --install`) to build
- For amp control: a Logitech Harmony Hub running Melodious, or a Broadlink
  RM-series blaster, or any HTTP/shell IR bridge

## Pairing the Siri Remote with your Mac

A Siri Remote normally belongs to an Apple TV, so you pair it with the Mac first.

**Supported remotes:** the aluminium Siri Remote with a clickpad — 2nd generation
(Lightning, 2021) and 3rd generation (USB-C, 2022). The older 1st-generation
glass-touch remote is recognised too. The app identifies the remote by Apple's HID
vendor and the remote's product ID (`0x0314` / `0x0315`, and `0x0266` / `0x026D`
for older ones), **not** by name — so the serial-number name it pairs under is fine.
Developed and tested with an aluminium clickpad Siri Remote.

1. **Charge it** (Lightning or USB-C) before you start.
2. If an **Apple TV** is nearby, turn it off, unplug it, or move well away — the
   remote keeps reconnecting to it and that blocks Mac pairing.
3. Hold **Back (☰ / Menu)** and **Volume Up (+)** together for about **5 seconds**,
   right next to the Mac. (On older remotes the combination is **Menu + Volume Up** —
   same buttons, older name.)
4. Open **System Settings → Bluetooth**. The remote appears under *Nearby Devices* /
   *Other Devices*, usually as a string of letters and numbers (its serial — that's
   normal). Click **Connect**.

> A Siri Remote pairs with **one** device at a time: pairing it with the Mac
> unpairs it from the Apple TV (and resets any TV IR volume codes it had learned).
> To give it back to the Apple TV later, hold the same buttons next to the Apple TV.

**If the remote doesn't appear:** make sure it's charged; keep any Apple TV off;
hold the buttons within a few centimetres of the Mac; if a stale entry is already
listed in Bluetooth, remove it and try again. After it connects, grant **Input
Monitoring** (and **Accessibility**) when the app asks — see *Permissions* below.

## Build & install

```sh
./build.sh
open build/SiriMoteAmp.app
```

`build.sh` compiles with Swift Package Manager, assembles `SiriMoteAmp.app`,
embeds the icon, and ad-hoc code-signs it. It's a background (menu-bar) app, so
it has no Dock icon — look for the remote glyph in the menu bar.

If you also run the original **SiriMote**, quit it first: only one app can take
exclusive control of the remote.

## Permissions

On first launch, grant these in **System Settings › Privacy & Security**, then
quit and reopen the app:

- **Input Monitoring** — to read the remote's buttons.
- **Accessibility** — to post media keys, suppress the Mac's duplicate media
  keys, and press a voice assistant's mic button.
- **Local Network** — to reach the Harmony Hub (allowed when macOS prompts).
- **Automation** (System Events) — only if you use macOS Dictation or the
  Sleep/Restart dialog; macOS prompts once on first use.
- **Control of Music** (macOS 27.3 and later) — for play/pause, next, previous
  and seeking. macOS 27.3 rejects media keys posted by the app, so there it
  controls Apple Music directly; other players are not controlled. Allow it when
  macOS asks, or set Music to *Always* for the app under *System & App
  Protection Override*.

By default the app is ad-hoc signed, so macOS asks for these again after each
rebuild. To keep them, create a self-signed **Code Signing** certificate named
`SiriMote Amp Local Signing` in Keychain Access (Certificate Assistant › Create a
Certificate). `build.sh` uses it when present; set `SIGN_IDENTITY` to use another.

## Configuration

Open **Settings** from the menu-bar icon (or ⌘,). Tabs:

- **Buttons** — a press/hold action picker per button, the hold threshold, and
  the ring-volume auto-repeat toggle.
- **Amplifier** — IR mode, hub host (with *Find Hub*), amp device picker,
  command names, power frame counts, live connection status, and test buttons.
- **Voice** — voice method and mode, target app, mic control name, and a test.
- **Apps & System** — the app the TV button opens, the Power-press behaviour,
  *Open config file*, and *Reset to defaults*.
- **Log** — the live event log (with *Copy* / *Clear* and raw-HID logging).

Changes save and apply immediately. Settings live in
`~/Library/Application Support/SiriMoteAmp/config.json`, which you can also edit
by hand. Keys under `amp`:

| Key | Meaning |
|---|---|
| `mode` | `"melodious"` (HTTP, default), `"harmony"` (WebSocket), `"command"`, or `"http"` |
| `harmonyHost` | The hub's IP address; empty = find it automatically |
| `harmonyDevice` | The amp's name as shown in the picker; empty = look for "Maia"/"Pro-Ject" |
| `melodiousDeviceId` | The amp's numeric device id on the hub (used by `"melodious"` mode); set it by picking the amp in Settings |
| `volumeUp`, `volumeDown`, `mute` | Command names on the hub |
| `channelUp`, `channelDown` | Command names for ring up / down (empty = disabled) |
| `powerOff`, `powerOn` | Power command names (multi-frame Mute bursts) |
| `powerOffFrames`, `powerOnFrames` | Mute frames per power code (default 9 / 1); *Apply power codes to hub* rewrites them |
| `volumeRepeat` | `true` to auto-repeat ring volume while held (default `false`) |
| `ampAudioMatch` | Audio-device name fragments that mean the amp is on, for state-aware power |

Voice keys at the top level: `voiceMethod` (`"claudeMic"` presses the app's own
mic button, found by its accessibility name `voiceControlName`, default
`"Dictate"`; `"macDictation"` toggles macOS Dictation via the Edit menu),
`voiceMode` (`"pushToTalk"` default, or `"toggle"`), and `voiceAppBundleID`
(default the Claude desktop app). macOS Dictation uses the system's default input
device and must be enabled in System Settings › Keyboard › Dictation.

## IR amplifier setup

### Harmony Hub + Melodious (recommended)

Logitech shut down the Harmony cloud, so the stock app can no longer add devices.
On an end-of-life hub, install the community
[**Melodious**](https://github.com/schlambos/harmony-hub-control) firmware (the
*harmony-hub-control* project), which serves an offline web UI from the hub at
`http://<hub-ip>:8080`. Melodious needs a **rooted** hub; rooting is done by the
separate [harmony-hub-root](https://github.com/schlambos/harmony-hub-root) tool.

> ⚠️ **Rooting / reflashing a Harmony Hub voids its warranty and can brick the
> device.** Do it only if you understand the risk and follow the
> [harmony-hub-root](https://github.com/schlambos/harmony-hub-root) and Melodious
> instructions. This app does not root anything — it only talks to a hub that
> already runs Melodious (or the stock engine).

1. In Melodious, **add a device** (type *Amplifier*, your amp's make/model) and
   **learn** its buttons: point the amp's own remote at the **front** of the hub
   and teach `VolumeUp`, `VolumeDown`, `Mute`, and optionally `ChannelUp` /
   `ChannelDown`. Place the hub where its IR reaches the amp.
2. In SiriMote Amp › Settings › **Amplifier**, set the hub host (or *Find Hub*),
   pick your amp in the device picker, and use the **test buttons** to confirm.

By default (`mode: "melodious"`) each command is a single stateless HTTP POST to
`/api/ir-send` on port 8080. This avoids holding a WebSocket open on the hub's
stock engine (port 8088), which allows only a few connections and drops idle ones
— the cause of "connection abort" churn. `mode: "harmony"` is still available and
uses the stock engine's WebSocket.

### Decoding RC5 captures (Pro-Ject MaiA S2 example)

The MaiA S2 uses **RC5, 36 kHz, address 10**. If a learned capture is noisy (the
amp steps twice or ignores it), relearn it with one short press ~3–5 cm from the
front of the hub, or replace it with a clean single-frame code:

| Command | RC5 command |
|---|---|
| `VolumeUp` | 22 |
| `VolumeDown` | 21 |
| `ChannelUp` | 16 |
| `ChannelDown` | 17 |
| `Mute` | 12 |

Power uses `Mute` held: the app stores a `PowerOff` code that repeats the Mute
frame ~9 times (≈1 s, a long press = standby toggle) and a `PowerOn` code of one
frame (a short press wakes the amp). Tune the counts in Settings and click
*Apply power codes to hub*.

### Broadlink RM blaster (alternative)

Build with `WITH_BROADLINK=1 ./build.sh`, set `mode: "command"`, and point the
command fields at the bundled helper:

```sh
cd ~/Library/Application\ Support/SiriMoteAmp
venv/bin/python broadlink_ir.py setup
venv/bin/python broadlink_ir.py learn vol_up
venv/bin/python broadlink_ir.py learn vol_down
venv/bin/python broadlink_ir.py learn mute
```

Then set `volumeUp` to
`"$HOME/Library/Application Support/SiriMoteAmp/venv/bin/python" "$HOME/Library/Application Support/SiriMoteAmp/broadlink_ir.py" send vol_up`
(likewise `vol_down`, `mute`; escape the quotes in JSON).

### Any other IR bridge

Set `mode: "http"` and put URLs in `volumeUp` / `volumeDown` / `mute` (sent as
POST), e.g. an ESPHome board: `http://ir-blaster.local/button/vol_up/press`. In
`mode: "command"`, each value is any shell command.

## Troubleshooting

- **A button does nothing.** Open Settings › Log, enable raw-HID logging, and
  press the button. Add any unmapped code to `customHIDMap` in `config.json`,
  e.g. `"0C:0060": "tv"`.
- **The Mac shows a Shut Down dialog on a long Power press.** That's macOS acting
  on the power key itself, which the app can't fully intercept. Use a quick **Power
  tap** (which the app handles as amp power); only a sustained hold triggers the
  dialog.
- **Amp commands don't arrive.** Check the hub host and that the amp is selected
  in Settings › Amplifier; the status line and test buttons tell you if the hub
  is reachable. Make sure the hub's IR emitter faces the amp.
- **Media keys double-fire.** The app suppresses the matching macOS media key
  only within a short window of remote activity; a key pressed on a keyboard
  while the remote is idle still works normally.

## Credits & links

- [Melodious](https://github.com/schlambos/harmony-hub-control) — offline
  firmware / web UI for end-of-life Harmony Hubs, by schlambos.
- [harmony-hub-root](https://github.com/schlambos/harmony-hub-root) — the tool
  that roots the hub so Melodious can be installed. See also the
  [harmony-ng](https://github.com/iranl/harmony-ng) local-firmware project.
- Inspired by [SiriMote](https://eternalstorms.at/sirimote) by Eternal Storms
  Software, which maps the Siri Remote to macOS media keys.

## Version history

See [CHANGELOG.md](CHANGELOG.md).

## License

[MIT](LICENSE).
