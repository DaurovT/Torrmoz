# TorrMoz

A minimal native BitTorrent client for macOS: one window, progress rings, desktop widgets.
Built with Swift and SwiftUI on top of [libtransmission](https://github.com/transmission/transmission).

The Windows version lives in [windows/](windows/README.md).

## Requirements

- macOS 14 or later, Apple Silicon
- Xcode 16 or later
- `brew install cmake ninja xcodegen`

## Build and run

```sh
git clone --recurse-submodules <repo-url> torrmoz
cd torrmoz
./scripts/build-engine.sh        # libtransmission, once (~1 min)
xcodegen generate                # creates TorrMoz.xcodeproj from project.yml
open TorrMoz.xcodeproj           # Run the "TorrMoz" scheme
```

Without Xcode's UI: `xcodebuild -project TorrMoz.xcodeproj -scheme TorrMoz build`.

Development builds are signed with the team set in `project.yml` (`DEVELOPMENT_TEAM`).
The app and its widgets share data through the App Group `<TEAM_ID>.app.torrmoz`.

## Engine check without the app

```sh
swift run torrmoz-cli "magnet:?xt=urn:btih:..."          # magnet link
swift run torrmoz-cli ~/Downloads/file.torrent --limit   # .torrent, limited to 1 MB/s
```

## Release

```sh
TEAM_ID=XXXXXXXXXX ./scripts/release.sh
```

Builds a Release, signs it with the team's **Developer ID Application** certificate, packs
`build/release/TorrMoz-<version>.dmg` with the installer background from `Design/DMG`, and notarizes it.
One-time setup is described at the top of the script.

## Layout

| Path | What it is |
| --- | --- |
| `App/` | The macOS app (SwiftUI): window, add window, settings, menus |
| `Widgets/` | WidgetKit extension: small, medium and large widgets, "Pause all" and "Limit" buttons |
| `Shared/` | Code used by both: formatting, colors, the widget snapshot |
| `Sources/CTorrentEngine` | Small C wrapper over libtransmission's C++ API (`engine_bridge.h`) |
| `Sources/TorrentEngine` | Swift API: the `TorrentEngine` protocol and `TransmissionEngine` |
| `Sources/torrmoz-cli` | Command-line engine check |
| `Vendor/transmission` | Transmission 4.1.4 (git submodule) |
| `Design/` | App icon (with Icon Composer layers) and the DMG background |
| `scripts/` | `build-engine.sh`, `release.sh` |

The app only talks to the `TorrentEngine` protocol, so the engine can be replaced later
(for example with libtorrent) without changing the UI.

## Localization

Russian is the source language; English is in `App/Localizable.xcstrings` and
`Widgets/Localizable.xcstrings`. The app follows the system language.

## License

GPL-3.0, see [LICENSE](LICENSE). libtransmission is available under GPLv2 or GPLv3;
TorrMoz uses it under GPLv3.
