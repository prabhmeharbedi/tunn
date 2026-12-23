# Changelog

## 1.2.0

### Added
- Fourteen lyric scenes that fill the whole picture: Behind the Cover, Constellation, Concert, Window, Sunset, Mosaic, Echo, Orbit, Rain, Word Wall, Drift, Wheel, Flight and Gravity. Some words bring a small picture with them.
- Lyrics on the lock screen, with playback buttons. Off until you turn it on. Touch a key or the pointer and they step aside for your password.
- Neon Rim, an edge light that follows the notch.
- A bar at the top that changes the scene with one click. **Stages** brings back the cover and lyrics side by side.

### Changed
- New installs start with Behind the Cover and Neon Rim. If you still used the old defaults, Classic Karaoke and Ribbon, you move to the new ones once. You can switch back in Settings.
- Party Mode moves to a new scene for every song.
- Most scenes need far less processor work than the old default look. They use more memory.

### Fixed
- Standby no longer pushes its clock and buttons off a wide screen.

## 1.1.1

- Uses far less processor time while a song is paused or Tunn is out of sight.
- No more short freeze when a new song's lyrics load.
- The About section says how to pronounce Tunn: like “tune”.

## 1.1.0

### Added
- Party Mode: lyrics and visuals fill a TV connected by cable or AirPlay, with a new look for every song.
- Philips Hue lights that take the album's colors and follow the beat during a party.
- Song Film: the album cover turned into five kinds of moving picture that follow the music. Save one as an MP4, full length or as a 30-second vertical clip.
- Keyboard shortcuts for play, pause, skip, seek, volume, full screen, Party Mode, stages and lyric styles.
- A script that builds a DMG.
- GPL-3.0 license.
- Welcome screen that explains each macOS permission before it is requested.
- Settings for features that had no controls: 12 edge light styles, light shape and speed, displays, mini-player styles, desktop lyric placement, wallpaper blur and Standby.
- Open at login.
- A notice when a new version is out, with a switch to turn it off.
- An About section with the project's links and credits.
- VoiceOver labels, adjustable scrubbers and Reduce Motion support. A warning on the flashing light style.

### Fixed
- The app does about half the work it did before while a song plays, or less, so it no longer stutters on large screens.
- Tunn stops drawing when its window is covered, minimized or on another desktop.
- Long lyric lines no longer overlap each other.
- Serif lyrics no longer show twice for a moment when the line changes.
- The cover and lyrics stay together in the middle of wide screens.
- Pausing Apple Music no longer switches to a paused song in Spotify.
- Covers for Apple Music songs are only used if the title and artist match.
- Lyrics and covers load by themselves once the network is back.
- The stage says when macOS blocks access to the player, or when a song has no synced lyrics.
- Opening a second copy of the app shows the one that is already running.
- Audio FX and beat sync now start, stop and update as soon as you change them. Before, they needed a relaunch or Reconnect.
- Audio FX now affects only the music player. It could previously process all system sound, including calls.
- Audio follows you when you switch speakers or headphones.
- The player is no longer left muted if the effects engine fails to start.
- Audio FX settings are saved. One unreadable setting no longer resets all the others.
- Changing the lyric position moves the desktop lyrics. Wallpapers close when a monitor is unplugged.
- Settings text is readable in the light theme.

### Changed
- "Slowed + Reverb" and "Nightcore" are now "Deep + Reverb" and "Bright + High". They change pitch, not tempo.

### Removed
- Music videos. They were unreliable.
