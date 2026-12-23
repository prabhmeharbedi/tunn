# Privacy

Tunn has no account, analytics or server of its own. Audio is analyzed in memory on your Mac. It is never saved or sent.

These services receive a request when the matching feature is used. As with any website, they also see your IP address.

| Service | When | What is sent |
| --- | --- | --- |
| LRCLIB | A song plays | Title, artist, album, duration |
| Spotify image servers | A Spotify song plays | Artwork address |
| Apple iTunes Search | An Apple Music song plays, or you search | Title and artist, or your search |
| GitHub | Once a day, or when you click **Check Now** | Nothing about you or your music. Turn it off with **Tell me about new versions** in the App settings |

Song Films are drawn on your Mac. Nothing is sent to make them.

## Philips Hue

Tunn talks to your Hue Bridge directly over your local network, never through the internet. It looks for a bridge only when you click **Find My Bridge**. The bridge receives colors and brightness, and the app name "Tunn". It does not receive song details.

The bridge's keys are kept in the macOS Keychain. Tunn remembers the bridge's certificate when you connect, and refuses to talk to a different device that answers at the same address. **Forget Bridge** deletes the keys from your Mac. To remove the app from the bridge too, use the Philips Hue app.

## Lock screen

With **Lyrics on the lock screen** on, Tunn asks macOS how long ago a key was last pressed, so it can step aside for your password. It cannot see which key, and its lock screen windows never receive the keyboard.

Cutting the person out of an album cover happens on your Mac.

## On your Mac

Preferences and cached lyrics stay on your Mac. Lyrics are in `~/Library/Caches/Tunn`.
