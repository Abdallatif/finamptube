import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/services/downloads_service.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:finamp/services/finamp_user_helper.dart';
import 'package:finamp/services/jellyfin_api_helper.dart';
import 'package:finamp/services/playback_history_service.dart';
import 'package:finamp/services/song_recommendations.dart';
import 'package:finamp/services/song_search.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

final _library = BaseItemDto(id: const BaseItemId("library"), name: "Music", type: "CollectionFolder");
const _artistId = BaseItemId("artist");
const _genreId = BaseItemId("genre");

BaseItemDto _song(String name, {int plays = 0, bool artist = false, bool genre = false}) => BaseItemDto(
  id: BaseItemId(name),
  name: name,
  type: "Audio",
  artistItems: artist ? [NameIdPair(id: _artistId, name: "Artist")] : null,
  genreItems: genre ? [NameLongIdPair(id: _genreId, name: "Genre")] : null,
  userData: UserItemDataDto(playbackPositionTicks: 0, playCount: plays, isFavorite: false, played: plays > 0),
);

BaseItemDto _playlist(String name) => BaseItemDto(id: BaseItemId(name), name: name, type: "Playlist");

class _History extends Fake implements PlaybackHistoryService {
  _History(this.history);
  @override
  final List<FinampHistoryItem> history;
}

class _Api extends Fake implements JellyfinApiHelper {
  Set<BaseItemId> excluded = {};
  BaseItemDto? detail;
  @override
  Future<BaseItemDto> getItemById(BaseItemId itemId) async => detail ?? _song(itemId.raw);

  List<BaseItemDto> random = [];
  List<BaseItemDto> popular = [];
  List<BaseItemDto> artist = [];
  List<BaseItemDto> genre = [];
  List<BaseItemDto> favorites = [];
  bool failFavorites = false;
  bool failMix = false;
  Completer<List<BaseItemDto>>? pendingMix;
  List<BaseItemDto> mix = [];
  List<BaseItemDto> byId = [];
  final mixRequests = <BaseItemId>[];
  final byIdReads = <List<BaseItemId>>[];

  @override
  Future<List<BaseItemDto>?> getInstantMix(BaseItemDto parentItem, {int? limit}) async {
    mixRequests.add(parentItem.id);
    if (failMix) throw StateError("Mix unavailable");
    return pendingMix?.future ?? Future.value(mix);
  }

  @override
  Future<PlaylistInfo> getPlaylist(BaseItemId playlistId) async {
    final tracks = playlists[BaseItemDto(id: playlistId)] ?? [];
    return PlaylistInfo(itemIds: tracks.map((song) => song.id).toList());
  }

  final playlists = <BaseItemDto, List<BaseItemDto>>{};
  final requests = <({BaseItemDto? parent, String? type, int? limit})>[];

  @override
  Future<List<BaseItemDto>?> getItems({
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
    String? nameStartsWithOrGreater,
    String? nameLessThan,
    int? startIndex,
    int? limit,
  }) async {
    requests.add((parent: parentItem, type: includeItemTypes, limit: limit));
    if (itemIds != null) {
      byIdReads.add(itemIds);
      expect(libraryFilter, _library.id);
      return {
        ...byId,
        ...mix,
        ...playlists.values.expand((songs) => songs),
      }.where((song) => itemIds.contains(song.id) && !excluded.contains(song.id)).toList();
    }
    if (includeItemTypes == "Playlist") return playlists.keys.toList();
    if (parentItem?.type == "Playlist") return playlists[parentItem];
    if (parentItem?.id == _artistId) return artist;
    if (genreFilter == _genreId) return genre;
    if (sortBy == "PlayCount") return popular;
    if (filters == "IsFavorite") {
      if (failFavorites) throw StateError("Favorites unavailable");
      return favorites;
    }
    return random;
  }
}

class _Downloads extends Fake implements DownloadsService {
  _Downloads(this.tracks) {
    addTearDown(_trackChanges.close);
  }

  final List<BaseItemDto> tracks;
  final playlists = <BaseItemDto, List<BaseItemDto>>{};
  final trackLibraries = <BaseItemId, BaseItemId?>{};
  final trackStates = <BaseItemId, DownloadItemState>{};
  final playlistPlaybackFilters = <bool>[];
  final _trackChanges = StreamController<void>.broadcast(sync: true);
  BaseItemId? requestedView;
  int trackReads = 0;

