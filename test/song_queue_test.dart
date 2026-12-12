import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_service/audio_service.dart';
import 'package:finamp/hive_registrar.g.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/models/locale_adapter.dart';
import 'package:finamp/models/theme_mode_adapter.dart';
import 'package:finamp/services/album_image_provider.dart';
import 'package:finamp/services/current_album_image_provider.dart';
import 'package:finamp/services/downloads_service.dart';
import 'package:finamp/services/finamp_user_helper.dart';
import 'package:finamp/services/jellyfin_api_helper.dart';
import 'package:finamp/services/music_player_background_task.dart';
import 'package:finamp/services/playback_history_service.dart';
import 'package:finamp/services/queue_service.dart';
import 'package:finamp/services/song_recommendations.dart';
import 'package:finamp/services/theme_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:hive_ce_flutter/adapters.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rxdart/rxdart.dart';

BaseItemDto _song(String name) =>
    BaseItemDto(id: BaseItemId(name.hashCode.toRadixString(16).padLeft(32, "0")), name: name, type: "Audio");

IndexedAudioSource _source(FinampQueueItem item) => AudioSource.uri(Uri.file("/fixture.ogg"), tag: item);

class _Api extends Fake implements JellyfinApiHelper {}

class _Downloads extends Fake implements DownloadsService {
  @override
  DownloadItem? getTrackDownload({BaseItemDto? item, BaseItemId? id}) => null;
}

class _User extends Fake implements FinampUserHelper {
  @override
  FinampUser? get currentUser => null;
}

class _History extends Fake implements PlaybackHistoryService {}

class _Audio extends Fake implements MusicPlayerBackgroundTask {
  @override
  final playbackState = BehaviorSubject<PlaybackState>.seeded(PlaybackState());
  @override
  final mediaItem = BehaviorSubject<MediaItem?>.seeded(null);
  @override
  final queue = BehaviorSubject<List<MediaItem>>.seeded([]);
  @override
  final queueTitle = BehaviorSubject<String>.seeded("");
  @override
  final List<IndexedAudioSource> audioSources = [];

  late ShuffleOrder order;
  int? nativeIndex;
  bool shuffled = false;
  @override
  bool paused = true;
  int plays = 0;
  AudioServiceRepeatMode repeat = AudioServiceRepeatMode.none;

  @override
  List<int> get shuffleIndices => order.indices;

  @override
  int? get queueIndex => shuffled && nativeIndex != null ? shuffleIndices.indexOf(nativeIndex!) : nativeIndex;

  @override
  SequenceState get sequenceState => SequenceState(
    sequence: audioSources,
    currentIndex: nativeIndex,
    shuffleModeEnabled: shuffled,
    shuffleIndices: shuffleIndices,
    loopMode: repeat == AudioServiceRepeatMode.one ? LoopMode.one : LoopMode.off,
  );

  @override
  Duration get playbackPosition => Duration.zero;

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async => repeat = repeatMode;

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> setPitch(double pitch) async {}

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async =>
      shuffled = shuffleMode == AudioServiceShuffleMode.all;

  @override
  Future<void> shuffle() async => order.shuffle(initialIndex: nativeIndex);

  @override
  Future<void> refreshPlaybackStateAndMediaNotification() async {}

  @override
  Future<void> clearFinampQueueItems() async {
    audioSources.clear();
    nativeIndex = null;
    order.clear();
  }

