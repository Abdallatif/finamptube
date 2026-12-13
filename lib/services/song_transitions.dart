import '../models/finamp_models.dart';
import '../models/jellyfin_models.dart';

const _maxTransitionGap = Duration(minutes: 2);
const _recentWindow = Duration(minutes: 30);
const _recentLimit = 5;
const _meaningfulListen = Duration(seconds: 30);

/// Counts plays of [current] followed by a different song in chronological [history].
/// Recent songs come from the window ending at the latest entry's end or start time.
({Map<BaseItemId, int> following, Set<BaseItemId> recent}) songTransitions(
  BaseItemId current,
  List<FinampHistoryItem> history,
) {
  final following = <BaseItemId, int>{};
  final recent = <BaseItemId>{};
  if (current.raw.isEmpty || history.isEmpty) return (following: following, recent: recent);

  for (var index = 0; index + 1 < history.length; index++) {
    final play = history[index];
    final end = play.endTime;
    if (end == null || _songId(play) != current || !_listened(play, through: true)) continue;

    final next = history[index + 1];
    final gap = next.startTime.difference(end);
    if (gap.isNegative || gap > _maxTransitionGap) continue;

    final nextId = _songId(next);
    if (nextId != null && nextId != current && _listened(next)) {
      following.update(nextId, (count) => count + 1, ifAbsent: () => 1);
    }
  }

  final latest = history.last;
  final cutoff = (latest.endTime ?? latest.startTime).subtract(_recentWindow);
  for (final play in history.reversed) {
    final end = play.endTime;
    if (end != null && !end.isBefore(cutoff) && _listened(play)) {
      final id = _songId(play);
      if (id != null && id != current) recent.add(id);
      if (recent.length == _recentLimit) break;
    }
    if (play.startTime.isBefore(cutoff)) break;
  }

  return (following: following, recent: recent);
}

Map<Object?, Object?>? _itemJson(FinampHistoryItem play) {
  final json = play.item.item.extras?["itemJson"];
  return json is Map<Object?, Object?> ? json : null;
}

BaseItemId? _songId(FinampHistoryItem play) {
  final json = _itemJson(play);
  final id = json?["Id"];
  final type = json?["Type"];
  if (id is! String || id.isEmpty || (type != null && type != BaseItemDtoType.track.jellyfinName)) return null;
  return BaseItemId(id);
}

bool _listened(FinampHistoryItem play, {bool through = false}) {
  final end = play.endTime;
  if (end == null) return false;
  final elapsed = end.difference(play.startTime);
  if (elapsed <= Duration.zero) return false;

  final ticks = _itemJson(play)?["RunTimeTicks"];
  final duration = ticks is int && ticks >= 10 ? Duration(microseconds: ticks ~/ 10) : play.item.item.duration;
  if (duration == null || duration <= Duration.zero) return elapsed >= _meaningfulListen;

  // History can record the end at the following track's start after a long pause.
  if (elapsed > duration + _maxTransitionGap) return false;
  if (through) return elapsed >= duration * 0.9;
  return elapsed >= _meaningfulListen || elapsed >= duration * 0.2;
}
