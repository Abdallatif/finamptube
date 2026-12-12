import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:finamp/hive_registrar.g.dart';
import 'package:finamp/l10n/app_localizations.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/models/locale_adapter.dart';
import 'package:finamp/models/theme_mode_adapter.dart';
import 'package:finamp/screens/downloads_settings_screen.dart';
import 'package:finamp/services/downloads_service.dart';
import 'package:finamp/services/downloads_service_backend.dart';
import 'package:finamp/services/finamp_user_helper.dart';
import 'package:finamp/services/playlist_downloads.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:hive_ce_flutter/adapters.dart';

class _Users extends Fake implements FinampUserHelper {
  @override
  FinampUser? currentUser = FinampUser(
    id: 'user',
    publicAddress: 'https://example.invalid',
    localAddress: '',
    preferLocalNetwork: false,
    isLocal: false,
    accessToken: '',
    serverId: 'server',
  );
}

class _Sync extends Fake implements DownloadsSyncService {
  Completer<void>? active;
  @override
  bool get isRunning => active != null && !active!.isCompleted;
  @override
  Future<void> executeSyncs() => active!.future;
}

class _Downloads extends Fake implements DownloadsService {
  _Downloads(_Users users) {
    playlistDownloads = PlaylistDownloads(this, users);
  }

  @override
  late final PlaylistDownloads playlistDownloads;
  @override
  final _Sync syncBuffer = _Sync();
  final requiredDownloads = <DownloadStub>{};
  final additions = <DownloadProfile>[];
  final syncs = <(DownloadStub, bool)>[];
  bool linked = true;
  bool failAdd = false;

  @override
  bool isRequiredBy(DownloadStub child, DownloadStub parent) => linked && parent == PlaylistDownloads.all;

  @override
  DownloadItemStatus getStatus(DownloadStub stub, int? children) =>
      requiredDownloads.contains(stub) ? DownloadItemStatus.required : DownloadItemStatus.notNeeded;

  @override
  late final statusProvider = Provider.family.autoDispose<DownloadItemStatus, (DownloadStub, int?)>(
    (ref, record) => getStatus(record.$1, record.$2),
  );

  @override
  Future<void> addDownload({
    required DownloadStub stub,
    required DownloadProfile transcodeProfile,
    BaseItemId? viewId,
  }) async {
    if (failAdd) throw StateError('Unavailable storage');
    requiredDownloads.add(stub);
    additions.add(transcodeProfile);
  }

  @override
  Future<void> deleteDownload({required DownloadStub stub}) async {
    requiredDownloads.remove(stub);
  }

