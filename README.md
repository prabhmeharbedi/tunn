<h1 align="center">Tunn</h1>

<p align="center"><em>Say it like “tune”.</em></p>

<p align="center">Lyrics that take over your Mac, even the lock screen, and a light around the screen that follows the beat.<br>A free, native macOS app for Spotify and Apple Music.</p>

<p align="center">
  <a href="https://github.com/prabhmeharbedi/tunn/releases/latest/download/Tunn.dmg"><img src="https://img.shields.io/badge/Download_for_Mac-C155E8?style=for-the-badge&logo=apple&logoColor=white" height="44" alt="Download Tunn for Mac"></a>
</p>

<p align="center">Free · macOS 14.2 or later · Apple silicon and Intel</p>

<p align="center"><img src="docs/demo.webp" width="960" alt="Tunn playing seven songs: lyrics behind the person on the cover, in the stars, around a record, in the rain, filling the screen, falling, and on the lock screen"></p>

## What it does

- **Fourteen lyric scenes** that fill the screen. Words pass *behind the person on the album cover*, light up as constellations, play on a stadium screen above the crowd, rise from the sea at sunset, or open like windows into the cover
- **Lyrics on the lock screen.** Lock your Mac and the song carries on. Touch any key and it makes way for your password
- **A neon rim** around the screen, and around the notch, in the album's colors
- **Every script**: Punjabi, Hindi, Arabic and more are drawn whole, never letter by letter
- **Ten classic styles** beside the cover or on your desktop, with timing you can adjust per song
- **Song Film**: the album cover becomes liquid, ribbed glass, a kaleidoscope, a wall of lights or a tunnel, and moves with the music. Save it as an MP4
- **Party Mode**: lyrics and visuals fill your TV, and your Philips Hue lights follow the song
- **Edge light** in 13 styles that takes its colors from the album cover and follows the beat
- **Stage** with animated backdrops and a vinyl view
- **Desktop** mini-player in 4 styles, live album wallpaper, and hidden desktop icons
- **Audio FX** with pitch, reverb, echo, moving sound and a 10-band equalizer, applied only to your music player

Lyrics come from [LRCLIB](https://lrclib.net), a community database. When a song has only line timing, word highlights inside each line are estimated.

## Install

[**Download Tunn.dmg**](https://github.com/prabhmeharbedi/tunn/releases/latest/download/Tunn.dmg), open it and drag Tunn into Applications. You do not need to clone anything. Tunn is not notarized by Apple, so macOS blocks it the first time:

1. Open Tunn. When macOS shows a warning, click **Done**, not **Move to Trash**.
2. Open **System Settings → Privacy & Security** and scroll down to **Security**.
3. Next to the Tunn message, click **Open Anyway**, enter your password and confirm. The button is there for about an hour. If it is missing, open Tunn again.

You do this once for each version you install. Only do it for a copy from this page.

### Update

Tunn tells you when a new version is out. Click **Download**, quit Tunn, then drag the new copy into Applications and replace the old one. Your settings stay. macOS may ask for the same permissions again.

## Lyrics on the lock screen

1. Turn on **Lyrics on the lock screen** in **Settings → Desktop**. **Preview** shows it without locking.
2. Play a song and press `⌃⌥L`, or lock your Mac any other way.

Your Mac locks as usual, and the password field stays in charge. Press a key or move the pointer and the lyrics step aside for six seconds. They leave when you unlock.

macOS has no official way to do this, so a macOS update can stop it from working. Nothing else in Tunn depends on it.

## Party Mode

1. Connect a TV to your Mac with a cable or AirPlay.
2. Press `P` in Tunn, or `⌃⌥P` from any app.

The TV shows the cover, title and lyrics, with a new look for every song. If the TV turns off, Tunn waits and continues when it comes back. Without a TV, the party fills your Mac's screen. Press `P` or `Esc` to stop.

### Philips Hue lights

You need a Hue Bridge on the same network as your Mac.

1. In the Philips Hue app, make an **Entertainment Area** with the lights you want. Without one, the lights only change color slowly.
2. In Tunn, open **Settings → Party** and click **Find My Bridge**.
3. Press the round button on the bridge.

The lights go back to how they were when the party stops.

**Lights that change with music can affect people with photosensitive epilepsy.** Tunn limits how fast and how deeply they change, but that is not a medical guarantee. Ask your guests first. You can turn off **Swell on the beat**.

## Song Film

Choose **Stages**, then **Song Film**, at the top of the window. Your Mac draws it from the album cover, and changes the look at new parts of the song. A chorus looks the same each time it returns.

**Save as Video** in **Settings → Look** makes an MP4 of the whole song, or a 30-second vertical clip from the current moment. The file has no sound. Add the song in Instagram or your editor.

## Permissions

| macOS asks for | Why |
| --- | --- |
| Control of Spotify or Music | Read the current song. Play, pause, skip and seek |
| System Audio Recording | Follow the beat and apply Audio FX. Optional |
| Devices on your local network | Find and control your Hue Bridge. Only if you connect one |

Builds are not signed with a Developer ID, so macOS may ask again after you rebuild. See [PRIVACY.md](PRIVACY.md) for every service the app contacts.

## Shortcuts

While Tunn is in front:

| Keys | Action |
| --- | --- |
| `Space` | Play or pause |
| `←` `→` | Previous or next song |
| `⇧←` `⇧→` | Back or forward 10 seconds |
| `↑` `↓` | Louder or quieter |
| `F` | Full screen |
| `P` | Party Mode |
| `S` | Next scene, or next stage |
| `L` | Next lyric style |

From any app:

| Keys | Action |
| --- | --- |
| `⌃⌥P` | Party Mode |
| `⌃⌥Space` | Full-screen album |
| `⌃⌥L` | Lock your Mac with lyrics if you turned that on. Otherwise the Standby scene, which does not lock it |
| `⌃⌥D` | Hide desktop icons |
| `⌃⌥E` | Edge light |

## Known limits

- Audio FX changes pitch and tone, not tempo. A live stream cannot be slowed without falling behind the player.
- Some songs have no timed lyrics, or only lyrics for a different version.

## Build it yourself

You need macOS 14.2 or later, the Xcode Command Line Tools (`xcode-select --install`) with the macOS 26 SDK, and the Spotify or Apple Music desktop app.

```bash
git clone https://github.com/prabhmeharbedi/tunn.git
cd tunn
./build.sh
```

This builds the app, replaces any copy in `/Applications`, and opens it. Use `./build.sh --no-install` to only build it, or `scripts/make-dmg.sh` to make a DMG in `dist`.

## Contribute

Bug reports, ideas and pull requests are welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md), or look at the [open issues](https://github.com/prabhmeharbedi/tunn/issues). [SYNC.md](SYNC.md) covers how timing works.

## License

Made by Prabhmehar Bedi · [Instagram](https://www.instagram.com/prabhmeharbedi/) · [LinkedIn](https://www.linkedin.com/in/prabhmeharbedi/)

[GPL-3.0](LICENSE). You can use, change and share Tunn. If you distribute a changed version, you must share its source under the same license.

The demo uses public-domain pictures: *The Great Wave* by Hokusai, *The Starry Night* by Van Gogh, and the Cosmic Cliffs by NASA, ESA, CSA and STScI. Its songs are made up.

Tunn is not affiliated with Spotify, Apple, Philips or Signify.
