// Run explicitly using flutter test tools/screenshots/gallery.dart.
// These are real screens backed by fictional metadata and offline artwork.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:finamp/color_schemes.g.dart';
import 'package:finamp/components/HomeScreen/finamp_music_screen_header.dart';
import 'package:finamp/components/PlayerScreen/queue_button.dart';
import 'package:finamp/hive_registrar.g.dart';
import 'package:finamp/l10n/app_localizations.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/models/locale_adapter.dart';
import 'package:finamp/models/theme_mode_adapter.dart';
import 'package:finamp/screens/downloads_settings_screen.dart';
import 'package:finamp/screens/home_screen_settings_screen.dart';
import 'package:finamp/screens/music_screen.dart';
import 'package:finamp/screens/player_screen.dart';
import 'package:finamp/screens/settings_screen.dart';
import 'package:finamp/services/album_image_provider.dart';
import 'package:finamp/services/audio_service_helper.dart';
import 'package:finamp/services/current_album_image_provider.dart' show currentAlbumImageProvider;
import 'package:finamp/services/current_track_metadata_provider.dart';
import 'package:finamp/services/downloads_service.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:finamp/services/finamp_user_helper.dart';
import 'package:finamp/services/item_by_id_provider.dart';
import 'package:finamp/services/jellyfin_api_helper.dart';
import 'package:finamp/services/music_player_background_task.dart';
import 'package:finamp/services/queue_service.dart';
import 'package:finamp/services/radio_service_helper.dart';
import 'package:finamp/services/song_recommendations.dart';
import 'package:finamp/services/song_search.dart';
import 'package:finamp/services/song_search_matching.dart';
import 'package:finamp/services/theme_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:hive_ce_flutter/adapters.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../test/player_output_access_test.dart' as fixture;

const _songs = [
  ('After the Violet Hour', 'Lina Vale', 212),
  ('Highway 17', 'Pacific Radio', 185),
  ('Weightless', 'Indigo Tides', 247),
  ('Shadow on the Dunes', 'Yazan Karim', 229),
  ('حبيبي يا ليل', 'يزن كريم', 223),
  ('Wildflowers', 'Lina Vale', 176),
  ('Moonwake', 'Indigo Tides', 248),
  ('حبيبي', 'نور سليم', 189),
  ('The Last Side', 'Pacific Radio', 253),
];

final _library = [
  for (final (i, (title, artist, seconds)) in _songs.indexed)
    BaseItemDto(
      id: BaseItemId('song-$i'),
      type: 'Audio',
      name: title,
      runTimeTicks: seconds * 10000000,
      imageTags: {'Primary': 'cover'},
      album: i == 0 ? 'City of Echoes' : title,
      albumId: BaseItemId('album-$i'),
      artists: [artist],
      artistItems: [
        NameIdPair(id: BaseItemId('artist-${[0, 8, 2, 4, 4, 0, 2, 7, 8][i]}'), name: artist),
      ],
      userData: UserItemDataDto(playbackPositionTicks: 0, playCount: 4, isFavorite: i == 0, played: true),
    ),
];

FinampQueueItem _entry(BaseItemDto song, {bool next = false}) => FinampQueueItem(
  item: MediaItem(
    id: song.id.raw,
    title: song.name!,
    artist: song.artists!.first,
    album: song.album,
    duration: song.runTimeTicksDuration(),
    extras: {'itemJson': song.toJson()},
  ),
  source: QueueItemSource.fromBaseItem(song, type: next ? QueueItemSourceType.nextUp : null),
  type: next ? QueueItemQueueType.nextUp : QueueItemQueueType.queue,
);

class _Metadata extends fixture.FixtureMetadata {
  @override
  BaseItemDto get item => _library.first;

  @override
  LyricDto get lyrics => LyricDto(
    lyrics: [
      for (final (i, line) in [
        'Windows down, the static hums',
        'I know every turn by heart',
        'Let the skyline come undone',
        'Silver streets and violet sparks',
        'The city fades to blue',
        'I see the lights in you',
        'We take the long way home',
        'And let the evening through',
        'The last train slips away',
        'The night is ours to keep',
        'The stars are wide awake',
        'While everybody sleeps',
      ].indexed)
        LyricLine(
          text: line,
          start: i * 100000000,
          cues: i == 4 ? [LyricLineCue(position: 4, start: 400000000, endPosition: 8)] : null,
        ),
    ],
  );
}

