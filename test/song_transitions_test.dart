import 'package:audio_service/audio_service.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/services/song_transitions.dart';
import 'package:flutter_test/flutter_test.dart';

const _current = BaseItemId("current");
final _start = DateTime.utc(2026, 1, 1);

FinampHistoryItem _play(
  String id,
  int start, {
  int? listened = 120,
  int? runtime = 120,
  String? type = "Audio",
  bool hasJson = true,
  Object? runtimeTicks,
}) => FinampHistoryItem(
  item: FinampQueueItem(
    source: const QueueItemSource.rawId(
      type: QueueItemSourceType.queue,
      name: QueueItemSourceName(type: QueueItemSourceNameType.queue),
      id: "queue",
    ),
    item: MediaItem(
      id: "media-$id",
      title: id,
      duration: runtime == null ? null : Duration(seconds: runtime),
      extras: hasJson
          ? {
              "itemJson": {"Id": id, "Type": type, "RunTimeTicks": runtimeTicks},
            }
          : null,
    ),
  ),
  startTime: _start.add(Duration(seconds: start)),
  endTime: listened == null ? null : _start.add(Duration(seconds: start + listened)),
);

void main() {
  test("counts repeated immediate transitions to songs that were listened to", () {
    final result = songTransitions(_current, [
      _play("current", 0),
      _play("first", 120, listened: 30),
      _play("current", 150, listened: 110),
      _play("second", 260, listened: 5, runtime: 20),
      _play("current", 265),
      _play("first", 385),
      _play("current", 505, listened: null),
    ]);

    expect(result.following, const {BaseItemId("first"): 2, BaseItemId("second"): 1});
    expect(result.recent, const {BaseItemId("first"), BaseItemId("second")});
  });

  test("skips and unfinished plays do not establish a transition", () {
    final result = songTransitions(_current, [
      _play("current", 0),
      _play("skipped", 120, listened: 5),
      _play("later", 125),
      _play("current", 245, listened: 60),
      _play("afterSkip", 305),
      _play("current", 425),
      _play("current", 545),
      _play("stillPlaying", 665, listened: null),
    ]);

    expect(result.following, isEmpty);
    expect(result.recent, const {BaseItemId("later"), BaseItemId("afterSkip")});
  });

  test("ignores explicit gaps, pauses included in a play's timestamps, and overlaps", () {
    final result = songTransitions(_current, [
      _play("current", 0),
      _play("afterGap", 600),
      _play("current", 720, listened: 900),
      _play("afterPause", 1620),
      _play("current", 1740),
      _play("overlapping", 1859),
    ]);

    expect(result.following, isEmpty);
  });

  test("uses stable song IDs and accepts partial runtime metadata", () {
    final result = songTransitions(_current, [
      _play("current", 0, runtime: null, runtimeTicks: 1200000000),
      _play("partial", 120, listened: 24, type: null, runtimeTicks: "unknown"),
      _play("current", 144, listened: 45, runtime: null),
      _play("withoutRuntime", 189, listened: 45, runtime: null),
      _play("current", 234),
      _play("withoutId", 354, hasJson: false),
      _play("current", 474),
      _play("book", 594, type: "AudioBook"),
      _play("current", 714),
      _play("", 834),
    ]);

    expect(result.following, const {BaseItemId("partial"): 1, BaseItemId("withoutRuntime"): 1});
    expect(result.recent, const {BaseItemId("partial"), BaseItemId("withoutRuntime")});
  });

  test("keeps up to five distinct recent songs and learns from older transitions", () {
    final result = songTransitions(_current, [
      _play("current", 0),
      _play("old", 120),
      _play("outsideWindow", 1200),
      _play("earliest", 2400),
      _play("a", 2520),
      _play("b", 2640),
      _play("c", 2760),
      _play("d", 2880),
      _play("e", 3000),
      _play("e", 3120),
      _play("skipped", 3240, listened: 2),
      _play("current", 3242, listened: null),
    ]);

    expect(result.following, const {BaseItemId("old"): 1});
    expect(result.recent, const {BaseItemId("a"), BaseItemId("b"), BaseItemId("c"), BaseItemId("d"), BaseItemId("e")});

    final newSession = songTransitions(_current, [_play("old", 0), _play("current", 3600, listened: null)]);
    expect(newSession.recent, isEmpty);
  });

  test("empty history has no recommendations or recent songs", () {
    final result = songTransitions(_current, []);

    expect(result.following, isEmpty);
    expect(result.recent, isEmpty);
  });
}
