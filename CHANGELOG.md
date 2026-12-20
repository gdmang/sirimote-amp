# Changelog

All notable changes to SiriMote Amp are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [1.1.0] - 2026-12-20

### Added

- Holding **Menu** switches Music's full-screen Now Playing view on; holding it
  again switches it off. The action is available for any button.
- The version is shown in the menu-bar menu and at the bottom of the Settings window.
- This changelog.

### Changed

- On macOS 27.3 and later, the ring controls Apple Music directly (play / pause,
  next, previous, rewind and fast-forward). Other players are not controlled there.
- `build.sh` signs with a local self-signed certificate when there is one, so
  macOS can recognise updates as the same app instead of asking for every
  permission again. Without one it still signs ad-hoc.

### Fixed

- The ring's media buttons did nothing on macOS 27.3, which blocks media keys
  posted by apps.
- Dead links in the README credits, which now also credit the Harmony rooting tools.

## [1.0.0] - 2026-12-20

Initial public release.

### Added

- Press and hold actions for every Siri Remote button, with an adjustable hold
  threshold. *Mac default* leaves a button to macOS; *Not set* makes it do nothing.
- Amplifier volume, mute and power over infrared, through a rooted Logitech Harmony
  Hub running Melodious, a Broadlink blaster, or any HTTP / shell IR bridge.
- State-aware amp power: the app checks whether the amp's USB audio interface is
  present and sends the matching on or off command.
- Push-to-talk: hold the mic button to dictate into a voice assistant or macOS Dictation.
- A Settings window for buttons, amplifier, voice, and apps, with a live log.
  Changes apply without a restart.
- App icon, README, and a guide to pairing the Siri Remote with a Mac.

[1.1.0]: https://github.com/gdmang/sirimote-amp/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/gdmang/sirimote-amp/releases/tag/v1.0.0
