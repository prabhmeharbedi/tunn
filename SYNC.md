# Tunn sync analysis

## What caused the symptoms

The app combines several independent timelines. Spotify reports where playback is in one recording. A lyric file may describe a different recording. A clock correction can fix constant latency. It cannot remove a different verse or a mid-song cut.

| Symptom | Cause found in the previous app | Change |
| --- | --- | --- |
| A translation replaces the sung words | A bilingual file repeated each timestamp. The second line displaced the first. | Keep the first nonempty line per timestamp before calculating line end times. This assumes the original comes first. |
| Words light up at the wrong speed | The renderer divided a line by word length. Plain text was spread evenly across a song. | Read individual word cues from LRCLIB Lyricsfile or enhanced LRC. For line-only data, keep the line’s real start and end and estimate word highlights inside it. Skip untimed results. |
| Lines start early or jump by seconds | An unconditional 240 ms lead, candidates up to 75 seconds away, a shift derived from the shortest candidate, and video intros applied to lyrics. | Use the recording clock directly. Prefer the same version, artist and title within two seconds. Fall back to the nearest compatible timed recording automatically. |
| Words linger through breaks | Blank timestamps were dropped and line end times ignored. | Keep blank cues as boundaries and stop highlighting at the end. Without an explicit end, ordinary LRC uses the next timestamp or at most ten seconds. |
| A bad match persists on replay | Version 6 saved shifted and synthetic timestamps. | Leave old files intact, use a new cache key including recording metadata, store the provider record, and provide Refresh. |
| Correction disappears after a skip | The offset reset on track change. | Store corrections for the recording. |

An aggregate check of the 140 previous cache entries found 119 with blank timed cues, 16 with a timestamp more than a second beyond the duration in the filename, and three with uniformly spaced cues starting at four seconds. None contained enhanced LRC word tags. These counts describe the old cache, not what the provider offers today. They overlap and do not prove that every such file was wrong.

## Timing and alternatives

The app keeps local desktop automation. It reads position last, timestamps the response with monotonic time, limits outstanding polls to one, and interpolates between samples. It polls once per second and also refreshes as soon as Spotify or Music announces a playback change. A seek that sends no announcement may take up to a second to appear. Normal small errors are blended. Pauses, track changes and jumps of at least 200 ms reset the estimate. This measures player position, not the instant sound reaches headphones.

[Spotify playback state](https://developer.spotify.com/documentation/web-api/reference/get-information-about-the-users-current-playback) exposes progress, but switching to network polling would add authorization and latency without identifying recording edits. [Spotify’s developer policy](https://developer.spotify.com/policy) restricts combining sound recordings with visual media in apps on its platform. Tunn does not use Spotify's API, but local automation does not establish rights. Review the policy before you add an integration.

[LRCLIB](https://lrclib.net/docs) documents a two-second duration tolerance. Its [Lyricsfile format](https://lrclib.net/lyricsfile) can provide individual word start times. A real response for Coldplay’s “Yellow” supplied a 267-second recording and word timing.

## Verification

The Swift tests exercise clock jitter, transport changes, lyric gaps, offsets, word decoding and fallback, recording selection and saved corrections. One optional check decodes a real LRCLIB response saved as `.build/sample.json`, and is skipped when the file is absent.

An optional live lookup check runs when `.build/live-check` exists. It queries LRCLIB for two public tracks and a deliberately mismatched duration, storing results in a test cache. It checks line availability and automatic use of the closest timed edition. A provider error should be reported separately from a catalog miss.

For a listening check, start with speakers, audio effects off, and zero offsets. Compare the first vocal, a chorus and the last vocal, then pause, seek backward and resume. Check that adjustments return after changing songs. Repeat with headphones to isolate output latency. A difference that grows or changes after a cut calls for checking the recording version before adjusting offsets.
