import 'dart:math';

import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';
import 'package:logging/logging.dart';

import 'downloads_service.dart';
import 'finamp_settings_helper.dart';
import 'finamp_user_helper.dart';
import 'jellyfin_api_helper.dart';
import 'queue_service.dart';

enum SongMix { forYou, mostPlayed, playlists, random }

const _resultLimit = 24;
const _trackPoolLimit = 60;
const _playlistLimit = 8;
const _playlistPageSize = 40;
const _relatedPlaylistPageSize = 80;
final _logger = Logger("SongRecommendations");

final homeSongsProvider = FutureProvider.autoDispose.family<List<BaseItemDto>, SongMix>((ref, mode) async {
  final library = _watchLibrary(ref);
  if (library == null) return [];

  final variety = mode == SongMix.playlists ? Future.value(<BaseItemDto>[]) : library.randomTracks();
  final popular = switch (mode) {
    SongMix.forYou || SongMix.mostPlayed => library.mostPlayedTracks(),
    _ => Future.value(<BaseItemDto>[]),
  };
  final favorites = mode == SongMix.forYou ? library.randomTracks(onlyFavorites: true) : Future.value(<BaseItemDto>[]);
  final playlists = switch (mode) {
    SongMix.forYou || SongMix.playlists => library.playlistTracks(),
    _ => Future.value(<List<BaseItemDto>>[]),
  };

  final randomSongs = await variety;
  final topSongs = await popular;
  final favoriteSongs = await favorites;
  final playlistSongs = _roundRobin(await playlists);
  final featuredPopularIds = topSongs.take(18).map((song) => song.id).toSet();
  final mix = switch (mode) {
    SongMix.forYou => _roundRobin([favoriteSongs.take(9), topSongs.take(9), playlistSongs.take(9), randomSongs]),
    SongMix.mostPlayed => _roundRobin([
      topSongs.take(6),
      topSongs.skip(6).take(6),
      topSongs.skip(12).take(6),
      randomSongs.where((song) => !featuredPopularIds.contains(song.id)),
    ]).followedBy(topSongs.skip(18)),
    SongMix.playlists => playlistSongs,
    SongMix.random => randomSongs,
  };
  return library.finish(mix);
});

final relatedSongsProvider = FutureProvider.autoDispose.family<List<BaseItemDto>, BaseItemDto>((ref, track) async {
  final library = _watchLibrary(ref);
  if (library == null) return [];

  final playlists = library.playlistTracks(containing: track.id);
  final tracks = await library.relatedTracks(track);
  final sharedPlaylists = <BaseItemId, int>{};
  final playlistTracks = await playlists;
  for (final playlist in playlistTracks) {
    for (final song in playlist) {
      sharedPlaylists.update(song.id, (count) => count + 1, ifAbsent: () => 1);
    }
  }

  final artists = _artistKeys(track).toSet();
  final genres = _genreKeys(track).toSet();
  final seen = {track.id};
  final ranked = <(BaseItemDto, int)>[];
  for (final song in tracks.followedBy(playlistTracks.expand((playlist) => playlist))) {
    if (!_isSong(song) || !seen.add(song.id)) continue;
    final sameArtist = _artistKeys(song).any(artists.contains);
    final sameGenre = _genreKeys(song).any(genres.contains);
    final count = sharedPlaylists[song.id] ?? 0;
    final score = (sameArtist ? 8 : 0) + (sameGenre ? 4 : 0) + count * 5;
    if (score > 0) ranked.add((song, score));
  }
  ranked.shuffle(library.random);
  ranked.sort((left, right) => right.$2.compareTo(left.$2));
  if (ranked.isEmpty) {
    final fallback = await library.randomTracks();
    return library.finish(fallback.where((song) => song.id != track.id));
  }
  return library.finish(ranked.map((entry) => entry.$1));
});

Future<void> playSongNow(BaseItemDto track) => GetIt.instance<QueueService>().playSingleSong(track, immediately: true);

Future<void> playSongNext(BaseItemDto track) =>
    GetIt.instance<QueueService>().playSingleSong(track, immediately: false);

_SongLibrary? _watchLibrary(Ref ref) {
  final user = ref.watch(FinampUserHelper.finampCurrentUserProvider);
  final offline = ref.watch(finampSettingsProvider.isOffline);
  if (!offline && user == null) return null;
  final downloadedOnly = offline || ref.watch(finampSettingsProvider.downloadedRecommendationsOnly);
  final includeUnknownLibrary = downloadedOnly && ref.watch(finampSettingsProvider.showDownloadsWithUnknownLibrary);
  final library = _SongLibrary(
    user?.currentView,
    viewId: user?.currentViewId,
    downloadedOnly: downloadedOnly,
    includeUnknownLibrary: includeUnknownLibrary,
  );
  if (downloadedOnly) watchPlayableTracks(ref, library._downloads);
  return library;
}

