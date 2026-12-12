import 'dart:io';
import 'dart:typed_data';

import 'package:finamp/color_schemes.g.dart';
import 'package:finamp/components/HomeScreen/finamp_music_screen_header.dart';
import 'package:finamp/components/song_card.dart';
import 'package:finamp/hive_registrar.g.dart';
import 'package:finamp/l10n/app_localizations.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/models/locale_adapter.dart';
import 'package:finamp/models/theme_mode_adapter.dart';
import 'package:finamp/screens/artist_screen.dart';
import 'package:finamp/screens/music_screen.dart';
import 'package:finamp/services/audio_service_helper.dart';
import 'package:finamp/services/current_album_image_provider.dart' show currentAlbumImageProvider;
import 'package:finamp/services/current_track_metadata_provider.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:finamp/services/finamp_user_helper.dart';
import 'package:finamp/services/item_by_id_provider.dart';
import 'package:finamp/services/jellyfin_api_helper.dart';
import 'package:finamp/services/queue_service.dart';
import 'package:finamp/services/song_recommendations.dart';
import 'package:finamp/services/song_search.dart';
import 'package:finamp/services/song_search_matching.dart';
import 'package:finamp/services/theme_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:hive_ce_flutter/adapters.dart';
import 'package:rxdart/rxdart.dart';

class _Api extends Fake implements JellyfinApiHelper {}

class _Audio extends Fake implements AudioServiceHelper {}

class _Queue extends Fake implements QueueService {
  final current = BehaviorSubject<FinampQueueItem?>.seeded(null);
  @override
  BehaviorSubject<FinampQueueItem?> getCurrentTrackStream() => current;

  final commands = <(String?, bool)>[];
  final queue = BehaviorSubject<FinampQueueInfo?>.seeded(null);

  @override
  BehaviorSubject<FinampQueueInfo?> getQueueStream() => queue;
  @override
  FinampQueueInfo getQueue() => FinampQueueInfo(
    id: 'queue',
    previousTracks: [],
    currentTrack: null,
    nextUp: [],
    queue: [],
    source: QueueItemSource.fromBaseItem(tracks.first),
    saveState: SavedQueueState.init,
    sourceLibrary: null,
  );
  @override
  List<FinampQueueItem> peekQueue({int? next, int previous = 0, bool current = false}) => [];
  @override
  Future<void> playSingleSong(BaseItemDto track, {required bool immediately}) async {
    commands.add((track.name, immediately));
  }
}

final tracks = [
  for (final (i, title) in ['Violet', 'Nour El Ain', 'Stay', 'The long way home', 'Second wind'].indexed)
    BaseItemDto(
      id: BaseItemId('song-$i'),
      name: title,
      type: 'Audio',
      runTimeTicks: 2020000000,
      artistItems: [
        NameIdPair(id: BaseItemId('artist-$i'), name: i == 1 ? 'عمرو دياب' : 'Artist $i'),
        if (i == 0) NameIdPair(id: const BaseItemId('guest'), name: 'Featured artist'),
      ],
    ),
];