  @override
  Stream<void> get playableTracksChanged => _trackChanges.stream;

  void setState(BaseItemDto track, DownloadItemState state) {
    final old = trackStates[track.id] ?? DownloadItemState.complete;
    trackStates[track.id] = state;
    if (old.isComplete != state.isComplete) _trackChanges.add(null);
  }

  @override
  Future<List<DownloadStub>> getAllTracks({
    String? nameFilter,
    BaseItemDto? relatedTo,
    BaseItemId? viewFilter,
    bool nullableViewFilters = true,
    bool onlyFavorites = false,
    BaseItemId? genreFilter,
  }) async {
    requestedView = viewFilter;
    trackReads++;
    final matches = <DownloadStub>[];
    for (final track in tracks) {
      final library = trackLibraries.containsKey(track.id) ? trackLibraries[track.id] : _library.id;
      final state = trackStates[track.id] ?? DownloadItemState.complete;
      if (!state.isComplete || (onlyFavorites && track.userData?.isFavorite != true)) continue;
      if (viewFilter != null && library != viewFilter && !(library == null && nullableViewFilters)) continue;
      matches.add(DownloadStub.fromItem(type: DownloadItemType.track, item: track));
    }
    return matches;
  }

  @override
  Future<List<DownloadStub>> getAllCollections({
    String? nameFilter,
    List<BaseItemDtoType> includeItemTypes = const [],
    BaseItemDto? relatedTo,
    bool fullyDownloaded = false,
    BaseItemId? viewFilter,
    BaseItemId? childViewFilter,
    bool nullableViewFilters = true,
    bool onlyFavorites = false,
    BaseItemDtoType? infoForType,
    ArtistType? artistType,
    BaseItemId? genreFilter,
  }) async => playlists.keys
      .map((playlist) => DownloadStub.fromItem(type: DownloadItemType.collection, item: playlist))
      .toList();

  @override
  Future<List<List<BaseItemId>>> playlistOrdersContaining(BaseItemId song) async => [
    for (final playlist in playlists.values)
      if (playlist.any((item) => item.id == song)) playlist.map((item) => item.id).toList(),
  ];

  @override
  Future<List<BaseItemDto>> getCollectionTracks(
    BaseItemDto item, {
    bool playable = true,
    BaseItemId? genreFilter,
    bool onlyFavorites = false,
  }) async {
    playlistPlaybackFilters.add(playable);
    return playlists[item] ?? [];
  }
}

FinampSettings _settings({bool offline = false, bool downloadedOnly = false, bool allowUnknownLibrary = true}) =>
    FinampSettings(
      downloadLocations: [],
      downloadLocationsMap: {},
      tabSortBy: {},
      tabSortOrder: {},
      homeScreenConfiguration: const FinampHomeScreenConfiguration(actions: [], sections: []),
      gridImageSize: 160,
      homeScreenImageSize: 160,
      deviceId: "song-recommendations-fixture",
      isOffline: offline,
      downloadedRecommendationsOnly: downloadedOnly,
      showDownloadsWithUnknownLibrary: allowUnknownLibrary,
    );

Future<ProviderContainer> _container({
  bool offline = false,
  bool signedIn = true,
  bool downloadedOnly = false,
  bool allowUnknownLibrary = true,
  Stream<FinampSettings>? settingsChanges,
}) async {
  final user = FinampUser(
    id: "user",
    publicAddress: "https://example.test",
    localAddress: "",
    preferLocalNetwork: false,
    isLocal: false,
    accessToken: "",
    serverId: "server",
    currentViewId: _library.id,
    views: {_library.id: _library},
  );
  final container = ProviderContainer(
    overrides: [
      finampSettingsProvider.overrideWith(
        (ref) =>
            settingsChanges ??
            Stream.value(
              _settings(offline: offline, downloadedOnly: downloadedOnly, allowUnknownLibrary: allowUnknownLibrary),
            ),
      ),
      FinampUserHelper.finampCurrentUserProvider.overrideWithValue(signedIn ? user : null),
    ],
  );
  addTearDown(container.dispose);
  await container.read(finampSettingsProvider.future);
  return container;
}

