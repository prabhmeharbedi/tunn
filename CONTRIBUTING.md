# Contributing to Tunn

You need macOS 14.2 or later and a Swift toolchain with the macOS 26 SDK, from Xcode 26 or the Command Line Tools.

```bash
./scripts/test.sh            # run the tests
./build.sh --no-install      # build Tunn.app in this folder
./build.sh                   # build, replace the copy in /Applications, and launch it
```

Plain `swift test` can fail with a missing `SwiftUIMacros` plugin when only the Command Line Tools are installed. The scripts choose a working SDK.

## Where things are

| Folder | Contents |
| --- | --- |
| `Models/` | Data types and saved settings |
| `Services/` | Player polling, lyrics, audio, Keychain, overlay windows |
| `Party/` | Party Mode: choosing the TV and what it shows |
| `Hue/` | Philips Hue: finding the bridge, pairing, the encrypted color stream and the light show |
| `Controls/` | Keyboard shortcuts |
| `SongFilm/` | Song Film: scenes, shader and video export |
| `Views/` | The stage, scenes, mini-player and lyric styles |
| `Views/Settings/` | One file per settings tab |

[SYNC.md](SYNC.md) explains how lyrics stay in time.

## Common changes

- **New setting:** add the property and a row in `fields` in `AppSettings.swift`, then a control in `Views/Settings/`. A setting without a control is a bug.
- **New edge light style:** add a case to `EdgeLightStyle` and a drawing function in `EdgeLightView.swift`.
- **New lyric style:** add a case to `LyricStyle`. The compiler shows the places that need it.

## Before you open a pull request

- Keep each pull request to one change, and open an issue first for large ones.
- Add a test for fixed bugs and for parsing, matching or timing logic.
- Never block the audio callback: no allocation, waiting on locks or logging.
- Keep the limits in `HueShow.swift`. They stop the lights from flashing fast enough to harm people with photosensitive epilepsy.
- Never log Hue keys, and never accept a bridge whose certificate changed.
- Anything that moves on the stage runs on every screen refresh. Measure it with the command below, before and after.
- Do not commit lyrics, audio, video or artwork you do not own.

To review settings screens as images:

```bash
TUNN_SNAPSHOTS=/tmp/tunn ./scripts/test.sh --filter "settingsScreens|stageLayouts"
```

To measure how much work a stage needs, in billions of processor instructions per second:

```bash
TUNN_BENCH="Song Film/Ship (3D Wall),OLED/Classic Karaoke" ./scripts/test.sh --filter stageCost
```

To test the Hue connection without a bridge, using a stand-in on your Mac:

```bash
./scripts/fake-hue-bridge.sh
```

## Making a release

Set the version in `build.sh`, update `CHANGELOG.md`, then push a tag like `v1.2.0`. GitHub builds the DMG into a draft release. Open that DMG on a real Mac before you publish the draft.

By contributing, you agree that your work is licensed under [GPL-3.0](LICENSE).
