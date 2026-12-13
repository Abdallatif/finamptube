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
import 'playback_history_service.dart';
import 'queue_service.dart';
import 'related_song_ranking.dart';
import 'song_transitions.dart';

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

  return library.relatedSongs(track);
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
  ref.onDispose(() => library._cancelled = true);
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
  bool _cancelled = false;
  late final _api = GetIt.instance<JellyfinApiHelper>();
  late final _downloads = GetIt.instance<DownloadsService>();
  late final _downloadedTracks = _loadDownloadedTracks();
  late final _randomTracks = _loadRandomTracks();

  Future<List<T>> _read<T>(Future<List<T>?> Function() read) async {
    // A track, account or offline-mode change can invalidate a pending lookup.
    if (_cancelled) return [];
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

  Future<List<BaseItemDto>> relatedSongs(BaseItemDto track) async {
    final history = GetIt.instance.isRegistered<PlaybackHistoryService>()
        ? GetIt.instance<PlaybackHistoryService>().history
        : const <FinampHistoryItem>[];
    final transitions = songTransitions(track.id, history);
    final orders = _playlistOrders(track.id);
    final instantMix = downloadedOnly
        ? Future.value(<BaseItemDto>[])
        : _read(() => _api.getInstantMix(track, limit: _playlistPageSize));
    // Tracks opened from a mix or an older queue may lack credits and genres.
    final seed = await _resolveSeed(track);
    final tracks = downloadedOnly ? _downloadedTracks : _relatedTracks(seed);
    final playlists = playlistAffinity(track.id, await orders);
    final mix = await instantMix;
    final pool = await tracks;
    if (_cancelled) return [];

    if (!downloadedOnly) {
      // Get the actual songs by ID, even when they did not make a top artist
      // or genre page. One bounded request also fills sparse Instant Mix DTOs.
      final neighbors = playlists.keys.toList()..sort((a, b) => playlists[b]!.compareTo(playlists[a]!));
      final missing = {
        ...transitions.following.keys,
        ...neighbors.take(_relatedPlaylistPageSize),
        for (final song in mix) song.id,
      }..removeAll([track.id, for (final song in pool) song.id]);
      if (missing.isNotEmpty) {
        final songs = await _read(
          () => _api.getItems(libraryFilter: viewId, includeItemTypes: "Audio", itemIds: missing.take(160).toList()),
        );
        pool.addAll(songs);
      }
    }

    final ranked = rankRelatedSongs(
      current: seed,
      candidates: pool,
      playlists: playlists,
      following: transitions.following,
      recent: transitions.recent,
      instantMix: mix,
      limit: _resultLimit,
    );
    return finish(ranked);
  }

  Future<BaseItemDto> _resolveSeed(BaseItemDto track) async {
    if ((track.artistItems?.isNotEmpty ?? false) || (track.genreItems?.isNotEmpty ?? false)) return track;
    if (downloadedOnly) {
      return (await _downloadedTracks).where((song) => song.id == track.id).firstOrNull ?? track;
    }
    try {
      final full = await _api.getItemById(track.id);
      if (_isSong(full) && full.id == track.id) return full;
    } catch (error) {
      _logger.fine("Using the queue's song metadata", error);
    }
    return track;
  }

  Future<List<BaseItemDto>> _relatedTracks(BaseItemDto track) async {
    final artistIds = track.artistItems?.where((artist) => artist.id.raw.isNotEmpty).toList() ?? [];
    final albumArtistIds = track.albumArtists?.where((artist) => artist.id.raw.isNotEmpty).toList() ?? [];
    final genreIds = track.genreItems?.where((genre) => genre.id.raw.isNotEmpty) ?? [];
    final artistName = track.artists?.firstOrNull ?? track.artistItems?.firstOrNull?.name ?? track.albumArtist;
    final requests = <Future<List<BaseItemDto>>>[
      for (final artist in (artistIds.isEmpty ? albumArtistIds : artistIds).take(2))
        _read(
          () => _api.getItems(
            parentItem: BaseItemDto(id: artist.id, name: artist.name, type: "MusicArtist"),
            libraryFilter: viewId,
            includeItemTypes: "Audio",
            artistType: artistIds.isEmpty ? ArtistType.albumArtist : ArtistType.artist,
            sortBy: "PlayCount",
            sortOrder: "Descending",
            limit: _playlistPageSize,
          ),
        ),
      if (artistIds.isEmpty && artistName != null && artistName.trim().isNotEmpty)
        _read(
          () => _api.getItems(
            parentItem: view,
            includeItemTypes: "Audio",
            searchTerm: artistName,
            limit: _playlistPageSize,
          ),
        ),
      for (final genre in genreIds.take(2))
        _read(
          () => _api.getItems(
            parentItem: view,
            includeItemTypes: "Audio",
            genreFilter: genre.id,
            sortBy: "PlayCount",
            sortOrder: "Descending",
            limit: _playlistPageSize,
          ),
        ),
    ];
    return (await Future.wait(requests)).expand((tracks) => tracks).toList();
  }

  Future<List<List<BaseItemId>>> _playlistOrders(BaseItemId seed) async {
    if (GetIt.instance.isRegistered<DownloadsService>()) {
      final local = await _read(() => _downloads.playlistOrdersContaining(seed));
      if (local.isNotEmpty || downloadedOnly || _cancelled) return local;
    }

    // Sync may still be running or disabled. Prioritize the queue's source
    // even when it is older than the most recently created playlists.
    final current = GetIt.instance.isRegistered<QueueService>()
        ? GetIt.instance<QueueService>().getCurrentTrack()
        : null;
    final source = current?.source;
    final playlists = <BaseItemDto>{
      if (source?.type == QueueItemSourceType.playlist && current?.baseItemId == seed)
        BaseItemDto(id: BaseItemId(source!.id), type: "Playlist", childCount: source.item?.childCount),
      ...await _read(
        () => _api.getItems(
          includeItemTypes: "Playlist",
          sortBy: "DateCreated",
          sortOrder: "Descending",
          limit: _playlistLimit,
        ),
      ),
    };
    if (_cancelled) return [];
    return Future.wait(
      playlists.take(_playlistLimit).map((playlist) async {
        // Long playlists expose ordered IDs without paging through their audio metadata.
        if (playlist.childCount == null || playlist.childCount! > _relatedPlaylistPageSize) {
          try {
            final ids = (await _api.getPlaylist(playlist.id)).itemIds;
            if (ids != null && ids.isNotEmpty) return ids;
          } catch (error) {
            _logger.fine("Playlist IDs unavailable, trying playlist items", error);
          }
        }
        final songs = await _read(
          () => _api.getItems(parentItem: playlist, includeItemTypes: "Audio", limit: _relatedPlaylistPageSize),
        );
        return songs.map((song) => song.id).toList();
      }),
    );
  }

  Future<List<List<BaseItemDto>>> playlistTracks() async {
    final playlists = downloadedOnly
        ? (await _read(
            () => _downloads.getAllCollections(includeItemTypes: [BaseItemDtoType.playlist]),
          )).map((download) => download.baseItem).nonNulls.toList()
        : await _read(() => _api.getItems(includeItemTypes: "Playlist", sortBy: "Random", limit: _playlistLimit));
    if (playlists.isEmpty) return [];
    if (downloadedOnly) playlists.shuffle(random);
    // The track catalog applies the active library filter, including for cross-library playlists.
    final eligibleTracks = downloadedOnly ? {for (final track in await _downloadedTracks) track.id: track} : null;
    if (eligibleTracks?.isEmpty ?? false) return [];

    return Future.wait(
      playlists.take(_playlistLimit).map((playlist) async {
        const pageSize = _playlistPageSize;
        final tracks = downloadedOnly
            ? await _read(() => _downloads.getCollectionTracks(playlist))
            : await _read(
                () => _api.getItems(
                  parentItem: playlist,
                  includeItemTypes: "Audio",
                  startIndex: random.nextInt(max(1, (playlist.childCount ?? 0) - pageSize + 1)),
                  limit: pageSize,
                ),
              );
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
