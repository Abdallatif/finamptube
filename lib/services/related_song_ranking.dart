import 'dart:math';

import 'package:diacritic/diacritic.dart';

import '../models/jellyfin_models.dart';

/// Count each playlist once per song, even when either track occurs twice.
/// Keep the best neighborhood across playlists and reward independent matches.
Map<BaseItemId, int> playlistAffinity(BaseItemId seed, Iterable<List<BaseItemId>> orders) {
  final counts = <BaseItemId, int>{};
  final best = <BaseItemId, int>{};
  for (final order in orders) {
    if (!order.contains(seed)) continue;
    final membership = order.length <= 80 ? 13 : 7;
    for (final id in order.toSet()) {
      if (id == seed || id.raw.isEmpty) continue;
      counts[id] = (counts[id] ?? 0) + 1;
      best[id] = max(best[id] ?? 0, membership);
    }
    for (var i = 0; i < order.length; i++) {
      if (order[i] != seed) continue;
      for (final (offset, bonus) in const [(-2, 5), (-1, 10), (1, 32), (2, 12), (3, 6)]) {
        final index = i + offset;
        if (index < 0 || index >= order.length) continue;
        final id = order[index];
        if (counts.containsKey(id)) best[id] = max(best[id]!, membership + bonus);
      }
    }
  }
  return {for (final id in counts.keys) id: best[id]! + 12 * min(3, counts[id]! - 1)};
}

/// Rank the union of the sources. Personal popularity can break a close match,
/// but cannot make an unrelated track eligible on its own.
List<BaseItemDto> rankRelatedSongs({
  required BaseItemDto current,
  required Iterable<BaseItemDto> candidates,
  required Map<BaseItemId, int> playlists,
  required Map<BaseItemId, int> following,
  required Set<BaseItemId> recent,
  required List<BaseItemDto> instantMix,
  required int limit,
}) {
  final seed = _Metadata(current);
  final serverOrder = <BaseItemId, int>{};
  for (final track in instantMix) {
    if (track.id != current.id) serverOrder.putIfAbsent(track.id, () => serverOrder.length);
  }

  final seen = {current.id};
  final ranked = <({BaseItemDto track, _Metadata meta, int score})>[];
  for (final track in candidates) {
    if (track.type != 'Audio' || track.id.raw.isEmpty || !seen.add(track.id)) continue;
    final meta = _Metadata(track);
    final plays = following[track.id] ?? 0;
    final genres = max(seed.genres.intersection(meta.genres).length, seed.genreIds.intersection(meta.genreIds).length);
    final tags = seed.tags.intersection(meta.tags).length;
    final artist = meta.artists.any(seed.artists.contains);
    final lead = meta.lead.any(seed.lead.contains);
    var score = playlists[track.id] ?? 0;
    if (serverOrder[track.id] case final position?) score += max(5, 17 - position ~/ 3);
    if (plays > 0) score += 30 + 25 * min(2, plays - 1);
    if (artist) score += lead ? 32 : 22;
    if (genres > 0) score += 10 + 7 * min(2, genres - 1);
    if (tags > 0) score += 6 * min(3, tags);
    if (score == 0) continue;

    if (track.userData?.isFavorite ?? false) score += 4;
    score += min(4, track.userData?.playCount ?? 0);
    if (recent.contains(track.id)) score ~/= 5;
    ranked.add((track: track, meta: meta, score: score));
  }

  // Refresh can rotate equally relevant alternatives, including offline.
  // Distinct scores and Jellyfin's own order always take precedence.
  ranked.shuffle();
  ranked.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    if (byScore != 0) return byScore;
    final aIndex = serverOrder[a.track.id] ?? serverOrder.length;
    final bIndex = serverOrder[b.track.id] ?? serverOrder.length;
    return aIndex.compareTo(bIndex);
  });

  // Make space for other closely related artists without filling a quota
  // with weak matches. Keep the strongest version of a recording.
  final recordings = {...seed.recordings};
  final artists = <String, int>{};
  final results = <BaseItemDto>[];
  while (results.length < limit && ranked.isNotEmpty) {
    var winner = 0;
    int? best;
    for (var i = 0; i < ranked.length; i++) {
      final candidate = ranked[i];
      if (best != null && candidate.score <= best) break;
      final repeats = artists[candidate.meta.lead.firstOrNull] ?? 0;
      final adjusted = candidate.score - (repeats - 1).clamp(0, 3) * 10;
      if (best == null || adjusted > best) {
        best = adjusted;
        winner = i;
      }
    }
    final chosen = ranked.removeAt(winner);
    if (chosen.meta.recordings.any(recordings.contains)) continue;
    recordings.addAll(chosen.meta.recordings);
    if (chosen.meta.lead.firstOrNull case final artist?) {
      artists[artist] = (artists[artist] ?? 0) + 1;
    }
    results.add(chosen.track);
  }
  return results;
}

final _marks = RegExp(r'[\u0640\u064B-\u065F\u0670]');
String _normalize(String? value) => removeDiacritics((value ?? '').trim().toLowerCase()).replaceAll(_marks, '');

const _genericArtists = {
  'various artists',
  'various',
  'unknown artist',
  'unknown',
  'va',
  'فنانين متنوعين',
  'فنان غير معروف',
};

class _Metadata {
  _Metadata(BaseItemDto song) {
    // Compilation credits are only a fallback when performer credits are absent.
    void addArtists(List<NameIdPair>? items, List<String>? names) {
      for (final pair in items ?? const <NameIdPair>[]) {
        final name = _normalize(pair.name);
        if (_genericArtists.contains(name)) continue;
        final keys = {if (name.isNotEmpty) name, if (pair.id.raw.isNotEmpty) 'id:${pair.id.raw}'};
        if (lead.isEmpty) lead.addAll(keys);
        artists.addAll(keys);
      }
      for (final name in (names ?? const <String>[]).map(_normalize)) {
        if (name.isEmpty || _genericArtists.contains(name)) continue;
        if (lead.isEmpty) lead.add(name);
        artists.add(name);
      }
    }

    addArtists(song.artistItems, song.artists);
    if (artists.isEmpty) addArtists(song.albumArtists, [?song.albumArtist]);
    for (final genre in song.genreItems ?? const <NameLongIdPair>[]) {
      if (genre.id.raw.isNotEmpty) genreIds.add(genre.id);
      genres.add(_normalize(genre.name));
    }
    genres.addAll((song.genres ?? const <String>[]).map(_normalize));
    genres.removeAll(const {'', 'unknown', 'unknown genre', 'other', 'music'});
    tags.addAll((song.tags ?? const <String>[]).map(_normalize));
    tags.remove('');

    final recording = song.providerIds?['MusicBrainzTrack'];
    if (recording is String && recording.isNotEmpty) recordings.add('mb:$recording');
    final title = _normalize(song.name);
    if (title.isNotEmpty) recordings.addAll(lead.map((key) => '$key\u0000$title'));
  }

  final artists = <String>{};
  final lead = <String>{};
  final genres = <String>{};
  final genreIds = <BaseItemId>{};
  final tags = <String>{};
  final recordings = <String>{};
}