Future<_Queue> _mountFeed(WidgetTester tester, Size size, {String locale = 'en'}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final queue = _Queue();
  GetIt.instance.registerSingleton<QueueService>(queue);
  GetIt.instance.registerSingleton<AudioServiceHelper>(_Audio());
  GetIt.instance.registerSingleton<JellyfinApiHelper>(_Api());
  final index = SongSearchIndex()..addAll(tracks);
  final container = ProviderContainer(
    overrides: [
      currentAlbumImageProvider.overrideWithValue(const FinampImage.empty()),
      localThemeProvider.overrideWithValue(darkColorScheme),
      currentTrackMetadataProvider.overrideWithValue(const AsyncData(null)),
      FinampUserHelper.finampCurrentUserProvider.overrideWithValue(null),
      isDownloadingOrSyncingPollingProvider.overrideWithValue(false),
      homeSongsProvider.overrideWith((ref, mode) async {
        if (ref.watch(finampSettingsProvider.downloadedRecommendationsOnly)) return tracks.take(1).toList();
        return mode == SongMix.mostPlayed ? tracks.sublist(1) : tracks;
      }),
      songSearchCatalogProvider.overrideWith((ref) => Stream.value((index: index, complete: true))),
      for (final artist in tracks.expand((t) => t.credits))
        itemByIdProvider(artist.id).overrideWith((ref) async => BaseItemDto(id: artist.id, type: 'MusicArtist')),
    ],
  );
  GetIt.instance.registerSingleton<ProviderContainer>(container);
  await container.read(finampSettingsProvider.future);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await queue.queue.close();
    await queue.current.close();
    await GetIt.instance.reset();
  });
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: Locale(locale),
        theme: ThemeData(colorScheme: darkColorScheme),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routes: {
          ArtistScreen.routeName: (context) =>
              Scaffold(body: Text((ModalRoute.settingsOf(context)!.arguments! as BaseItemDto).id.raw)),
        },
        home: const MusicScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return queue;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('finamp-song-feed-');
    Hive.init(directory.path);
    if (!Hive.isAdapterRegistered(28)) {
      Hive.registerAdapters();
      Hive.registerAdapter(ThemeModeAdapter());
      Hive.registerAdapter(ColorAdapter());
      Hive.registerAdapter(LocaleAdapter());
    }
    final box = await Hive.openBox<FinampSettings>('FinampSettings', bytes: Uint8List(0));
    await box.put(
      'FinampSettings',
      FinampSettings(
        downloadLocations: [],
        downloadLocationsMap: {},
        tabSortBy: {},
        tabSortOrder: {},
        homeScreenConfiguration: const FinampHomeScreenConfiguration(actions: [], sections: []),
        gridImageSize: 160,
        homeScreenImageSize: 160,
        deviceId: 'feed-test',
        enableVibration: false,
      ),
    );
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  testWidgets('Home searches across scripts without changing tabs, and clears pending queries', (tester) async {
    await _mountFeed(tester, const Size(390, 844));
    expect(find.text('For you'), findsOneWidget);
    expect(find.text('Violet'), findsOneWidget);
    final search = find.byType(TextField);
    await tester.enterText(search, '3amr diab');
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(find.text('Nour El Ain'), findsOneWidget);
    expect(find.byType(SongCard), findsOneWidget);
    await tester.enterText(search, 'unmatched');
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(find.text('Violet'), findsOneWidget);
    expect(find.text('No search results.'), findsNothing);
  });
  testWidgets('download filter persists across mixes without limiting an online search', (tester) async {
    await _mountFeed(tester, const Size(390, 844));
    final filter = find.byTooltip('Downloaded songs only');
    await tester.tap(filter);
    await tester.pumpAndSettle();
    expect(FinampSettingsHelper.finampSettings.downloadedRecommendationsOnly, isTrue);
    expect(find.byIcon(Icons.offline_pin_rounded), findsOneWidget);
    expect(find.text('Nour El Ain'), findsNothing);
    await tester.tap(find.text('Most Played'));
    await tester.pumpAndSettle();
    expect(find.text('Violet'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'نور العين');
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(find.text('Nour El Ain'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Nour El Ain'), findsNothing);
    await tester.tap(filter);
    await tester.pumpAndSettle();
    expect(find.text('Nour El Ain'), findsOneWidget);
    expect(FinampSettingsHelper.finampSettings.downloadedRecommendationsOnly, isFalse);
  });

  testWidgets('offline mode locks the filter without changing the saved online choice', (tester) async {
    FinampSetters.setIsOffline(true);
    await _mountFeed(tester, const Size(320, 680));
    final filter = tester.widget<IconButton>(
      find.byWidgetPredicate((widget) => widget is IconButton && widget.tooltip == 'Downloaded songs only'),
    );
    expect(filter.isSelected, isTrue);
    expect(filter.onPressed, isNull);
    expect(FinampSettingsHelper.finampSettings.downloadedRecommendationsOnly, isFalse);
  });

  testWidgets('clearing a search returns to the same spot in the mix', (tester) async {
    await _mountFeed(tester, const Size(390, 844));
    await tester.drag(find.byType(SongCard).first, const Offset(0, -405));
    await tester.pumpAndSettle();
    final before = tester.getTopLeft(find.text('Stay'));
    expect(before.dy, lessThan(740));
    await tester.enterText(find.byType(TextField), '3amr diab');
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(find.byType(SongCard), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Stay')), before);
  });

  testWidgets('narrow screens reveal the saved mix automatically', (tester) async {
    FinampSetters.setHomeSongMix(SongMix.random.name);
    await _mountFeed(tester, const Size(320, 680));
    expect(find.text('Random').hitTestable(), findsOneWidget);
  });

  testWidgets('shared credits can open a featured artist without playing the song', (tester) async {
    final queue = await _mountFeed(tester, const Size(390, 844));
    await tester.tap(find.text('Artist 0, Featured artist'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Featured artist'));
    await tester.pumpAndSettle();
    expect(find.text('guest'), findsOneWidget);
    expect(queue.commands, isEmpty);
  });

  testWidgets('wide screen saves the mix and keeps artist, play and next separate', (tester) async {
    final queue = await _mountFeed(tester, const Size(1360, 850));
    await tester.tap(find.text('Most Played'));
    await tester.pumpAndSettle();
    expect(FinampSettingsHelper.finampSettings.homeSongMix, SongMix.mostPlayed.name);
    expect(find.text('Violet'), findsNothing);
    await tester.tap(find.byTooltip('Play next').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nour El Ain'));
    await tester.pumpAndSettle();
    expect(queue.commands, [('Nour El Ain', false), ('Nour El Ain', true)]);
    await tester.tap(find.text('عمرو دياب'));
    await tester.pumpAndSettle();
    expect(find.text('artist-1'), findsOneWidget);
    expect(queue.commands, hasLength(2));
  });
  testWidgets('narrow Arabic feed supports RTL song cards and title matching', (tester) async {
    await _mountFeed(tester, const Size(320, 680), locale: 'ar');
    expect(Directionality.of(tester.element(find.byType(SongCard).first)), TextDirection.rtl);
    await tester.enterText(find.byType(TextField), 'نور العين');
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(find.text('Nour El Ain'), findsOneWidget);
    expect(find.byType(SongCard), findsOneWidget);
  });
}