final _view = BaseItemDto(id: const BaseItemId('library'), name: 'Music', type: 'CollectionFolder');
final _user = FinampUser(
  id: 'demo',
  publicAddress: 'https://example.invalid',
  localAddress: '',
  preferLocalNetwork: false,
  isLocal: false,
  accessToken: '',
  serverId: 'demo',
  currentViewId: _view.id,
  views: {_view.id: _view},
);

class _User extends fixture.FixtureUser {
  @override
  FinampUser get currentUser => _user;
}

class _Downloads extends fixture.FixtureDownloads {
  @override
  Stream<void> get offlineDeletesStream => const Stream.empty();
}

class _Api extends fixture.FixtureApi {
  @override
  List<BaseItemDto> get selectedMixAlbums => const [];
  @override
  List<BaseItemDto> get selectedMixArtists => const [];
  @override
  List<BaseItemDto> get selectedMixGenres => const [];
  @override
  Future<QueryResult_BaseItemDto> getItemsWithTotalRecordCount({
    BaseItemDto? parentItem,
    BaseItemId? libraryFilter,
    String? includeItemTypes,
    String? sortBy,
    String? sortOrder,
    String? searchTerm,
    List<BaseItemId>? itemIds,
    List<BaseItemId>? albumIds,
    String? filters,
    String? fields,
    bool? recursive,
    ArtistType? artistType,
    BaseItemId? genreFilter,
    bool? isFavorite,
    String? nameStartsWith,
    String? nameLessThan,
    int? startIndex,
    int? limit,
  }) async {
    const labels = [
      'After hours',
      'Desert drives',
      'Dive in',
      'Dusk sessions',
      'Indie Arabia',
      'Petal radio',
      'Quiet mornings',
      'Sunday in town',
      'Vinyl picks',
    ];
    final items = includeItemTypes == 'Playlist'
        ? [
            for (final (i, label) in labels.indexed)
              BaseItemDto(
                id: BaseItemId('list-$i'),
                type: 'Playlist',
                name: label,
                userData: UserItemDataDto(playbackPositionTicks: 0, playCount: 0, isFavorite: false, played: false),
                childCount: 12 + i * 3,
                imageTags: {'Primary': 'art'},
              ),
          ]
        : (List.of(_library)..sort((a, b) => a.name!.compareTo(b.name!)));
    return QueryResult_BaseItemDto(totalRecordCount: items.length, startIndex: 0, items: items);
  }

  @override
  Future<BaseItemDto> getItemById(BaseItemId itemId) async => _library.firstWhere((entry) => entry.id == itemId);
}

final _art = <MemoryImage>[];
final _key = GlobalKey();