class _SongLibrary {
  _SongLibrary(this.view, {required this.viewId, required this.downloadedOnly, required this.includeUnknownLibrary});

  final BaseItemDto? view;
  final BaseItemId? viewId;
  final bool downloadedOnly;
  final bool includeUnknownLibrary;
  final random = Random();
  (Object, StackTrace)? _failure;
  late final _api = GetIt.instance<JellyfinApiHelper>();
  late final _downloads = GetIt.instance<DownloadsService>();
  late final _downloadedTracks = _loadDownloadedTracks();
  late final _randomTracks = _loadRandomTracks();

  Future<List<T>> _read<T>(Future<List<T>?> Function() read) async {
    try {
      return await read() ?? [];
    } catch (error, stack) {
      _failure ??= (error, stack);
      _logger.fine("Could not load a recommendation source", error, stack);
      return [];
    }
  }

  List<BaseItemDto> finish(Iterable<BaseItemDto> songs) {
    final result = _uniqueSongs(songs).take(_resultLimit).toList();
    if (_failure case (final error, final stack) when result.isEmpty) {
      Error.throwWithStackTrace(error, stack);
    }
    return result;
  }

  Future<List<BaseItemDto>> _loadDownloadedTracks({bool onlyFavorites = false}) async {
    final downloads = await _read(
      () => _downloads.getAllTracks(
        onlyFavorites: onlyFavorites,
        viewFilter: viewId,
        nullableViewFilters: includeUnknownLibrary,
      ),
    );
    return downloads.map((download) => download.baseItem).nonNulls.toList();
  }

  Future<List<BaseItemDto>> randomTracks({bool onlyFavorites = false}) =>
      onlyFavorites ? _loadRandomTracks(onlyFavorites: true) : _randomTracks;

  Future<List<BaseItemDto>> _loadRandomTracks({bool onlyFavorites = false}) async {
    if (downloadedOnly) {
      final tracks = onlyFavorites ? await _loadDownloadedTracks(onlyFavorites: true) : await _downloadedTracks;
      return _shuffledSample(tracks, _trackPoolLimit);
    }
    return _read(
      () => _api.getItems(
        parentItem: view,
        includeItemTypes: "Audio",
        sortBy: "Random",
        filters: onlyFavorites ? "IsFavorite" : null,
        limit: _trackPoolLimit,
      ),
    );
  }

  Future<List<BaseItemDto>> mostPlayedTracks() async {
    final tracks = downloadedOnly
        ? await _downloadedTracks
        : await _read(
            () => _api.getItems(
              parentItem: view,
              includeItemTypes: "Audio",
              sortBy: "PlayCount",
              sortOrder: "Descending",
              limit: _trackPoolLimit,
            ),
          );
    final played = _uniqueSongs(tracks).where((song) => _playCount(song) > 0).toList();
    if (downloadedOnly) {
      played.sort((left, right) => _playCount(right).compareTo(_playCount(left)));
    }
    return _shuffledSample(played.take(_trackPoolLimit), _trackPoolLimit);
  }

  Future<List<BaseItemDto>> relatedTracks(BaseItemDto track) async {
    if (downloadedOnly) return _downloadedTracks;

    final artistIds = track.artistItems?.where((artist) => artist.id.raw.isNotEmpty).toList() ?? [];
    final albumArtistIds = track.albumArtists?.where((artist) => artist.id.raw.isNotEmpty).toList() ?? [];
    final genreIds = track.genreItems?.where((genre) => genre.id.raw.isNotEmpty).toList() ?? [];
    final requests = <Future<List<BaseItemDto>>>[
      for (final artist in (artistIds.isEmpty ? albumArtistIds : artistIds).take(2))
        _read(
          () => _api.getItems(
            parentItem: BaseItemDto(id: artist.id, name: artist.name, type: "MusicArtist"),
            libraryFilter: view?.id,
            includeItemTypes: "Audio",
            artistType: artistIds.isEmpty ? ArtistType.albumArtist : ArtistType.artist,
            sortBy: "Random",
            limit: _playlistPageSize,
          ),
        ),
      for (final genre in genreIds.take(2))
        _read(
          () => _api.getItems(
            parentItem: view,
            includeItemTypes: "Audio",
            genreFilter: genre.id,
            sortBy: "Random",
            limit: _playlistPageSize,
          ),
        ),
      // Older or incomplete metadata can have artist and genre names without IDs.
      if ((artistIds.isEmpty && albumArtistIds.isEmpty) || genreIds.isEmpty) randomTracks(),
    ];
    return (await Future.wait(requests)).expand((tracks) => tracks).toList();
  }