void main() {
  tearDown(() => GetIt.instance.reset());

  test("Most Played interleaves play history and variety without repeating a song", () async {
    final top = List.generate(18, (index) => _song("top-$index", plays: 12));
    final extra = List.generate(8, (index) => _song("extra-$index"));
    final api = _Api()
      ..popular = [...top, extra.first]
      ..random = [top.first, ...extra];
    GetIt.instance.registerSingleton<JellyfinApiHelper>(api);

    final container = await _container();
    final songs = await container.read(homeSongsProvider(SongMix.mostPlayed).future);
    expect(songs, hasLength(24));
    expect(songs.toSet(), hasLength(24));
    expect(songs.take(4).any(extra.contains), isTrue);
    expect(songs.where(top.contains), hasLength(18));
    expect(api.requests.every((request) => request.parent == _library && request.limit! <= 60), isTrue);
  });

  test("Playlists rotates between bounded pages and filters duplicate and non-audio items", () async {
    final first = [_song("a1"), _song("a2"), _song("a3")];
    final second = [_song("b1"), _song("b2")];
    final api = _Api()
      ..playlists[_playlist("first")] = [...first, first.first]
      ..playlists[_playlist("second")] = [...second, BaseItemDto(id: const BaseItemId("video"), type: "Video")];
    GetIt.instance.registerSingleton<JellyfinApiHelper>(api);

    final container = await _container();
    final songs = await container.read(homeSongsProvider(SongMix.playlists).future);
    expect(songs, unorderedEquals([...first, ...second]));
    expect(songs.take(2).where(first.contains), hasLength(1));
    expect(songs.take(2).where(second.contains), hasLength(1));
    expect(api.requests.where((request) => request.parent?.type == "Playlist"), hasLength(2));
    expect(api.requests.every((request) => request.limit != null), isTrue);
  });

  test("For You still recommends a small library when a source fails", () async {
    final top = _song("top", plays: 20);
    final fresh = _song("fresh");
    final api = _Api()
      ..popular = [top]
      ..random = [top, fresh]
      ..failFavorites = true;
    GetIt.instance.registerSingleton<JellyfinApiHelper>(api);

    final container = await _container();
    final songs = await container.read(homeSongsProvider(SongMix.forYou).future);
    expect(songs, unorderedEquals([top, fresh]));
  });

  test("Related songs rank shared artist, genre and playlist signals without repeating the current song", () async {
    final current = _song("current", artist: true, genre: true);
    final allSignals = _song("all", artist: true, genre: true);
    final sameArtist = _song("same-artist", artist: true);
    final sameGenre = _song("same-genre", genre: true);
    final samePlaylist = _song("same-playlist");
    final unrelated = _song("other");
    final api = _Api()
      ..artist = [current, allSignals, sameArtist]
      ..genre = [current, allSignals, sameGenre]
      ..playlists[_playlist("matching")..childCount = 4] = [current, allSignals, samePlaylist, samePlaylist]
      ..playlists[_playlist("unrelated")] = [unrelated];
    GetIt.instance.registerSingleton<JellyfinApiHelper>(api);

    final container = await _container();
    final songs = await container.read(relatedSongsProvider(current).future);
    expect(songs, [allSignals, sameArtist, samePlaylist, sameGenre]);
  });

  test("Resolves thin queue metadata before finding artist and genre matches", () async {
    final artist = _song("artist", artist: true);
    final genre = _song("genre", genre: true);
    final api = _Api()
      ..detail = _song("current", artist: true, genre: true)
      ..artist = [artist]
      ..genre = [genre];
    GetIt.instance.registerSingleton<JellyfinApiHelper>(api);
    final container = await _container();
    expect(await container.read(relatedSongsProvider(_song("current")).future), [artist, genre]);
  });

  test("Fetches a learned follow-up even when absent from artist, genre and server mix results", () async {
    final current = _song("current", artist: true);
    final followUp = _song("played next");
    final artist = _song("same artist", artist: true);
    final start = DateTime.utc(2026);
    FinampHistoryItem play(BaseItemDto song, int minute) => FinampHistoryItem(
      item: FinampQueueItem(
        source: QueueItemSource.fromBaseItem(song),
        item: MediaItem(
          id: "queue-$minute",
          title: song.name!,
          duration: const Duration(minutes: 3),
          extras: {"itemJson": song.toJson()},
        ),
      ),
      startTime: start.add(Duration(minutes: minute)),
      endTime: start.add(Duration(minutes: minute + 3)),
    );
    final history = _History([
      play(current, 0),
      play(followUp, 3),
      play(current, 12),
      play(followUp, 15),
      play(current, 57)..endTime = null,
    ]);
    final api = _Api()
      ..artist = [artist]
      ..byId = [followUp];
    GetIt.instance.registerSingleton<PlaybackHistoryService>(history);
    GetIt.instance.registerSingleton<JellyfinApiHelper>(api);
    final container = await _container();
    expect(await container.read(relatedSongsProvider(current).future), [followUp, artist]);
    expect(api.byIdReads.single, [followUp.id]);
  });

  test("Drops a mix entry that cannot be resolved in the active library", () async {
    final local = _song("available");
    final excluded = _song("some other library");
    final api = _Api()
      ..mix = [excluded, local]
      ..excluded = {excluded.id};
    GetIt.instance.registerSingleton<JellyfinApiHelper>(api);
    final container = await _container();
    expect(await container.read(relatedSongsProvider(_song("current")).future), [local]);
  });

  test("An empty match stays empty instead of passing off random songs as related", () async {
    final api = _Api()..random = [_song("not related", plays: 100)];
    GetIt.instance.registerSingleton<JellyfinApiHelper>(api);
    final container = await _container();
    expect(await container.read(relatedSongsProvider(_song("current")).future), isEmpty);
    expect(api.requests.where((request) => request.parent == _library), isEmpty);
  });

  test("Instant Mix gives sparse songs an ordered fallback and never repeats the seed", () async {
    final current = _song("current");
    final first = _song("first");
    final second = _song("second");
    final api = _Api()..mix = [current, first, first, second];
    GetIt.instance.registerSingleton<JellyfinApiHelper>(api);
    final container = await _container();
    expect(await container.read(relatedSongsProvider(current).future), [first, second]);
    expect(api.mixRequests, [current.id]);
    expect(api.byIdReads.single, unorderedEquals([first.id, second.id]));
  });

  test("An unavailable Instant Mix does not hide a matching performer", () async {
    final current = _song("current", artist: true);
    final other = _song("artist song", artist: true);
    GetIt.instance.registerSingleton<JellyfinApiHelper>(
      _Api()
        ..failMix = true
        ..artist = [other],
    );
    final container = await _container();
    expect(await container.read(relatedSongsProvider(current).future), [other]);
  });

  test("Online suggestions use synced playlist order beyond the old playlist and track cutoffs", () async {
    final current = _song("current", artist: true);
    final next = _song("next");
    final sameArtist = _song("other artist track", artist: true);
    final previous = _song("previous");
    final downloads = _Downloads([]);
    for (var i = 0; i < 10; i++) {
      downloads.playlists[_playlist("unrelated-$i")] = [_song("skip-$i")];
    }
    final longPlaylist = [...List.generate(130, (i) => _song("distant-$i")), previous, current, next];
    downloads.playlists[_playlist("concert")] = longPlaylist;
    final api = _Api()
      ..byId = longPlaylist
      ..artist = [sameArtist];
    GetIt.instance.registerSingleton<JellyfinApiHelper>(api);
    GetIt.instance.registerSingleton<DownloadsService>(downloads);
    final container = await _container();
    final result = await container.read(relatedSongsProvider(current).future);
    expect(result.take(3), [next, sameArtist, previous]);
    expect(result, hasLength(24));
    expect(api.byIdReads.single, hasLength(80));
    expect(api.requests.where((request) => request.type == "Playlist"), isEmpty);
    expect(downloads.trackReads, 0);
  });

  test("An unsynced long playlist uses ordered IDs without walking every server page", () async {
    final current = _song("current");
    final next = _song("next");
    final playlist = _playlist("server")..childCount = 102;
    final api = _Api()..playlists[playlist] = [...List.generate(100, (i) => _song("distant-$i")), current, next];
    GetIt.instance.registerSingleton<JellyfinApiHelper>(api);
    final container = await _container();
    final result = await container.read(relatedSongsProvider(current).future);
    expect(result.first, next);
    expect(api.requests.where((request) => request.parent == playlist), isEmpty);
    expect(api.byIdReads.single, hasLength(80));
  });

  test("Downloaded-only scoring keeps the original distance around an unavailable song", () async {
    final current = _song("current", artist: true);
    final nextPlayable = _song("after missing track");
    final sameArtist = _song("same artist", artist: true);
    final downloads = _Downloads([sameArtist, nextPlayable])
      ..playlists[_playlist("ordered")] = [current, _song("missing"), nextPlayable];
    final api = _Api()..mix = [_song("remote")];
    GetIt.instance.registerSingleton<DownloadsService>(downloads);
    GetIt.instance.registerSingleton<JellyfinApiHelper>(api);
    final container = await _container(downloadedOnly: true);
    expect(await container.read(relatedSongsProvider(current).future), [sameArtist, nextPlayable]);
    expect(api.requests, isEmpty);
    expect(api.mixRequests, isEmpty);
  });

  test("Offline search finds downloaded Arabic titles even without a current library", () async {
    final track = _song("حبيبي");
    final downloads = _Downloads([track]);
    GetIt.instance.registerSingleton<DownloadsService>(downloads);
    final container = await _container(offline: true, signedIn: false);
    final results = container.listen(songSearchProvider("7abibi"), (_, _) {});
    await container.read(songSearchCatalogProvider.future);
    expect(results.read().requireValue, [track]);
    expect(downloads.requestedView, isNull);
  });

  test("Offline recommendations use track and playable playlist downloads", () async {
    final current = _song("downloaded-current", artist: true);
    final matching = _song("downloaded-match", artist: true, plays: 10);
    final downloads = _Downloads([current, matching])..playlists[_playlist("offline")] = [matching];
    GetIt.instance.registerSingleton<DownloadsService>(downloads);

    final container = await _container(offline: true);
    expect(await container.read(homeSongsProvider(SongMix.mostPlayed).future), [matching, current]);
    expect(await container.read(homeSongsProvider(SongMix.playlists).future), [matching]);
    expect(await container.read(relatedSongsProvider(current).future), [matching]);
    expect(downloads.requestedView, _library.id);
    expect(downloads.playlistPlaybackFilters, contains(true));
  });

  test(
    "Downloaded recommendations scope every mix and related songs to playable library tracks while online",
    () async {
      final current = _song("streaming");
      final local = _song("downloaded", plays: 10);
      final replacing = _song("existing-file-awaiting-redownload");
      final unrelated = _song("not-in-playlist");
      final otherLibrary = _song("downloaded-in-other-library");
      final unknownLibrary = _song("downloaded-in-unknown-library");
      final queued = _song("queued");
      final downloading = _song("downloading");
      final metadataOnly = _song("metadata-only");
      final downloads =
          _Downloads([local, replacing, unrelated, otherLibrary, unknownLibrary, queued, downloading, metadataOnly])
            ..trackLibraries[otherLibrary.id] = const BaseItemId("other-library")
            ..trackLibraries[unknownLibrary.id] = null
            ..trackStates[replacing.id] = DownloadItemState.needsRedownloadComplete
            ..trackStates[queued.id] = DownloadItemState.enqueued
            ..trackStates[downloading.id] = DownloadItemState.downloading
            ..trackStates[metadataOnly.id] = DownloadItemState.notDownloaded
            ..playlists[_playlist("mixed-library")] = [
              current,
              local,
              local,
              replacing,
              otherLibrary,
              unknownLibrary,
              queued,
              downloading,
              metadataOnly,
            ];
      final api = _Api()..random = [current];
      GetIt.instance.registerSingleton<JellyfinApiHelper>(api);
      GetIt.instance.registerSingleton<DownloadsService>(downloads);

      final container = await _container(downloadedOnly: true, allowUnknownLibrary: false);
      for (final mix in SongMix.values) {
        final songs = await container.read(homeSongsProvider(mix).future);
        expect(songs, unorderedEquals([local, replacing, if (mix != SongMix.playlists) unrelated]), reason: mix.name);
      }
      expect(await container.read(relatedSongsProvider(current).future), unorderedEquals([local, replacing]));
      expect(downloads.requestedView, _library.id);
      expect(api.requests, isEmpty);
    },
  );

  test("Switching to downloaded-only drops pending server results before fetching any more tracks", () async {
    final current = _song("playing", artist: true);
    final local = _song("local", artist: true);
    final pending = Completer<List<BaseItemDto>>();
    final api = _Api()..pendingMix = pending;
    final settings = StreamController<FinampSettings>(sync: true);
    addTearDown(settings.close);
    settings.add(_settings());
    GetIt.instance.registerSingleton<JellyfinApiHelper>(api);
    GetIt.instance.registerSingleton<DownloadsService>(_Downloads([local]));
    final container = await _container(settingsChanges: settings.stream);
    final provider = relatedSongsProvider(current);
    container.listen(provider, (_, _) {});
    await container.pump();
    expect(api.mixRequests, [current.id]);
    settings.add(_settings(downloadedOnly: true));
    await container.pump();
    expect(await container.read(provider.future), [local]);

    pending.complete([_song("late server response")]);
    await container.pump();
    expect(api.byIdReads, isEmpty);
    expect(await container.read(provider.future), [local]);
  });

  test("Changing the downloaded recommendation setting updates active Home and related results", () async {
    final current = _song("current", artist: true);
    final remote = _song("remote", artist: true);
    final local = _song("downloaded", artist: true);
    final downloads = _Downloads([local])..trackLibraries[local.id] = null;
    final api = _Api()
      ..random = [remote]
      ..artist = [remote];
    final settings = StreamController<FinampSettings>(sync: true);
    addTearDown(settings.close);
    settings.add(_settings());
    GetIt.instance.registerSingleton<JellyfinApiHelper>(api);
    GetIt.instance.registerSingleton<DownloadsService>(downloads);

    final container = await _container(settingsChanges: settings.stream);
    final home = homeSongsProvider(SongMix.random);
    final related = relatedSongsProvider(current);
    container.listen(home, (_, _) {});
    container.listen(related, (_, _) {});
    expect(await container.read(home.future), [remote]);
    expect(await container.read(related.future), [remote]);

    api.requests.clear();
    settings.add(_settings(downloadedOnly: true));
    await container.pump();
    expect(await container.read(home.future), [local]);
    expect(await container.read(related.future), [local]);
    expect(api.requests, isEmpty);

    settings.add(_settings());
    await container.pump();
    expect(await container.read(home.future), [remote]);
    expect(await container.read(related.future), [remote]);
    expect(api.requests, isNotEmpty);
  });

  test(
    "Active downloaded recommendations update on completion and removal without reloading pending changes",
    () async {
      final current = _song("current", artist: true);
      final first = _song("already-downloaded", artist: true);
      final second = _song("new-download", artist: true);
      final downloads = _Downloads([first, second])..trackStates[second.id] = DownloadItemState.enqueued;
      GetIt.instance.registerSingleton<DownloadsService>(downloads);

      final container = await _container(downloadedOnly: true);
      final home = homeSongsProvider(SongMix.random);
      final related = relatedSongsProvider(current);
      container.listen(home, (_, _) {});
      container.listen(related, (_, _) {});
      expect(await container.read(home.future), [first]);
      expect(await container.read(related.future), [first]);

      final initialTrackReads = downloads.trackReads;
      downloads.setState(second, DownloadItemState.downloading);
      await container.pump();
      expect(downloads.trackReads, initialTrackReads);

      downloads.setState(second, DownloadItemState.complete);
      await container.pump();
      expect(await container.read(home.future), unorderedEquals([first, second]));
      expect(await container.read(related.future), unorderedEquals([first, second]));

      downloads.setState(first, DownloadItemState.notDownloaded);
      await container.pump();
      expect(await container.read(home.future), [second]);
      expect(await container.read(related.future), [second]);
    },
  );
}