  @override
  Future<void> resync(DownloadStub stub, BaseItemId? viewId, {bool keepSlow = false, bool forceSync = false}) async {
    syncs.add((stub, forceSync));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late _Downloads downloads;
  late _Users users;
  late FinampSettings settings;
  final all = PlaylistDownloads.all;
  final playlist = BaseItemDto(id: const BaseItemId('mix'), name: 'Mix', type: 'Playlist');

  setUpAll(() {
    Hive.registerAdapters();
    Hive.registerAdapter(ThemeModeAdapter());
    Hive.registerAdapter(ColorAdapter());
    Hive.registerAdapter(LocaleAdapter());
  });

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('finamptube-playlists-');
    Hive.init(directory.path);
    final box = await Hive.openBox<FinampSettings>('FinampSettings', bytes: Uint8List(0));
    settings = FinampSettings(
      downloadLocations: [],
      downloadLocationsMap: {
        'internal': DownloadLocation(
          name: 'Internal',
          relativePath: null,
          id: 'internal',
          baseDirectory: DownloadLocationType.platformDefaultDirectory,
        ),
        'chosen': DownloadLocation(
          name: 'Chosen',
          relativePath: 'music',
          id: 'chosen',
          baseDirectory: DownloadLocationType.custom,
        ),
      },
      tabSortBy: {},
      tabSortOrder: {},
      homeScreenConfiguration: const FinampHomeScreenConfiguration(actions: [], sections: []),
      gridImageSize: 160,
      homeScreenImageSize: 160,
      deviceId: 'device',
    );
    await box.put('FinampSettings', settings);
    users = _Users();
    downloads = _Downloads(users);
    GetIt.instance.registerSingleton<DownloadsService>(downloads);
  });

  tearDown(() async {
    await GetIt.instance.reset();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('first sign-in requests audio across playlists even on an upgrade from metadata only', () async {
    settings.hasDownloadedPlaylistInfo = true;
    settings.defaultDownloadLocation = 'missing';
    downloads.requiredDownloads.add(PlaylistDownloads.metadata);
    await downloads.playlistDownloads.onSignIn(startupSyncScheduled: true);
    expect(downloads.requiredDownloads, contains(all));
    expect(all.finampCollection!.type.hasAudio, isTrue);
    expect(downloads.additions.single.downloadLocationId, 'internal');
    expect(downloads.additions.single.codec, FinampTranscodingCodec.original);
    expect(settings.hasInitializedPlaylistDownloads, isTrue);
    expect(settings.requireWifiForDownloads, isTrue);
    await downloads.playlistDownloads.onSignIn(startupSyncScheduled: true);
    expect(downloads.additions, hasLength(1));
    expect(downloads.syncs, isEmpty);
  });

  test('uses the selected storage and automatic transcoding profile', () async {
    settings
      ..defaultDownloadLocation = 'chosen'
      ..shouldTranscodeDownloads = TranscodeDownloadsSetting.always
      ..downloadTranscodingCodec = FinampTranscodingCodec.opus
      ..downloadTranscodeBitrate = 96000;
    await downloads.playlistDownloads.enable();
    final profile = downloads.additions.single;
    expect(profile.downloadLocationId, 'chosen');
    expect(profile.codec, FinampTranscodingCodec.opus);
    expect(profile.stereoBitrate, 96000);
  });

  test('existing download keeps its profile and manual removal survives the next sign-in', () async {
    downloads.requiredDownloads.add(all);
    await downloads.playlistDownloads.onSignIn(startupSyncScheduled: false);
    expect(downloads.syncs, [(all, false)]);
    await downloads.deleteDownload(stub: all);
    await downloads.playlistDownloads.onSignIn(startupSyncScheduled: false);
    await downloads.playlistDownloads.refresh();
    expect(downloads.requiredDownloads, isEmpty);
    expect(downloads.additions, isEmpty);
    expect(downloads.syncs, hasLength(1));
  });

  test('sign-out and initialization errors leave enrollment available for retry', () async {
    final user = users.currentUser;
    users.currentUser = null;
    await downloads.playlistDownloads.onSignIn(startupSyncScheduled: true);
    expect(downloads.additions, isEmpty);
    users.currentUser = user;
    downloads.failAdd = true;
    await downloads.playlistDownloads.onSignIn(startupSyncScheduled: true);
    expect(settings.hasInitializedPlaylistDownloads, isFalse);
    downloads.failAdd = false;
    await downloads.playlistDownloads.onSignIn(startupSyncScheduled: true);
    expect(downloads.additions, hasLength(1));
  });

  test('edits wait for active sync and refresh just the changed playlist, or discover a new one', () async {
    downloads.requiredDownloads.add(all);
    final pass = downloads.syncBuffer.active = Completer<void>();
    final edit = downloads.playlistDownloads.refresh(playlist: playlist, forceSync: true);
    expect(downloads.syncs, isEmpty);
    pass.complete();
    await edit;
    expect(downloads.syncs.single.$1.id, 'mix');
    expect(downloads.syncs.single.$2, isTrue);
    downloads.linked = false;
    await downloads.playlistDownloads.refresh(playlist: playlist);
    await downloads.playlistDownloads.refresh();
    expect(downloads.syncs.skip(1), [(all, false), (all, false)]);
  });

  test('a pending refresh never continues for a different server after logout', () async {
    downloads.requiredDownloads.add(all);
    final pass = downloads.syncBuffer.active = Completer<void>();
    final edit = downloads.playlistDownloads.refresh(playlist: playlist);
    users.currentUser = FinampUser(
      id: 'user',
      publicAddress: '',
      localAddress: '',
      preferLocalNetwork: false,
      isLocal: false,
      accessToken: '',
      serverId: 'different',
    );
    pass.complete();
    await edit;
    expect(downloads.syncs, isEmpty);
  });

  testWidgets('disabling automatic downloads requires confirmation and only removes the collection', (tester) async {
    downloads.requiredDownloads.addAll([all, PlaylistDownloads.metadata]);
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: PlaylistDownloadsSwitch()),
        ),
      ),
    );
    await tester.tap(find.text('Automatically download playlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(downloads.requiredDownloads, contains(all));
    await tester.tap(find.text('Automatically download playlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop and remove'));
    await tester.pumpAndSettle();
    expect(downloads.requiredDownloads, {PlaylistDownloads.metadata});
  });
}
