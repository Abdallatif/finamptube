import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/services/downloads_service.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:finamp/services/finamp_user_helper.dart';
import 'package:finamp/services/jellyfin_api_helper.dart';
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

class _Api extends Fake implements JellyfinApiHelper {
  List<BaseItemDto> random = [];
  List<BaseItemDto> popular = [];
  List<BaseItemDto> artist = [];
  List<BaseItemDto> genre = [];
  List<BaseItemDto> favorites = [];
  bool failFavorites = false;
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
  _Downloads(this.tracks);

  final List<BaseItemDto> tracks;
  final playlists = <BaseItemDto, List<BaseItemDto>>{};
  BaseItemId? requestedView;
  bool? playablePlaylists;

  @override
  final Map<DownloadItemState, int> downloadStatuses = {};
  @override
  final Stream<Map<DownloadItemState, int>> downloadStatusesStream = const Stream.empty();
  @override
  final Stream<void> offlineDeletesStream = const Stream.empty();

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
    return tracks.map((track) => DownloadStub.fromItem(type: DownloadItemType.track, item: track)).toList();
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
  Future<List<BaseItemDto>> getCollectionTracks(
    BaseItemDto item, {
    bool playable = true,
    BaseItemId? genreFilter,
    bool onlyFavorites = false,
  }) async {
    playablePlaylists = playable;
    return playlists[item] ?? [];
  }
}

Future<ProviderContainer> _container({bool offline = false, bool signedIn = true}) async {
  final settings = FinampSettings(
    downloadLocations: [],
    downloadLocationsMap: {},
    tabSortBy: {},
    tabSortOrder: {},
    homeScreenConfiguration: const FinampHomeScreenConfiguration(actions: [], sections: []),
    gridImageSize: 160,
    homeScreenImageSize: 160,
    deviceId: "song-recommendations-fixture",
    isOffline: offline,
  );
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
      finampSettingsProvider.overrideWith((ref) => Stream.value(settings)),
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
      ..playlists[_playlist("matching")] = [current, allSignals, samePlaylist, samePlaylist]
      ..playlists[_playlist("unrelated")] = [unrelated];
    GetIt.instance.registerSingleton<JellyfinApiHelper>(api);

    final container = await _container();
    final songs = await container.read(relatedSongsProvider(current).future);
    expect(songs, [allSignals, sameArtist, samePlaylist, sameGenre]);
  });

  test("Related falls back to unique random songs when the selected song has no matches", () async {
    final current = _song("current");
    final other = _song("other");
    final api = _Api()..random = [current, other, other];
    GetIt.instance.registerSingleton<JellyfinApiHelper>(api);

    final container = await _container();
    expect(await container.read(relatedSongsProvider(current).future), [other]);
    expect(api.requests.where((request) => request.parent == _library), hasLength(1));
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
    expect(downloads.playablePlaylists, isTrue);
  });
}
