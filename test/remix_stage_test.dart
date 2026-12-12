import 'package:audio_service/audio_service.dart';
import 'package:finamp/components/PlayerScreen/remix_stage.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/services/current_album_image_provider.dart' show currentAlbumImageProvider;
import 'package:finamp/services/current_track_metadata_provider.dart' show currentTrackMetadataProvider;
import 'package:finamp/services/metadata_provider.dart';
import 'package:finamp/services/music_player_background_task.dart';
import 'package:finamp/services/theme_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:rxdart/rxdart.dart';

class _Player extends Fake implements MusicPlayerBackgroundTask {
  @override
  final playbackState = BehaviorSubject<PlaybackState>.seeded(PlaybackState());
  @override
  final mediaItem = BehaviorSubject<MediaItem?>.seeded(
    const MediaItem(id: 'fixture', title: 'Violet', duration: Duration(seconds: 60)),
  );

  void moveTo(int seconds, {bool playing = false}) {
    playbackState.add(
      PlaybackState(
        playing: playing,
        processingState: AudioProcessingState.ready,
        updatePosition: Duration(seconds: seconds),
      ),
    );
  }
}

final _track = BaseItemDto(id: const BaseItemId('fixture'), name: 'Violet');

Widget _mount({List<LyricLine>? lines, bool reduced = false, TextDirection direction = TextDirection.ltr}) {
  final data = MetadataProvider(
    item: _track,
    playbackInfo: PlaybackInfoResponse(),
    lyrics: LyricDto(lyrics: lines),
  );
  return ProviderScope(
    overrides: [
      currentAlbumImageProvider.overrideWithValue(const FinampImage.empty()),
      currentTrackMetadataProvider.overrideWithValue(AsyncValue.data(data)),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: Directionality(
          textDirection: direction,
          child: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Center(
              child: SizedBox(width: 320, height: 180, child: RemixStage(track: _track)),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  late _Player player;
  setUp(() {
    player = _Player();
    GetIt.instance.registerSingleton<MusicPlayerBackgroundTask>(player);
  });
  tearDown(() async {
    await GetIt.instance.reset();
    await player.playbackState.close();
    await player.mediaItem.close();
  });

  testWidgets('a paused seek follows lyric timestamps, word cues and instrumental breaks', (tester) async {
    await tester.pumpWidget(
      _mount(
        lines: [
          LyricLine(
            text: 'The light comes through',
            start: 10000000,
            cues: [
              LyricLineCue(position: 0, start: 10000000),
              LyricLineCue(position: 4, endPosition: 9, start: 20000000),
            ],
          ),
          LyricLine(text: '', start: 30000000),
          LyricLine(text: 'A second line', start: 40000000),
        ],
      ),
    );
    final cover = find.byType(ClipOval);
    final centre = tester.getCenter(find.byType(RemixStage));
    expect(tester.getCenter(cover), centre);
    player.moveTo(5);
    await tester.pumpAndSettle();
    expect(find.text('A second line'), findsOneWidget);
    expect(tester.getCenter(cover).dx, lessThan(centre.dx));

    player.moveTo(2);
    await tester.pumpAndSettle();
    final line = tester.widget<Text>(find.text('The light comes through'));
    final span = line.textSpan! as TextSpan;
    expect(span.children![1].toPlainText(), 'light');
    expect(find.text('A second line'), findsNothing);

    player.moveTo(3);
    await tester.pumpAndSettle();
    expect(find.text('The light comes through'), findsNothing);
    expect(tester.getCenter(cover), centre);
  });

  testWidgets('untimed verses advance in pairs and stay in range at the end', (tester) async {
    await tester.pumpWidget(_mount(lines: [LyricLine(text: 'First\nSecond\n\nThird')]));
    expect(find.text('First\nSecond'), findsOneWidget);
    player.moveTo(60);
    await tester.pumpAndSettle();
    expect(find.text('Third'), findsOneWidget);
  });

  testWidgets('reduced motion leaves lyrics working and mirrors the stage for RTL', (tester) async {
    player.moveTo(0, playing: true);
    await tester.pumpWidget(
      _mount(
        direction: TextDirection.rtl,
        reduced: true,
        lines: [LyricLine(text: 'أغنية طويلة', start: 10000000)],
      ),
    );
    await tester.pumpAndSettle();
    player.moveTo(2, playing: true);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.text('أغنية طويلة')).textDirection, TextDirection.rtl);
    expect(tester.getCenter(find.byType(ClipOval)).dx, greaterThan(tester.getCenter(find.byType(RemixStage)).dx));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('motion starts and stops with playback even without lyrics or artwork', (tester) async {
    await tester.pumpWidget(_mount());
    expect(find.text('Violet'), findsOneWidget);
    player.moveTo(1, playing: true);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);
    player.moveTo(1);
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