  @override
  Future<Duration?> setQueueItems(
    List<FinampQueueItem> queueItems, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ShuffleOrder? shuffleOrder,
  }) async {
    order = shuffleOrder!;
    audioSources.addAll(queueItems.map(_source));
    order.clear();
    order.insert(0, audioSources.length);
    nativeIndex = initialIndex ?? 0;
    return null;
  }

  @override
  Future<bool> insertFinampQueueItemAfterCurrent(FinampQueueItem item) async {
    final current = nativeIndex;
    if (current == null) return false;
    audioSources.insert(current + 1, _source(item));
    order.insert(current + 1, 1);
    return true;
  }

  @override
  Future<void> moveFinampQueueItem(int currentIndex, int newIndex) async {
    // just_audio updates its children before notifying the shuffle order.
    audioSources.insert(newIndex, audioSources.removeAt(currentIndex));
    order.removeRange(currentIndex, currentIndex + 1);
    order.insert(newIndex, 1);
  }

  @override
  Future<void> skipToIndex(int index) async {
    nativeIndex = shuffled ? shuffleIndices[index] : index;
  }

  @override
  Future<void> play({bool disableFade = false, bool fromQueue = false}) async {
    expect(fromQueue, isTrue);
    plays++;
    paused = false;
  }

  @override
  Future<void> pause({bool disableFade = false}) async {
    paused = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QueueService service;
  late _Audio audio;

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp("finamp-song-queue-");
    Hive.init(directory.path);
    if (!Hive.isAdapterRegistered(28)) {
      Hive.registerAdapters();
      Hive.registerAdapter(ThemeModeAdapter());
      Hive.registerAdapter(ColorAdapter());
      Hive.registerAdapter(LocaleAdapter());
    }
    final settings = FinampSettings(
      downloadLocations: [],
      downloadLocationsMap: {},
      tabSortBy: {},
      tabSortOrder: {},
      homeScreenConfiguration: const FinampHomeScreenConfiguration(actions: [], sections: []),
      gridImageSize: 160,
      homeScreenImageSize: 160,
      deviceId: "song-queue-fixture",
      enablePlayon: false,
      loopMode: FinampLoopMode.one,
    );
    final settingsBox = await Hive.openBox<FinampSettings>("FinampSettings", bytes: Uint8List(0));
    await settingsBox.put("FinampSettings", settings);
    await Hive.openBox<FinampStorableQueueInfo>("Queues", bytes: Uint8List(0));
    final providers = ProviderContainer(
      overrides: [
        currentAlbumImageProvider.overrideWithValue(FinampImage.empty()),
        albumImageProvider.overrideWith(
          (ref, request) => AlbumImageInfo(null, request, Uri.file("/fixture.png"), fullQuality: true),
        ),
      ],
    );
    audio = _Audio();
    GetIt.instance
      ..registerSingleton<JellyfinApiHelper>(_Api())
      ..registerSingleton<MusicPlayerBackgroundTask>(audio)
      ..registerSingleton<DownloadsService>(_Downloads())
      ..registerSingleton<FinampUserHelper>(_User())
      ..registerSingleton<PlaybackHistoryService>(_History())
      ..registerSingleton<ProviderContainer>(providers);

    final timers = <Timer>[];
    service = runZoned(
      QueueService.new,
      zoneSpecification: ZoneSpecification(
        createPeriodicTimer: (self, parent, zone, duration, callback) {
          final timer = parent.createPeriodicTimer(zone, duration, callback);
          timers.add(timer);
          return timer;
        },
      ),
    );
    audio.order = NextUpShuffleOrder(queueService: service);
    GetIt.instance.registerSingleton(service);
    await service.performInitialQueueLoad();

    addTearDown(() async {
      for (final timer in timers) {
        timer.cancel();
      }
      providers.dispose();
      await GetIt.instance.reset();
      await Hive.close();
      await directory.delete(recursive: true);
    });
  });

  test("Play Next starts the selected song when the queue is empty", () async {
    final song = _song("selected");
    await playSongNext(song);
    expect(service.getQueue().fullQueue.map((item) => item.baseItemId), [song.id]);
    expect(audio.paused, isFalse);
  });

  test("Reopening the current song resumes it without duplicating the queue entry", () async {
    final current = _song("current");
    final next = _song("next");
    await service.startPlayback(items: [current, next], source: QueueItemSource.fromBaseItem(current));
    audio.paused = true;
    await playSongNow(current);
    await playSongNow(current);
    expect(audio.paused, isFalse);
    expect(audio.plays, 2);
    expect(service.getQueue().fullQueue.map((item) => item.baseItemId), [current.id, next.id]);
  });

  test("Play Next inserts into a paused queue and Play Now preserves its shuffled order", () async {
    final first = _song("first");
    final second = _song("second");
    final current = _song("current");
    final next = _song("next");
    final now = _song("now");
    await service.startPlayback(items: [first, second, current], source: QueueItemSource.fromBaseItem(first));
    audio.nativeIndex = 2;
    audio.paused = true;
    await service.setPlaybackOrder(FinampPlaybackOrder.shuffled, shuffleOrder: [2, 0, 1]);

    await playSongNext(next);
    expect(service.getCurrentTrack()?.baseItemId, current.id);
    expect(service.peekQueue().map((item) => item.baseItemId), [next.id, first.id, second.id]);
    expect(audio.paused, isTrue);

    await playSongNow(now);
    expect(service.getCurrentTrack()?.baseItemId, now.id);
    expect(service.peekQueue().map((item) => item.baseItemId), [next.id, first.id, second.id]);
    expect(service.getQueue().previousTracks.single.baseItemId, current.id);
    expect(service.playbackOrder, FinampPlaybackOrder.shuffled);
    expect(audio.repeat, AudioServiceRepeatMode.one);
    expect(audio.paused, isFalse);
    expect(audio.plays, 2);
  });

  test("A song added with Play Next can be moved within the shuffled Next Up list", () async {
    final current = _song("current");
    final queued = _song("queued");
    final first = _song("first");
    final second = _song("second");
    await service.startPlayback(items: [queued, current], source: QueueItemSource.fromBaseItem(queued));
    audio.nativeIndex = 1;
    audio.paused = true;
    await service.setPlaybackOrder(FinampPlaybackOrder.shuffled, shuffleOrder: [1, 0]);

    await playSongNext(second);
    await playSongNext(first);
    expect(service.getQueue().nextUp.map((item) => item.baseItemId), [first.id, second.id]);

    await service.reorderByOffset(1, 2);

    expect(service.getCurrentTrack()?.baseItemId, current.id);
    expect(service.getQueue().nextUp.map((item) => item.baseItemId), [second.id, first.id]);
    expect(service.peekQueue().map((item) => item.baseItemId), [second.id, first.id, queued.id]);
    expect(audio.paused, isTrue);
    expect(audio.shuffleIndices, [1, 2, 3, 0]);
    await service.setPlaybackOrder(FinampPlaybackOrder.linear);
    expect(service.getQueue().nextUp.map((item) => item.baseItemId), [second.id, first.id]);
    await service.reorderByOffset(2, 1);
    expect(service.getQueue().nextUp.map((item) => item.baseItemId), [first.id, second.id]);
  });
}
