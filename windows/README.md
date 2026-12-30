# TorrMoz for Windows

The same client as on the Mac: one window, progress rings, the same engine
(libtransmission through `Sources/CTorrentEngine`). The UI is C# on .NET 10 and Avalonia.
Windows 10 2004 or later, x64. No desktop widgets yet.

## Layout

| Path | What it is |
| --- | --- |
| `engine/` | CMake build of the engine as `torrmoz_engine.dll` |
| `src/TorrMoz.Core` | Engine wrapper, app model, formatting, translations |
| `src/TorrMoz` | Window, add window, settings, tray, Windows integration, updates |
| `tests/TorrMoz.Tests` | Model tests and tests against the real engine |

## Build

GitHub Actions (`.github/workflows/windows.yml`) builds, tests and packs the installer on
every push that touches the Windows code; download it from the run's artifacts.

For development on a Mac (the UI and the engine run there too):

```sh
cmake -S windows/engine -B build/win-engine-mac -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build/win-engine-mac --target torrmoz_engine
cd windows
dotnet test --project tests/TorrMoz.Tests
dotnet run --project src/TorrMoz -f net10.0
```

## Release

Push a tag `win-vX.Y.Z`. The workflow uploads the installer and the update feed to the
pre-release tagged `windows`; installed copies update from there.
The first download is `TorrMoz-win-Setup.exe` from that release.

The installer is not code-signed yet, so Windows SmartScreen warns on first run
("More info" → "Run anyway").
