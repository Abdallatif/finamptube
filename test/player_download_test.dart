import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:finamp/components/AlbumScreen/download_dialog.dart';
import 'package:finamp/components/PlayerScreen/player_download_button.dart';
import 'package:finamp/components/global_snackbar.dart';
import 'package:finamp/hive_registrar.g.dart';
import 'package:finamp/l10n/app_localizations.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/models/locale_adapter.dart';
import 'package:finamp/models/theme_mode_adapter.dart';
import 'package:finamp/services/downloads_service.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:finamp/services/finamp_user_helper.dart';
import 'package:finamp/services/jellyfin_api_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:hive_ce_flutter/adapters.dart';
import 'package:rxdart/rxdart.dart';

final _song = BaseItemDto(id: const BaseItemId('first'), name: 'First song', type: 'Audio');
final _nextSong = BaseItemDto(id: const BaseItemId('second'), name: 'Second song', type: 'Audio');
const _library = BaseItemId('library');

class _Api extends Fake implements JellyfinApiHelper {
  late final item = Completer<BaseItemDto>();
  final requests = <BaseItemId>[];

  @override
  Future<BaseItemDto> getItemById(BaseItemId itemId) {
    requests.add(itemId);
    return item.future;
  }
}

class _User extends Fake implements FinampUserHelper {
  @override
  final currentUser = FinampUser(
    id: 'user',
    publicAddress: 'https://fixture.invalid',
    localAddress: 'https://fixture.invalid',
    preferLocalNetwork: false,
    isLocal: false,
    accessToken: 'token',
    serverId: 'server',
    currentViewId: _library,
  );
}

class _Downloads extends Fake implements DownloadsService {
  final states = <String, BehaviorSubject<DownloadItemState?>>{};
  final requests = <(String, BaseItemId?, String?)>[];
  final retries = <String>[];

  BehaviorSubject<DownloadItemState?> stateFor(String id) =>
      states.putIfAbsent(id, () => BehaviorSubject<DownloadItemState?>.seeded(null));

  @override
  late final stateProvider = StreamProvider.family.autoDispose<DownloadItemState?, DownloadStub>(
    (ref, stub) => stateFor(stub.id).stream,
  );

  @override
  late final statusProvider = Provider.family.autoDispose<DownloadItemStatus, (DownloadStub, int?)>(
    (ref, args) => requests.any((request) => request.$1 == args.$1.id)
        ? DownloadItemStatus.requiredOutdated
        : DownloadItemStatus.notNeeded,
  );

  @override
  Future<void> addDownload({
    required DownloadStub stub,
    required DownloadProfile transcodeProfile,
    BaseItemId? viewId,
  }) async {
    expect(stub.type, DownloadItemType.track);
    requests.add((stub.id, viewId, transcodeProfile.downloadLocationId));
    stateFor(stub.id).add(DownloadItemState.notDownloaded);
  }

  @override
  Future<void> resync(DownloadStub stub, BaseItemId? viewId, {bool keepSlow = false, bool forceSync = false}) async {
    retries.add(stub.id);
    stateFor(stub.id).add(DownloadItemState.enqueued);
  }
}

void main() {
  late Directory directory;
  late _Api api;
  late _Downloads downloads;
  late Box<FinampSettings> box;
  late FinampSettings settings;
  late ProviderContainer scope;

  setUpAll(() {
    Hive.registerAdapters();
    Hive.registerAdapter(ThemeModeAdapter());
    Hive.registerAdapter(ColorAdapter());
    Hive.registerAdapter(LocaleAdapter());
  });

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('finamp-player-download-');
    Hive.init(directory.path);
    box = await Hive.openBox<FinampSettings>('FinampSettings', bytes: Uint8List(0));
    settings = FinampSettings(
      downloadLocations: [],
      downloadLocationsMap: {
        'fixture': DownloadLocation(
          name: 'Fixture storage',
          relativePath: null,
          id: 'fixture',
          baseDirectory: DownloadLocationType.internalSupport,
        ),
      },
      shouldTranscodeDownloads: TranscodeDownloadsSetting.ask,
      tabSortBy: {},
      tabSortOrder: {},
      homeScreenConfiguration: const FinampHomeScreenConfiguration(actions: [], sections: []),
      gridImageSize: 160,
      homeScreenImageSize: 160,
      deviceId: 'player-download-fixture',
      isOffline: false,
      enableVibration: false,
    )..defaultDownloadLocation = 'fixture';
    await box.put('FinampSettings', settings);
    scope = ProviderContainer();
    await scope.read(finampSettingsProvider.future);
    api = _Api();
    downloads = _Downloads();
    GetIt.instance.registerSingleton<JellyfinApiHelper>(api);
    GetIt.instance.registerSingleton<DownloadsService>(downloads);
    GetIt.instance.registerSingleton<FinampUserHelper>(_User());
  });

  tearDown(() async {
    scope.dispose();
    await GetIt.instance.reset();
    for (final state in downloads.states.values) {
      await state.close();
    }
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Future<void> mount(WidgetTester tester, BaseItemDto song) => tester.pumpWidget(
    UncontrolledProviderScope(
      container: scope,
      child: MaterialApp(
        // ignore: deprecated_member_use
        scaffoldMessengerKey: GlobalSnackbar.rawMaterialAppScaffoldKey,
        // ignore: deprecated_member_use
        navigatorKey: GlobalSnackbar.rawMaterialAppNavigatorKey,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          appBar: AppBar(
            actions: [PlayerDownloadButton(key: ValueKey(song.id), track: song)],
          ),
        ),
      ),
    ),
  );

  final button = find.descendant(of: find.byType(PlayerDownloadButton), matching: find.byType(IconButton));

  testWidgets('downloads the selected song and follows its progress and completion', (tester) async {
    await mount(tester, _song);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Download'), findsOneWidget);
    await tester.tap(button);
    await tester.tap(button);
    await tester.pump();
    expect(api.requests, [_song.id]);
    expect(tester.widget<IconButton>(button).onPressed, isNull);

    api.item.complete(_song);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<DownloadDialog>(find.byType(DownloadDialog)).item.id, _song.id.raw);
    await tester.tap(find.widgetWithText(TextButton, 'Add'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(downloads.requests, [(_song.id.raw, _library, 'fixture')]);
    expect(find.byTooltip('Downloading…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.widget<IconButton>(button).onPressed, isNull);

    downloads.stateFor(_song.id.raw).add(DownloadItemState.downloading);
    await tester.pump();
    expect(find.byTooltip('Downloading…'), findsOneWidget);

    downloads.stateFor(_song.id.raw).add(DownloadItemState.complete);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Fully downloaded'), findsOneWidget);
    expect(tester.widget<IconButton>(button).onPressed, isNull);

    await mount(tester, _nextSong);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Download'), findsOneWidget);
    expect(tester.widget<IconButton>(button).onPressed, isNotNull);
  });

  testWidgets('offers a retry for a failed download and disables new downloads offline', (tester) async {
    downloads.stateFor(_song.id.raw).add(DownloadItemState.failed);
    await mount(tester, _song);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Retry'), findsOneWidget);
    await tester.tap(button);
    await tester.pump();
    expect(downloads.retries, [_song.id.raw]);
    expect(find.byTooltip('Downloading…'), findsOneWidget);

    settings.isOffline = true;
    unawaited(box.put('FinampSettings', settings));
    await mount(tester, _nextSong);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Not available in offline mode'), findsOneWidget);
    expect(tester.widget<IconButton>(button).onPressed, isNull);
  });
}
