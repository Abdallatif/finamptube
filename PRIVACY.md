# FinampTube privacy

FinampTube connects to the Jellyfin server you choose. Your server administrator controls how that server handles account information, listening history and any installed plugins.

## What stays on your device

The app keeps connection and sign-in details, preferences, artwork caches, queues and logs on your device. It stores downloaded music in your chosen download location. Files in shared locations may also be visible to other apps.

FinampTube downloads songs from your accessible Jellyfin playlists by default. You can turn this off in **Settings → Downloads**. The download setting applies to the device and persists across sign-ins.

Home and Tracks search build a temporary index of song titles and artist credits. FinampTube compares Arabic, English and Arabizi spellings locally. In offline mode it searches downloaded tracks.

## What leaves your device

Your settings and the features you use determine what FinampTube shares.

- **Jellyfin** receives sign-in and library requests for music, artwork, lyrics, playlists and metadata, including search terms in some library views.
- **Playback reporting** can send track IDs, playback position, queue information and listening events to Jellyfin.
- **Local discovery** uses network broadcasts to find servers and can advertise your server when you enable sharing.
- **Discord Rich Presence** can share listening activity and artwork URLs when enabled in desktop builds configured with a Discord application ID.
- **Diagnostics** stay on your device unless you export or share them.

Review **Settings → Playback Reporting & Play On** for reporting options. Check logs and screenshots for server addresses, account names and private library information before sharing.

The recommendation and spelling features use your library data without a separate recommendation or translation service. The sample library in the [screenshots](docs/screenshots.md) is fictional.
