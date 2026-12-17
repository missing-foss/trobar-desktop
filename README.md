<!--
SPDX-FileCopyrightText: 2026 missing-foss

SPDX-License-Identifier: GPL-3.0-or-later
-->

# Trobar desktop

[![OpenSSF Scorecard](https://api.securityscorecards.dev/projects/github.com/missing-foss/trobar-desktop/badge)](https://securityscorecards.dev/viewer/?uri=github.com/missing-foss/trobar-desktop)
[![Support on Ko-fi](https://img.shields.io/badge/Ko--fi-support-FF5E5B?logo=kofi&logoColor=white)](https://ko-fi.com/missingfoss)

Flutter app (Linux / macOS / Windows) that syncs
[Trobar](https://github.com/missing-foss/trobar-server) library selections
onto SD cards, USB drives, and local folders — the client for network-less
DAPs that only ever see a card.

## Install

Grab the build for your OS from Releases (tags `vX.Y.Z`):

- **Linux x64**: tarball — untar and run `./trobar_desktop` (glibc 2.39+).
  Requires **`libnotify`** at runtime (for completion notifications) —
  Debian/Ubuntu `libnotify4`, Fedora `libnotify`. It's present on virtually
  every desktop Linux (GNOME/KDE pull it in); on a minimal system without it
  the app won't start, so install it first. `./install.sh` checks for it.
- **Windows / macOS**: zip — unzip and run. No external dependencies
  (transcoding is handled by the server, so ffmpeg is no longer needed on
  any platform). These builds are **unsigned**: Windows SmartScreen will
  warn ("Windows protected your PC" → More info → Run anyway), and macOS
  Gatekeeper will refuse to open it until you right-click → Open (or allow
  it under System Settings → Privacy & Security). No code-signing
  cert / Apple notarization yet — both are paid, out of scope for now.
  The macOS build isn't sandboxed, so that it can find your cards wherever
  macOS mounts them.

On older Linux distributions, or if you'd rather build it yourself, see
Build below.

## How it works

The pairing lives **on the card** (`.trobar/device.json`), so any machine
running this app recognises it and syncs it as the right device — the app
stores nothing per-device. Sync is the same server-driven diff the Android app
uses (the server computes what the card is missing; files are written
atomically and acked with the real byte count), and **transcoding is
server-side** — the client just downloads whatever it's served. The full model
(sync protocol, on-device naming, playlists, artist pictures) is in the
[Desktop client guide](https://missing-foss.org/trobar-server/clients/desktop/).

> **Security:** the pairing token is stored in plaintext on the card so it
> travels with it — treat a lost or stolen card as a credential to revoke
> (regenerate it under *Profile → Devices* in the web app). See
> [SECURITY.md](SECURITY.md).

### Sync logs

Each sync writes what it did to a file in a `logs` folder beside the app's
settings, and the last 20 are kept. **Show sync logs** on the start screen
opens that folder, so a log can be attached to a report. The folder is:

- Linux: `~/.config/trobar-desktop/logs` (or under `$XDG_CONFIG_HOME`)
- Windows: `%APPDATA%\trobar-desktop\logs`
- macOS: `~/Library/Application Support/trobar-desktop/logs`

A log names each track by its id and its path on the card, and says each
question asked and its answer. It never holds the pairing token, the
server's address, where the card sits on the computer, or anything from the
files themselves.

## Develop

```
flutter pub get
flutter test
flutter run -d linux    # or macos / windows
```

## Build

```
flutter build linux     # bundle in build/linux/x64/release/bundle/
flutter build macos
flutter build windows
```

The UI is available in English and French (follows the system locale).

## Support

Trobar desktop is free software, like the rest of Trobar. If it keeps your cards in sync, you can [support Trobar on Ko-fi](https://ko-fi.com/missingfoss).

Support pays for test devices, infrastructure and Claude. Mostly, it buys a good coffee and keeps the motivation going for the next projects.

## License

Licensed `GPL-3.0-or-later` (see [LICENSE](LICENSE)), same as the Android
client. Bundled third-party components (the Flutter engine and Dart
packages) keep their own licenses — see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Contributing a translation? See [Translating Trobar](https://missing-foss.org/trobar-server/project/translations/).