  Future<List<List<BaseItemDto>>> playlistTracks({BaseItemId? containing}) async {
    final playlists = downloadedOnly
        ? (await _read(
            () => _downloads.getAllCollections(includeItemTypes: [BaseItemDtoType.playlist]),
          )).map((download) => download.baseItem).nonNulls.toList()
        : await _read(
            () => _api.getItems(
              includeItemTypes: "Playlist",
              sortBy: containing == null ? "Random" : "DateCreated",
              sortOrder: containing == null ? null : "Descending",
              limit: _playlistLimit,
            ),
          );
    if (playlists.isEmpty) return [];
    if (downloadedOnly && containing == null) playlists.shuffle(random);
    // The track catalog applies the active library filter, including for cross-library playlists.
    final eligibleTracks = downloadedOnly ? {for (final track in await _downloadedTracks) track.id: track} : null;
    if (eligibleTracks?.isEmpty ?? false) return [];

    return Future.wait(
      playlists.take(_playlistLimit).map((playlist) async {
        final pageSize = containing == null ? _playlistPageSize : _relatedPlaylistPageSize;
        final tracks = downloadedOnly
            // The current song can be a remote track in a locally known playlist.
            ? await _read(() => _downloads.getCollectionTracks(playlist, playable: containing == null))
            : await _read(
                () => _api.getItems(
                  parentItem: playlist,
                  includeItemTypes: "Audio",
                  startIndex: containing == null
                      ? random.nextInt(max(1, (playlist.childCount ?? 0) - pageSize + 1))
                      : 0,
                  limit: pageSize,
                ),
              );
        if (containing != null && !tracks.any((song) => song.id == containing)) return <BaseItemDto>[];
        final eligible = eligibleTracks == null ? tracks : tracks.map((track) => eligibleTracks[track.id]).nonNulls;
        return _shuffledSample(_uniqueSongs(eligible), pageSize);
      }),
    );
  }

  List<BaseItemDto> _shuffledSample(Iterable<BaseItemDto> tracks, int limit) {
    // Keep an equally likely sample without copying the full downloaded library.
    final sample = <BaseItemDto>[];
    var count = 0;
    for (final track in tracks) {
      count++;
      if (sample.length < limit) {
        sample.add(track);
      } else {
        final index = random.nextInt(count);
        if (index < limit) sample[index] = track;
      }
    }
    return sample..shuffle(random);
  }
}

int _playCount(BaseItemDto song) => song.userData?.playCount ?? 0;

bool _isSong(BaseItemDto item) => item.type == "Audio" && item.id.raw.isNotEmpty;

Iterable<BaseItemDto> _uniqueSongs(Iterable<BaseItemDto> tracks) sync* {
  final seen = <BaseItemId>{};
  for (final track in tracks) {
    if (_isSong(track) && seen.add(track.id)) yield track;
  }
}

Iterable<BaseItemDto> _roundRobin(Iterable<Iterable<BaseItemDto>> groups) sync* {
  final iterators = groups.map((tracks) => tracks.iterator).toList();
  final seen = <BaseItemId>{};
  while (iterators.isNotEmpty) {
    for (final iterator in List.of(iterators)) {
      BaseItemDto? next;
      while (iterator.moveNext()) {
        final song = iterator.current;
        if (_isSong(song) && seen.add(song.id)) {
          next = song;
          break;
        }
      }
      if (next == null) {
        iterators.remove(iterator);
      } else {
        yield next;
      }
    }
  }
}

Iterable<String> _artistKeys(BaseItemDto track) => [
  for (final artist in [...?track.artistItems, ...?track.albumArtists])
    if (artist.id.raw.isNotEmpty) "id:${artist.id.raw}",
  ..._nameKeys([
    ...?track.artists,
    track.albumArtist,
    for (final artist in [...?track.artistItems, ...?track.albumArtists]) artist.name,
  ]),
];

Iterable<String> _genreKeys(BaseItemDto track) => [
  for (final genre in track.genreItems ?? const <NameLongIdPair>[])
    if (genre.id.raw.isNotEmpty) "id:${genre.id.raw}",
  ..._nameKeys([...?track.genres, for (final genre in track.genreItems ?? const <NameLongIdPair>[]) genre.name]),
];

Iterable<String> _nameKeys(Iterable<String?> names) => names.nonNulls
    .map((name) => name.trim().toLowerCase())
    .where((name) => name.isNotEmpty)
    .map((name) => "name:$name");
