<p align="center">
  <a href="docs/screenshots.md"><img src="images/finamptube.png" width="1024" alt="FinampTube — the Home feed and lyrics player on two phones"></a>
</p>

<p align="center">
  <a href="https://github.com/Abdallatif/finamptube/actions/workflows/build.yml"><img src="https://github.com/Abdallatif/finamptube/actions/workflows/build.yml/badge.svg?branch=redesign" alt="Build"></a>
  <a href="https://github.com/Abdallatif/finamptube/actions/workflows/pr-healthchecks.yml"><img src="https://github.com/Abdallatif/finamptube/actions/workflows/pr-healthchecks.yml/badge.svg?branch=redesign" alt="Test"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MPL--2.0-c4adff" alt="Mozilla Public License 2.0"></a>
</p>

# FinampTube

**FinampTube is a music player for your [Jellyfin](https://jellyfin.org/) library.** Pick a cover, follow the lyrics, and line up the next song without losing your queue. The design borrows the browsing and watch-page experience of regular YouTube.

You need a Jellyfin server with music and a user account. FinampTube plays your own files and includes no music or YouTube streams.

[Website](https://abdallatif.github.io/finamptube/) · [Get a build](#get-a-build) · [See all 12 screenshots](docs/screenshots.md) · [What changed from Finamp](#what-changed-from-finamp) · [Build from source](CONTRIBUTING.md)

## Find a song and keep the queue

<a href="docs/screenshots.md"><img src="images/listening.png" width="1020" alt="An Arabizi search for 7abibi finds Arabic songs, followed by the draggable queue and timed lyrics"></a>

Try typing `7abibi` to find **حبيبي**, or **نور العين** to find *Nour El Ain*. You can combine a title and artist in one search. On desktop, press **Ctrl K** or **⌘ K** to focus search.

Tap a cover to play immediately. Use **Play next** to put a song first in line. If the queue is empty, either action starts playback.

Open **Queue** to drag songs into order. The **Next Up** preview shows what will play. **Suggested songs** stay out of the queue until you choose one.

## Listen offline

Tap the **download arrow** at the top of Now Playing to save a song. A check mark means it’s ready to play offline.

Use the **circled check** beside Refresh on Home or Suggested songs to turn on **Downloaded songs only**. This filters both places and remembers your choice across all four mixes. Online search still covers your library, and your queue stays in place.

**Settings → Downloads → Automatically download playlists** starts enabled. FinampTube saves the songs in every playlist your Jellyfin account can access, across libraries. A large collection can take significant space. Mobile downloads require Wi-Fi by default.

Playlist edits sync automatically, and **Downloads → Sync** checks for changes made elsewhere. Turning the switch off asks before removing local copies. Songs you saved separately or still need for another download stay on the device.

[See the offline settings](docs/screenshots.md#offline-listening)

## What changed from Finamp

FinampTube is an independent fork of [Finamp](https://github.com/finamp-app/finamp), based on [this upstream revision](https://github.com/finamp-app/finamp/commit/c5038f6d66ac679bf84bec8df13b3a78de660fc7).

- **Home** puts songs first with wide artwork, durations, artist portraits and direct playback controls.
- **Recommendations** in **Settings → Home Screen** remember your choice of For you, Most Played, From playlists or Random.
- **Now Playing** pairs animated cover art with timed lyrics, full screen, artist and album links, and a separate list of related songs.
- **Offline listening** adds automatic playlist downloads, a download button in Now Playing and a shared downloads filter for recommendations.
- **Queue controls** on each song card preserve upcoming tracks, including in shuffle mode.
- **Search** matches Arabic, English and Arabizi across titles and artist credits, including downloaded songs in offline mode.
- **Navigation** uses a dark theme, mobile tabs and a desktop sidebar, with custom sections and shortcuts under **Library**.
- **App identity** includes a new icon, separate platform identifiers, `finamptube://` links and independent GitHub builds.

The fork keeps Finamp’s offline downloads, gapless playback, ReplayGain, transcoding, playlists and Jellyfin playback reporting. Thanks to [Finamp’s contributors](https://github.com/finamp-app/finamp/graphs/contributors) for building the foundation.

## On desktop

<a href="images/screenshots/desktop-player.png"><img src="images/screenshots/desktop-player.png" width="1360" alt="Desktop player with the current lyric, playback controls, Next Up and related songs"></a>

**For you** rotates through favorites, frequently played songs, playlists and random picks. **From playlists** takes turns picking songs from sampled playlists. Refresh Home for another selection.

**Suggested songs** gives priority to playlist neighbors and songs you’ve played after this track during the current session. FinampTube also considers artists, genres, tags and Jellyfin’s Instant Mix. Songs you just heard move down the list.

The visualizer follows playback time and lyric cues. Untimed lyrics advance in pairs, and instrumental tracks keep the artwork centered.

[Browse the desktop feed](images/screenshots/desktop-home.png) · [View Tracks, Playlists, Settings and more](docs/screenshots.md)

## Get a build

Open [Build on GitHub Actions](https://github.com/Abdallatif/finamptube/actions/workflows/build.yml), sign in to GitHub, and choose a successful run on `redesign`. Download the artifact for your device and extract the archive.

- **Android** — Use the debug APK in `finamptube-android-debug`.
- **Windows** — Extract `finamptube-windows-x64` and run `FinampTube.exe` alongside the bundled files.
- **Linux** — Choose `finamptube-linux-x64` or `finamptube-linux-arm64`, extract the enclosed tarball and run `bundle/finamptube`.
- **macOS** — Download `finamptube-macos-universal`, open `FinampTube.dmg` and drag FinampTube to Applications.
- **iOS** — [Build locally with Flutter and Xcode](CONTRIBUTING.md#apple-platforms).

The [macOS build](https://github.com/Abdallatif/finamptube/actions/workflows/macos.yml) supports Apple silicon and Intel on macOS 13 or later. It uses an ad hoc signature and has no Apple notarization, so macOS may block the first launch.

These are development builds. Store listings for Finamp distribute the upstream app. FinampTube installs separately, so sign in to Jellyfin again and choose which music to download.

## Project

[Contributing and local setup](CONTRIBUTING.md) · [Privacy](PRIVACY.md) · [MPL 2.0 license](LICENSE) · [Screenshot sources](tools/screenshots)

The screenshots use fictional songs, original demo lyrics and generated cover art. Your library supplies the artwork and lyrics when you play music.
