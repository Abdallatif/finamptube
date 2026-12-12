# Contributing to FinampTube

Open pull requests against [`redesign`](https://github.com/Abdallatif/finamptube/tree/redesign). Include the platforms you tested and screenshots for visible changes. Use fictional music or remove account and server details from captures.

## Local setup

Install the Flutter SDK pinned in [`.flutter-version`](.flutter-version) and the toolchain for your target platform. Run these commands from a terminal with Flutter on your path.

```sh
git clone --branch redesign https://github.com/Abdallatif/finamptube.git
cd finamptube
flutter doctor -v
flutter pub get --enforce-lockfile
flutter gen-l10n
flutter devices
flutter run
```

Use `flutter run -d DEVICE_ID` to select a specific device. Sign in to a Jellyfin server with a music library to test streaming. The unit tests and screenshot tools work without an account.

## Project layout

The Dart package keeps the name `finamp` for compatibility with existing imports. [App identity](lib/utils/app_identity.dart) defines the public name, package ID and link scheme. Native runners also declare their own app identifiers.

- [Home](lib/components/HomeScreen/song_feed.dart) displays the feed from [song recommendations](lib/services/song_recommendations.dart).
- [Song cards](lib/components/song_card.dart) share play, queue and artist actions across screens.
- [Now Playing](lib/components/PlayerScreen/remix_stage.dart) coordinates the visualizer, lyrics and playback controls.
- [Search](lib/services/song_search.dart) uses [local matching](lib/services/song_search_matching.dart) for Arabic, Latin and Arabizi queries.
- [Playback reporting](lib/services/playback_history_service.dart) sends playback events and queue updates for Jellyfin’s Play On feature.

When changing transcoding, use the same item ID and `PlaySessionId` for the stream and its playback reports. Jellyfin needs both to associate the dashboard status with the stream.

## Settings, translations and generated code

Add settings to [the models](lib/models/finamp_models.dart) with defaults for existing installations. Give new Hive fields and types unique IDs and preserve existing IDs. Check adapter registration in `setupHive` in [main.dart](lib/main.dart) and test upgrades with saved settings and queues.

Add endpoints in [the Jellyfin API](lib/services/jellyfin_api.dart) and expose them through [JellyfinApiHelper](lib/services/jellyfin_api_helper.dart). Add new English messages and descriptions to [app_en.arb](lib/l10n/app_en.arb). Check [Arabic](lib/l10n/app_ar.arb) layouts with both Arabic and Latin song titles.

Regenerate the affected files after changing annotated models, API methods, providers or translations.

```sh
flutter gen-l10n
dart run build_runner build --delete-conflicting-outputs
dart format lib/l10n/
dart format lib/
```

[Playlist downloads](lib/services/playlist_downloads.dart) use the existing All Playlists collection to track which songs to keep. Its presence controls the switch in Settings. Automatic downloads use the chosen location or fall back to internal storage. They save originals unless the user selects automatic transcoding.

## Tests and continuous integration

Run the following checks from the project root.

```sh
flutter test --no-pub
flutter analyze --no-pub lib test integration_test tools/screenshots assets/icon/generate_icons.dart
dart format --output=none --set-exit-if-changed lib/
```

[Tests](.github/workflows/pr-healthchecks.yml) also verify generated files and splash screens. [Build](.github/workflows/build.yml) compiles Android, iOS, macOS, Linux and Windows on pushes to `redesign` and pull requests. Both workflows accept manual runs in GitHub Actions.

The [device tests](integration_test/test_cases.dart) use a public Jellyfin demo server and require network access. Run `flutter test integration_test/test_cases.dart -d DEVICE_ID` locally or enable `integration_tests` in a manual Build run. The demo catalog and server availability can change.

## Android

Use `flutter build apk --debug` for a local APK. Debug and profile builds add `.debug` and `.profile` to `com.abdallatif.finamptube`. Android requires the same signing key for updates, and separate CI runs may use different debug keys.

For release builds, configure `storeFile`, `storePassword`, `keyAlias` and `keyPassword` in your local `android/key.properties`. Keep credentials and keystores out of Git. See [the Gradle configuration](android/app/build.gradle) for optional debug signing settings.

Android build 205 introduces the fork’s [store metadata](fastlane/metadata/android/en-US). Earlier changelogs describe upstream Finamp releases. GitHub Actions uploads development artifacts without publishing to any store.

## Apple platforms

Install Xcode and CocoaPods, then open `ios/Runner.xcworkspace` or `macos/Runner.xcworkspace`. Choose your signing team and a bundle identifier you control for distribution. CarPlay on a physical device requires a provisioned CarPlay audio entitlement.

Run `flutter build ios --simulator` for a simulator build. In the iOS simulator, choose **I/O → External Displays → CarPlay** to test the car interface. The iOS workflow checks compilation with `--no-codesign`.

For a local macOS development build, run these commands from the repository root on macOS 13 or later.

```sh
flutter config --no-enable-macos-arm64-only
flutter build macos --release
bash macos/package.sh
```

Open `build/macos/Build/Products/Release/FinampTube.dmg`. The [packaging script](macos/package.sh) signs a copy of the app with an ad hoc signature. This copy allows bundled libraries without an Apple team ID to load. The original app and its release entitlements stay unchanged.

[The macOS workflow](.github/workflows/macos.yml) also runs independently from the Actions tab. If one runner pool is busy, select another Mac runner when starting a manual run. The workflow checks both architectures, verifies the signature and launches the app before packaging it. Use `shasum -a 256 -c FinampTube.dmg.sha256` in the extracted artifact directory to verify the disk image.

## Windows

Install Visual Studio with Desktop development with C++ and the Rust toolchain. Run `flutter build windows --release` and keep the DLLs and data folder beside `FinampTube.exe`.

Use the portable ZIP for testing. The separate MSIX artifact needs signing before distribution. Its publisher must match your signing certificate.

## Linux

Install the Flutter Linux toolchain, GTK 3 and mpv development headers. On Debian or Ubuntu, include `build-essential clang cmake ninja-build pkg-config libgtk-3-dev libmpv-dev`. Build with `flutter build linux --release`.

On NixOS, enter `nix develop` before building. If the loader cannot find bundled libraries on x64, run `(cd build/linux/x64/release/bundle/lib && ../finamptube)`.

For packaging, copy the [icons](assets/icon/linux) and [AppStream metadata](assets/com.abdallatif.finamptube.metainfo.xml) into the appropriate system directories. Generate the desktop file with the directory containing the binary.

```sh
m4 -D__INSTALL_PATH__=/opt/finamptube assets/finamptube.desktop.m4 > com.abdallatif.finamptube.desktop
```

With system accent colors enabled, refresh the palette over D-Bus.

```sh
gdbus call --session --dest com.abdallatif.FinampTubeSettings \
  --object-path /com/abdallatif/FinampTube --method com.abdallatif.FinampTube.updateAccentColor
```

With system colors disabled, change the method to `com.abdallatif.FinampTube.setAccentColor` and pass `'#c4adff'` or `'default'`.

## Desktop integrations

To enable Discord Rich Presence in a desktop build, pass `--dart-define=DISCORD_APPLICATION_ID=YOUR_ID` to Flutter. Standard builds omit the Discord application ID.

Define keyboard actions under [Shortcuts](lib/components/Shortcuts). Check that typing in a search field leaves text editing shortcuts available.

## Screenshots and artwork

The [gallery](docs/screenshots.md) uses real Flutter widgets with a fixed playback position and fictional library data. [The capture script](tools/screenshots/gallery.dart) loads original demo lyrics and [AI-generated artwork](tools/screenshots/art.webp). The app ships without this sample library.

Set `FLUTTER_ROOT` to your SDK directory. On macOS the script uses Geeza Pro by default. On other systems set `ARABIC_FONT` to the path of an Arabic font file, such as Noto Sans Arabic.

```sh
export FLUTTER_ROOT=/path/to/flutter
export PATH="$FLUTTER_ROOT/bin:$PATH"
flutter test --no-pub tools/screenshots/gallery.dart
flutter test --no-pub tools/screenshots/posters.dart
```

The first command after setup captures ten phone views and two desktop views at double resolution. [The poster script](tools/screenshots/posters.dart) uses those PNGs for the README and Android listing. Review both sets of images and commit them with any fixture changes.

The [vector logo](images/finamp_cropped.svg) supplies the app icons. Install `rsvg-convert` from librsvg and run both generators after changing the logo.

```sh
dart assets/icon/generate_icons.dart
dart run flutter_native_splash:create --path=flutter_native_splash.yaml
```