Future<void> _loadAssets() async {
  final sdk = Platform.environment['FLUTTER_ROOT'] ?? (throw StateError('Set FLUTTER_ROOT to your Flutter SDK.'));
  final arabic = Platform.environment['ARABIC_FONT'] ?? '/System/Library/Fonts/GeezaPro.ttc';
  for (final family in ['Roboto', '.AppleSystemUIFont']) {
    final loader = FontLoader(family);
    for (final weight in ['Regular', 'Medium', 'Bold', 'Black']) {
      final bytes = File('$sdk/bin/cache/artifacts/material_fonts/Roboto-$weight.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
  await (FontLoader('Arabic')..addFont(Future.value(ByteData.sublistView(File(arabic).readAsBytesSync())))).load();
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List<dynamic>;
  for (final font in manifest) {
    final loader = FontLoader(font['family'] as String);
    for (final asset in font['fonts'] as List<dynamic>) {
      loader.addFont(rootBundle.load(asset['asset'] as String));
    }
    await loader.load();
  }
  final codec = await ui.instantiateImageCodec(File('tools/screenshots/art.webp').readAsBytesSync());
  final sheet = (await codec.getNextFrame()).image;
  final side = sheet.width ~/ 3;
  for (var i = 0; i < 9; i++) {
    final recorder = ui.PictureRecorder();
    final origin = Offset((i % 3) * side + 2.0, (i ~/ 3) * side + 2.0);
    Canvas(recorder).drawImage(sheet, -origin, Paint());
    final tile = await recorder.endRecording().toImage(side - 4, side - 4);
    _art.add(MemoryImage((await tile.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List()));
    tile.dispose();
  }
  sheet.dispose();
  codec.dispose();
}

Future<void> _render(WidgetTester tester, String scene) async {
  final desktop = scene.startsWith('desktop-');
  final playback = ['player', 'desktop-player', 'queue', 'lyrics'].contains(scene);
  tester.view.physicalSize = desktop ? const Size(1360, 850) : const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final audio = fixture.FixtureAudio();
  final queue = fixture.FixtureQueue();
  queue.track.item = _entry(_library.first).item;
  queue.track.source = QueueItemSource.fromBaseItem(_library.first);
  if (playback) {
    queue.info.nextUp.addAll([
      for (final i in [2, 5, 1]) _entry(_library[i], next: true),
    ]);
    queue.info.queue.addAll([
      for (final i in [3, 6, 8, 4, 7]) _entry(_library[i]),
    ]);
    audio.mediaItem.add(queue.track.item);
    audio.playbackState.add(
      PlaybackState(processingState: AudioProcessingState.ready, updatePosition: const Duration(seconds: 42)),
    );
  } else {
    queue.info.currentTrack = null;
    queue.current.add(null);
  }
  final downloads = _Downloads();
  GetIt.instance
    ..registerSingleton<MusicPlayerBackgroundTask>(audio)
    ..registerSingleton<QueueService>(queue)
    ..registerSingleton<FinampUserHelper>(_User())
    ..registerSingleton<DownloadsService>(downloads)
    ..registerSingleton<AudioServiceHelper>(fixture.FixtureAudioHelper())
    ..registerSingleton<JellyfinApiHelper>(_Api());
  final settings = FinampSettings(
    downloadLocations: [],
    downloadLocationsMap: {},
    tabSortBy: {},
    tabSortOrder: {},
    homeScreenConfiguration: FinampHomeScreenConfiguration(
      actions: DefaultSettings.homeScreenConfiguration.actions,
      sections: [],
    ),
    previousTracksPersistenceMode: PreviousTracksPersistenceMode.persistent,
    gridImageSize: 160,
    homeScreenImageSize: 160,
    deviceId: 'screenshot',
    showLyricsScreenAlbumPrelude: false,
    downloadedRecommendationsOnly: scene == 'mix',
    enableVibration: false,
    useCoverAsBackground: false,
  );
  await Hive.box<FinampSettings>('FinampSettings').put('FinampSettings', settings);
  final index = SongSearchIndex()..addAll(_library);
  final container = ProviderContainer(
    overrides: [
      localThemeProvider.overrideWithValue(darkColorScheme),
      if (playback) downloads.stateProvider.overrideWith((ref, stub) => Stream.value(null)),
      downloads.statusProvider.overrideWith(
        (ref, args) => args.$1.finampCollection?.type == FinampCollectionType.allPlaylists
            ? DownloadItemStatus.required
            : DownloadItemStatus.notNeeded,
      ),
      currentAlbumImageProvider.overrideWithValue(playback ? FinampImage(_art.first) : const FinampImage.empty()),
      finampSettingsProvider.overrideWith((ref) => Stream.value(settings)),
      currentTrackMetadataProvider.overrideWithValue(AsyncData(playback ? _Metadata() : null)),
      currentTrackProvider.overrideWith((ref) => Stream.value(queue.info.currentTrack)),
      QueueService.queueProvider.overrideWithValue(queue.info),
      currentRadioAvailabilityStatusProvider.overrideWithValue(RadioModeAvailabilityStatus.disabled),
      radioStateProvider.overrideWithValue(null),
      FinampUserHelper.finampCurrentUserProvider.overrideWithValue(_user),
      itemByIdProvider(_view.id).overrideWith((ref) async => _view),
      isDownloadingOrSyncingPollingProvider.overrideWithValue(false),
      homeSongsProvider.overrideWith((ref, mode) async => _library),
      songSearchCatalogProvider.overrideWith((ref) => Stream.value((index: index, complete: true))),
      relatedSongsProvider.overrideWith(
        (ref, track) async => [
          for (final i in [1, 5, 3, 6, 4, 7, 8]) _library[i],
        ],
      ),
      for (final id in _library.map((song) => song.artistItems!.first.id).toSet())
        itemByIdProvider(
          id,
        ).overrideWith((ref) async => BaseItemDto(id: id, type: 'MusicArtist', imageTags: {'Primary': 'art'})),
      albumImageProvider.overrideWith((ref, request) {
        final i = int.tryParse(request.item.id.raw.split('-').last) ?? 0;
        return AlbumImageInfo(_art[i], request, null, fullQuality: true);
      }),
    ],
  );
  GetIt.instance.registerSingleton<ProviderContainer>(container);
  await container.read(finampSettingsProvider.future);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    audio.timer.dispose();
    await Future.wait([
      queue.current.close(),
      queue.queue.close(),
      queue.order.close(),
      queue.loop.close(),
      queue.speed.close(),
      audio.mediaItem.close(),
      audio.playbackState.close(),
      audio.fadeState.close(),
    ]);
    await GetIt.instance.reset();
  });
  final page = switch (scene) {
    'tracks' => const MusicScreen(initialTab: ContentType.tracks),
    'playlists' => const MusicScreen(initialTab: ContentType.playlists),
    'settings' => const SettingsScreen(),
    'mix' => const HomeScreenSettingsScreen(),
    'downloads' => const DownloadsSettingsScreen(),
    _ => playback ? const PlayerScreen() : const MusicScreen(),
  };
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: _key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: Locale(scene == 'search' ? 'ar' : 'en'),
          theme: ThemeData(fontFamily: 'Roboto', fontFamilyFallback: const ['Arabic'], colorScheme: darkColorScheme),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: page,
        ),
      ),
    ),
  );
  await tester.runAsync(() async {
    await Future.wait([for (final art in _art) precacheImage(art, _key.currentContext!)]);
  });
  await tester.pumpAndSettle();
  switch (scene) {
    case 'search':
      await tester.enterText(find.byType(TextField), '7abibi');
      await tester.pump(const Duration(milliseconds: 250));
      FocusManager.instance.primaryFocus?.unfocus();
    case 'queue':
      await tester.tap(find.byType(QueueButton));
    case 'lyrics':
      await tester.tap(find.text('Lyrics'));
  }
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final boundary = _key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    final file = File('images/screenshots/$scene.png');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(bytes);
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late StreamSubscription<Duration> position;
  setUpAll(() async {
    await _loadAssets();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      (call) async => null,
    );
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.ryanheise.audio_service.client.methods'),
      (call) async => <String, dynamic>{},
    );
    await AudioService.init(builder: BaseAudioHandler.new, cacheManager: fixture.FixtureCache());
    position = AudioService.position.listen((_) {});
    temp = await Directory.systemTemp.createTemp('finamptube-shots-');
    Hive.init(temp.path);
    Hive.registerAdapters();
    Hive.registerAdapter(ThemeModeAdapter());
    Hive.registerAdapter(ColorAdapter());
    Hive.registerAdapter(LocaleAdapter());
    await Hive.openBox<FinampSettings>('FinampSettings', bytes: Uint8List(0));
  });
  tearDownAll(() async {
    await position.cancel();
    await Hive.close();
    await temp.delete(recursive: true);
  });
  for (final scene in [
    'home',
    'desktop-home',
    'player',
    'desktop-player',
    'queue',
    'lyrics',
    'search',
    'settings',
    'mix',
    'downloads',
    'tracks',
    'playlists',
  ]) {
    testWidgets(
      'Capture $scene',
      (tester) => _render(tester, scene),
      variant: TargetPlatformVariant.only(
        Platform.isMacOS && scene == 'lyrics' ? TargetPlatform.macOS : TargetPlatform.android,
      ),
      timeout: const Timeout(Duration(seconds: 30)),
    );
  }
}
