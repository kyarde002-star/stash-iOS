# Stash for iOS

A native SwiftUI port of [Stash](https://github.com/rawnaldclark/Stash). It mirrors your Spotify and YouTube Music libraries on your iPhone, then lets you stream or download them. Requires iOS 17 or later.

## Build it

You need a Mac with Xcode 15 or later.

```bash
brew install xcodegen
cd StashiOS
xcodegen            # creates Stash.xcodeproj from project.yml
open Stash.xcodeproj
```

In Xcode, open **Signing & Capabilities** and pick your team. A free Apple ID works, but apps installed with a free ID expire after 7 days. Then run the app on your phone.

**No XcodeGen?** In Xcode, create a new iOS App called Stash (SwiftUI interface, SwiftData storage), delete the generated Swift files, and drag the `Stash/` folder into the project. Then, under Signing & Capabilities, add **Background Modes** and turn on **Audio** and **Background fetch**.

This app won't pass App Store review because it relies on unofficial logins. To install it, build it straight from Xcode or sideload it, for example with AltStore or SideStore.

## What's in it

| Area | Files | Ported from |
|---|---|---|
| Spotify sign-in (`sp_dc` cookie, TOTP token, client token, hash rescrape) | `Spotify/SpotifyAuth.swift` | `core/auth/spotify/*` |
| Spotify library (playlists and folders, Liked Songs, mixes, search, like button) | `Spotify/SpotifyClient.swift` | `data/spotify/SpotifyApiClient.kt` + parsers |
| YouTube Music sign-in (cookie + SAPISIDHASH) and InnerTube clients | `YouTube/InnerTube.swift` | `InnerTubeClient.kt`, `YouTubeCookieHelper.kt` |
| YouTube Music library (Liked Music, playlists, home mixes, continuations, search) | `YouTube/YTMusicClient.swift` | `YTMusicApiClient.kt` |
| Lossless from **your own** Qobuz account | `Qobuz/QobuzClient.swift` | `lossless/qbdlx/*` (direct account only) |
| Choosing the playback source, AVPlayer engine, background audio, lock screen | `Playback/*` | `core/media` |
| Offline downloads (FLAC from Qobuz, otherwise AAC from YouTube) | `Downloads/DownloadManager.swift` | `data/download` |
| Library sync | `Sync/SyncEngine.swift` | Sync workers |
| Synced lyrics (LRCLIB) | `Lyrics/Lyrics.swift` | `data/lyrics` (LRCLIB + LRC parser) |
| Screens: Home, Library, Playlist, Search, Sync, Now Playing (lyrics, queue), Settings | `UI/*` | `feature/*` |

Your logins are stored in the iOS Keychain and are only ever sent to the service they belong to. Your library is stored on the device with SwiftData.

## Where audio comes from

1. **The downloaded file**, if the song is saved on your phone.
2. **Your Qobuz account (FLAC)**, if you've connected one and the quality setting is Lossless.
3. **YouTube Music (AAC)**: songs from Spotify are matched to YouTube Music by a songs-only search.

The project's shared Tidal relay and the JioSaavn fallback were not ported. Both give people lossless or paid audio without a subscription of their own. Without a Qobuz account, everything plays and downloads as AAC from YouTube Music.

## Differences from Android

- **No yt-dlp.** The Android app runs yt-dlp (Python), which can't run on iOS. The iOS app asks YouTube's own iOS, VR and visionOS app clients for audio directly. It uses AAC in MP4 when it can and falls back to HLS. Opus/WebM is skipped because AVPlayer can't play it. Each stream URL is tested at its end before use, because a restricted URL plays about 1 MB and then fails. If YouTube changes its rules, this is the first thing that will break. The client versions are kept in `InnerTubeVariant`.
- **Downloads only run while the app is open** (plus a short grace period in the background). iOS doesn't allow anything like Android's WorkManager. The progress is saved, so tapping Sync again picks up where it stopped.
- **Auto-sync** runs when you open the app, at most once every 6 hours, rather than on a schedule.
- **Sign-in** happens in an in-app web view that uses a fresh, private browser session each time. If Google refuses to sign you in there, use **Paste cookie** (Settings › Accounts), the same fallback the Android README describes.

## 0.9.6: Edit your Spotify playlists

Add to playlist now also lists your Spotify playlists (ones you own or can edit; Spotify's own
mixes can't be). Adding or removing a song saves the change on Spotify, so every Stash app (and
Spotify itself) has it at its next sync, and Stash shows it at once. A song from YouTube Music is
matched to its Spotify copy first (title, artist and length) and keeps playing the same YouTube
version; if there's no confident match, Stash says so instead of adding the wrong song. Changes
go through Spotify's Web API with your existing Spotify sign-in, falling back to the web
player's own requests if Spotify turns that away. Same in Stash for Windows 0.9.6.

## 0.9.5.2: Finding special versions

"Find a better match" can now find re-recordings and special editions that share the original's
song name and differ only by album (Stray Kids' SKZ2020, Japanese editions, OT8 versions): words
beyond the song's name in your search ("skz2020") also look up albums, and their song with the
same name is listed first. Every version shows its album. Search rows that say "67M plays" where
the album used to be no longer store the play count as the album. In Stash for Windows, Enter in
the match search now searches instead of closing the box.

## 0.9.5.1: Search suggestions

While you type in Search, a list like Spotify's: ways to finish the search (from YouTube Music's
own suggestions, `music/get_search_suggestions`; ↖ fills one into the box without searching),
matching songs in your library, then YouTube Music's top songs and artists. Tap Search or a
suggestion for the full results. With the box empty it shows your recent searches (× removes one).
Stash for Windows 0.9.5.1 has the same as a drop-down under the search box, with ↑/↓ and Enter.

## 0.9.5: Mix

**Mix** on a playlist (the Mix button next to Play All / Shuffle): pick the transition for each
pair of songs (Auto, Fade, Rise, Blend, Cut) and how long it lasts. Playing the playlist in
order then runs them; shuffle plays normally. Fade is an equal-power crossfade; Blend keeps both
songs at full volume and swaps the basslines halfway; Rise filters the outgoing song away
(low-pass sweep) and hands the bass over at the end; Cut switches halfway. Auto starts when the
song winds down, as AutoMix does. The filter and bass moves run in the effects tap
(`Playback/MixTransitions.swift`), so songs without one (HLS) get the volume moves only.

Stash for Windows 0.9.5 has the full version: tempo, beat grid and key (Camelot) for every song,
lengths in bars, beat-matching, Volume / EQ / Effects controls and a waveform editor. The iPhone
version leaves out tempo, key and beat-matching, which would need the player rebuilt on
AVAudioEngine.

## 0.9.4: AutoMix

**AutoMix** (Settings › Playback) listens to each song as it plays (in the effects tap) and, in
the last 30 seconds, notices when it winds down: a fade-out or a quiet ending, 6 dB under the
song's usual level for over a second. The next song starts there and the two blend, for up to the
Crossfade length (8 s with Crossfade off). A loud, sudden ending gets a short 3 s blend instead,
so it isn't cut off. Songs from the same album played in order (shuffle off) stay gapless. HLS
streams, which have no tap, get the plain crossfade. Crossfade and AutoMix now use equal-power
curves, so there's no dip in loudness halfway. No beat-matching. Same in Stash for Windows 0.9.4.

## 0.9.3: Fewer "not a bot" errors

YouTube now asks the iPhone and Quest clients to prove they aren't bots ("Sign in to confirm you're
not a bot"). Songs now come from the visionOS client first, which still plays without that, with
current settings (matching yt-dlp 2026.12.12), and the YouTube Studio client for "made for kids"
songs; iPhone and Quest are a last try. When YouTube holds a new link back for the length of a
pre-roll ad, Stash waits that long, so a song can take a few extra seconds to start. Same fix in
Stash for Windows 0.9.3.

## 0.9.2: Live Wire

A fifth look, **Live Wire**: black with a molten glow rising from the bottom, twisted barbed wire with a
faint orange underglow, and embers; molten-orange highlights and titles, capital tab labels, and the
playing song as a solid orange bar. The wire is a picture (`Resources/LiveWire.png`, made from the
wire drawn on the design canvas), so it matches the Windows app. Like the other looks it doesn't move.

## 0.9.1: Looks

Settings › Appearance › Look: **Classic** (default), **Deep Water**, **Lineup** or **Mixtape**.
The three new looks are always dark and keep one fixed colour for buttons, the playing song and the
line being sung; album covers show as they are. Nothing in them moves, so no battery cost.

- **Deep Water:** near-black navy, light falling from the top, a few bubble rings, cyan.
- **Lineup:** black and hot pink with a lineup height chart behind every screen (the lines stop at the
  last height mark); titles in tall raised capitals and tab labels in the same font; the playing song
  is a solid pink bar.
- **Mixtape:** a city at night: grain, an olive glow from below, yellow street lamps, a heart-rate line
  along the bottom; mustard highlights, gold titles; the playing song is a solid yellow bar.
- Code: `UI/Looks.swift` (looks, colours, backdrops, title/label styles), `UI/DeepWater.swift`.
  Font: Big Shoulders Display (SIL Open Font License), `Resources/Fonts`, registered in `UIAppFonts`.
- The first 0.9.1 build's Deep Water switch carries over.

## 0.9: Heavy Rotation

- **Heavy Rotation**, a third state of the shuffle button in Now Playing (off → shuffle → Heavy Rotation,
  orange with a flame), and a flame button on playlist pages: a shuffle where the songs you've played
  most come up more often. Every song still plays once; play counts weight a random order
  (Efraimidis–Spirakis), so a song played 40 times nearly always lands near the top and unplayed songs
  are still mixed in. The other Shuffle buttons stay a plain shuffle.
- Matches Stash for Windows 0.9.0 (which also gets Heavy Rotation, plus a ··· menu for the playing song
  with the same options as this Now Playing menu).

## 0.8.1: Wrong lyrics?

- A flag button beside Translate / Romanize (and **Wrong lyrics…** in the Now Playing ··· menu) lists
  LRCLIB's other lyrics for the song, closest length first, with a search box for other words.
  Pick one, or **No lyrics for this song**; the pick is kept per song (Application Support /
  lyrics-picks.json) until **Back to automatic**. "Re-check library for synced lyrics" leaves picks alone.
- "No lyrics" now has a **Find lyrics** button.
- Picks travel in backups as `lyricsPicks`, the same as Stash for Windows.
- Wrong songs were already covered: the flag by the title, "This song is wrong…" and Find a better match.

## 0.8

Version number only, to match Stash for Windows 0.8.0.

## 0.7

Stash for Windows gets album and artist pages and album/artist search (the iPhone app
already had them; its 0.7.0 only matches the version number).

## New in 0.6: lyrics translation and full-screen lyrics

(0.6.1: translations people wrote on Genius come first. 0.6.2: songs in mixed languages get
translated properly instead of "Already in your language".)

Above the lyrics: **Translate** shows a translation under each line (into your phone's
language, or the one chosen in Settings › Playback), and **Romanize** shows Japanese, Korean,
Chinese and other scripts in Latin letters. Translations people wrote on Genius come first
(when Genius has the song); Google Translate fills in the rest. The ⤢ button opens the lyrics full screen, big,
over the cover, with the screen kept on. Only the song's name and lyric lines are sent.
Stash for Windows 0.6 has the same (F for full screen).

## Versions

Stash for iPhone and Stash for Windows share version numbers from 0.5.0 on: the same number
means they were released together and work with each other.

## New in 0.4: Stash Remote

Control what's playing on your phone from a browser, like Spotify Connect. Turn it on in
Settings › Remote control, then open the link it shows on a computer on the same Wi-Fi.
The page shows the song, cover and progress, and lets you play/pause, skip, seek, shuffle,
repeat, like, manage Up next, play your playlists, and search YouTube Music and play the
results on the phone. Space bar plays/pauses; Shift + arrow keys skip.

The phone serves the page itself, so no account or outside server is involved. Every control
request needs the pairing code (included in the link). The remote works while Stash is open
or playing.

## New in 0.3.1: battery

- The playing time now updates only the slider, the times, the lyrics and the mini player's progress line, not every screen four times a second, and it stops updating entirely while Stash is in the background.
- The equalizer and loudness levelling run on the iPhone's vector hardware (Accelerate) and do nothing at all when there's nothing to change.
- Songs are buffered up to 4 minutes ahead, so the radio fetches in one burst and sleeps instead of waking every few seconds (Data saver keeps it short).
- The soft glow behind Now Playing is drawn with gradients instead of a live blur.
- Playback › Battery: in iOS Low Power Mode, backgrounds and the Home banner hold still and Stash looks one song ahead, not two.

## New in 0.3

- **No more silence at the end of songs.** iOS misread some YouTube files as twice their length; playback now stops at the real end and the time shows correctly.
- **Faster starts.** Playback begins as soon as the stream is found, Qobuz and YouTube are searched at the same time, and the next two songs are found ahead of time.
- **Live lyrics line** under the controls (or "View lyrics ♪"), and tapping "Up next" opens the queue.
- **Wrong or missing songs:** if a song can't be found, Stash tries more versions (songs, videos, then all of YouTube) and keeps similar spellings like "Japanese ver." apart. "Find a better match" lets you preview other versions and pick one. You can also flag a song, delete its download, or block it. Songs to review show up on the Sync tab and in Library health.
- **Settings rebuilt to match Android:** search, Support Stash, and pages for Playback, Audio & Quality, Accounts & Sync, Library & Storage, Appearance, and About & Help.
- **Library & Storage:** Qobuz discovery toggle, listening history (pause or clear), storage use, folder structure (Files › On My iPhone › Stash), clear cache, and **backup export and import, including the .zip from Stash for Android**.
- **Appearance:** pure black, album colours or neutral, UI scale, ambient motion, title alignment and button, full art zoom/pan/blend, and which tab Stash opens on.
- Settings no longer hide behind the player bar.

## New in 0.2

- Android's look: pure black, accent colour from the playing song's cover, pill tab bar, floating mini player, STASH wordmark.
- Home: your playlists, genre chips, New Releases, Qobuz Playlists, Top Albums (Qobuz's public catalogue), FLAC badges, announcement banner.
- Library: Songs / Liked / Playlists / Artists / Albums, streaming-or-downloaded icon on every song, your own playlists.
- Playlist pages with cover hero, search, share and custom covers; album pages with Play / Queue / Save.
- Search: songs, artists, albums, plus YouTube Music's Moods & moments and Genres.
- Sync: per-service picker (playlists, saved albums, mixes, liked), live progress, downloads queue, history and blocked songs.
- Player: Card or Full-bleed cover, quality line, Up next, lyrics view, queue editing, sleep timer.
- Start a radio (Stash or YouTube Music engine, Close / Mixed / Far out) and autoplay radio.
- Equalizer (5 bands, presets, bass boost, pre-amp) and loudness normalisation, crossfade, resume on headphones, Online/Offline mode.
- Lyrics from LRCLIB, SimpMusic and YouTube Music.
- Audio & Quality: Hi-Res/CD per network, data saver, FLAC quality, upgrade to FLAC after sync, tags from Apple's catalogue.

## Not ported yet

- Signing in with a Stash account (encrypted sync with Android and web) is planned for the next update.

These are left for later versions: Chromecast; Listen Together; Last.fm and ListenBrainz scrobbling; Discord status; Daily Discover and Stash Mixes; the Last.fm radio engines; Wrapped-style stats; Dropbox, OneDrive and Google Drive libraries; SoundCloud; community and sharing features; word-by-word lyrics; and translations.

## Status

Builds with Codemagic (see codemagic.yaml) and installs with Sideloadly. Each version is written without Xcode, so if a build stops on a compiler error, send the build.log.

The code is licensed GPL-3.0, the same as Stash.
