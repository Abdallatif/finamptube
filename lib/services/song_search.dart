import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';

import '../models/finamp_models.dart';
import '../models/jellyfin_models.dart';
import 'downloads_service.dart';
import 'finamp_settings_helper.dart';
import 'finamp_user_helper.dart';
import 'jellyfin_api_helper.dart';
import 'song_search_matching.dart';

/// Build the catalog independently of query text so typing never starts a new
/// set of server requests. Closing search puts a short limit on unfinished work.
final songSearchCatalogProvider = StreamProvider.autoDispose<({SongSearchIndex index, bool complete})>((ref) async* {
  final (_, userId, libraryId) = ref.watch(
    FinampUserHelper.finampCurrentUserProvider.select((user) => (user?.serverId, user?.id, user?.currentViewId)),
  );
  final isOffline = ref.watch(finampSettingsProvider.isOffline);
  final index = SongSearchIndex();
  final cache = ref.keepAlive();
  var cancelled = false;
  var complete = false;
  Timer? expiry;
  ref.onCancel(() {
    expiry = Timer(complete ? const Duration(minutes: 3) : const Duration(seconds: 1), cache.close);
  });
  ref.onResume(() => expiry?.cancel());
  ref.onDispose(() {
    cancelled = true;
    expiry?.cancel();
  });

  if (isOffline) {
    final downloads = GetIt.instance<DownloadsService>();
    final allowUnknownLibrary = ref.watch(finampSettingsProvider.showDownloadsWithUnknownLibrary);
    _watchDownloadedTracks(ref, downloads);
    final tracks = await downloads.getAllTracks(viewFilter: libraryId, nullableViewFilters: allowUnknownLibrary);
    if (cancelled) return;
    index.addAll(tracks.map((track) => track.baseItem).nonNulls);
    complete = true;
    yield (index: index, complete: true);
    return;
  }

  if (userId == null || libraryId == null) {
    cache.close();
    yield (index: index, complete: true);
    return;
  }

  final api = GetIt.instance<JellyfinApiHelper>();
  const pageSize = 500;
  var offset = 0;
  try {
    while (!cancelled && !complete) {
      final page = await api.getItemsWithTotalRecordCount(
        parentItem: BaseItemDto(id: libraryId),
        includeItemTypes: BaseItemDtoType.track.jellyfinName,
        fields: 'ParentId,Genres',
        sortBy: 'SortName',
        recursive: true,
        startIndex: offset,
        limit: pageSize,
      );
      if (cancelled) return;
      final tracks = page.items ?? const <BaseItemDto>[];
      index.addAll(tracks);
      offset += tracks.length;
      complete = tracks.isEmpty || offset >= page.totalRecordCount;
      yield (index: index, complete: complete);
    }
  } catch (_) {
    if (!cancelled) cache.close();
    rethrow;
  }
});

void _watchDownloadedTracks(Ref ref, DownloadsService downloads) {
  (int?, int?) playableCounts(Map<DownloadItemState, int> states) =>
      (states[DownloadItemState.complete], states[DownloadItemState.needsRedownloadComplete]);

  var lastCounts = playableCounts(downloads.downloadStatuses);
  final statusChanges = downloads.downloadStatusesStream.listen((states) {
    final nextCounts = playableCounts(states);
    if (lastCounts != nextCounts) {
      lastCounts = nextCounts;
      ref.invalidateSelf();
    }
  });
  final deletions = downloads.offlineDeletesStream.listen((_) => ref.invalidateSelf());
  ref.onDispose(() {
    unawaited(statusChanges.cancel());
    unawaited(deletions.cancel());
  });
}

final songSearchProvider = NotifierProvider.autoDispose
    .family<_SongSearchResults, AsyncValue<List<BaseItemDto>>, String>(_SongSearchResults.new);

class _SongSearchResults extends AutoDisposeFamilyNotifier<AsyncValue<List<BaseItemDto>>, String> {
  SongSearchMatches? _matches;

  @override
  AsyncValue<List<BaseItemDto>> build(String query) {
    if (query.trim().isEmpty) return const AsyncData([]);

    final catalog = ref.watch(songSearchCatalogProvider);
    if (catalog.isLoading) return const AsyncLoading();
    if (catalog.hasError) return AsyncError(catalog.error!, catalog.stackTrace!);

    final update = catalog.requireValue;
    if (_matches?.index != update.index) _matches = SongSearchMatches(update.index, query);
    final results = _matches!.results;

    if (!update.complete) {
      const loading = AsyncLoading<List<BaseItemDto>>();
      return results.isEmpty ? loading : loading.copyWithPrevious(AsyncData(results));
    }
    return AsyncData(results);
  }
}
