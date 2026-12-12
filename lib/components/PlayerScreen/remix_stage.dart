import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:auto_size_text/auto_size_text.dart';
import 'package:collection/collection.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/services/current_album_image_provider.dart' show currentAlbumImageProvider;
import 'package:finamp/services/current_track_metadata_provider.dart' show currentTrackMetadataProvider;
import 'package:finamp/services/music_player_background_task.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/intl.dart' show Bidi;

part 'remix_visualizer.dart';

/// A 16:9 playback surface. The enclosing player handles gestures and controls.
class RemixStage extends ConsumerWidget {
  const RemixStage({super.key, required this.track});

  final BaseItemDto track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cover = ref.watch(currentAlbumImageProvider);
    final metadata = ref.watch(currentTrackMetadataProvider).unwrapPrevious();
    final current = metadata.valueOrNull;
    return _Stage(
      key: ValueKey(track.id),
      image: cover.item == null || cover.item?.id == track.id ? cover.image : null,
      track: track,
      loading: metadata.isLoading,
      lyrics: current?.item.id == track.id ? current?.lyrics : null,
    );
  }
}

class _Stage extends StatefulWidget {
  const _Stage({super.key, required this.track, required this.image, required this.lyrics, required this.loading});

  final BaseItemDto track;
  final ImageProvider? image;
  final LyricDto? lyrics;
  final bool loading;

  @override
  State<_Stage> createState() => _StageState();
}

typedef _Caption = ({String text, TextRange? word, int? pulseMicros});

class _StageState extends State<_Stage> with SingleTickerProviderStateMixin {
  final _player = GetIt.instance<MusicPlayerBackgroundTask>();
  final _time = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker((_) => _sample());
  late final StreamSubscription<PlaybackState> _subscription;
  Timer? _captionTimer;
  _Caption? _caption;
  bool _reduceMotion = false;
  bool _visible = true;
  List<LyricLine> _lines = const [];

  @override
  void initState() {
    super.initState();
    _prepareLyrics();
    _subscription = _player.playbackState.listen((_) => _sync());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _visible = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(_Stage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lyrics != widget.lyrics) _prepareLyrics();
    _sync();
  }

  void _prepareLyrics() {
    final lines = widget.lyrics?.lyrics ?? const <LyricLine>[];
    if ((widget.lyrics?.metadata?.isSynced ?? true) && lines.any((line) => line.start != null)) {
      // Timed blanks are significant. They return the artwork to centre between verses.
      _lines = lines.where((line) => line.start != null).toList()
        ..sort((a, b) => a.startMicros.compareTo(b.startMicros));
    } else {
      final verses = [
        for (final line in lines)
          for (final text in (line.text ?? '').split('\n'))
            if (text.trim().isNotEmpty) text.trim(),
      ];
      _lines = [for (final pair in verses.slices(2)) LyricLine(text: pair.join('\n'))];
    }
  }

  void _sync() {
    _captionTimer?.cancel();
    final state = _player.playbackState.value;
    final playing = _visible && state.playing && state.processingState == AudioProcessingState.ready;
    if (playing && !_reduceMotion && !widget.loading) {
      if (!_ticker.isActive) _ticker.start();
    } else {
      _ticker.stop();
      if (playing && _lines.isNotEmpty) {
        _captionTimer = Timer.periodic(const Duration(milliseconds: 120), (_) => _sample());
      }
    }
    _sample();
  }

  // PlaybackState projects position at the current playback rate. Sampling it
  // also handles seeks and resume without starting a second playback clock.
  void _sample() {
    final micros = _player.playbackState.value.position.inMicroseconds;
    if (!_reduceMotion) _time.value = micros / Duration.microsecondsPerSecond;
    final next = _captionAt(micros);
    if (next != _caption) setState(() => _caption = next);
  }

  _Caption? _captionAt(int micros) {
    if (_lines.isEmpty) return null;
    if (_lines.first.start == null) {
      // Untimed lyrics get two-line excerpts, spread over the track. Do not
      // suggest word-level timing where there is none.
      final duration = _player.mediaItem.value?.duration ?? widget.track.runTimeTicksDuration();
      final page = duration == null || duration.inMicroseconds <= 0
          ? 0
          : (micros * _lines.length ~/ duration.inMicroseconds).clamp(0, _lines.length - 1);
      return (text: _lines[page].text!, word: null, pulseMicros: null);
    }

    // Last line at or before this position, including after a backward seek.
    int low = 0, high = _lines.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (_lines[mid].startMicros <= micros) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    if (low == 0) return null;
    final line = _lines[low - 1];
    final text = line.text ?? '';
    if (text.trim().isEmpty) return null;
    final cues = line.cues ?? const <LyricLineCue>[];
    final index = cues.lastIndexWhere((cue) => cue.startMicros <= micros);
    TextRange? word;
    if (index >= 0) {
      final cue = cues[index];
      final end = cue.endPosition ?? cues.elementAtOrNull(index + 1)?.position ?? text.length;
      if ((cue.endMicros == null || micros < cue.endMicros!) &&
          cue.position >= 0 &&
          cue.position < end &&
          end <= text.length) {
        word = TextRange(start: cue.position, end: end);
      }
    }
    return (text: text, word: word, pulseMicros: index >= 0 ? cues[index].startMicros : line.startMicros);
  }

  @override
  void dispose() {
    _subscription.cancel();
    _captionTimer?.cancel();
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final caption = _caption;
    final transition = _reduceMotion ? Duration.zero : const Duration(milliseconds: 360);
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final image = widget.image;
        final disc = height * .88;
        final title = widget.track.name ?? '';
        Widget recordLabel() => ColoredBox(
          color: const Color(0xFF221B32),
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(height * .055),
              child: title.isEmpty
                  ? Icon(Icons.music_note_rounded, size: height * .2, color: const Color(0xFFC4ADFF))
                  : _StageText(text: title, size: height * .072),
            ),
          ),
        );

        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              _Backdrop(image: image, time: _time, height: height),
              RepaintBoundary(child: CustomPaint(painter: _Motes(_time))),
              AnimatedAlign(
                alignment: caption == null ? AlignmentDirectional.center : const AlignmentDirectional(-.98, 0),
                duration: transition,
                curve: Curves.easeInOutCubic,
                child: AnimatedScale(
                  scale: caption == null ? 1.08 : .92,
                  duration: transition,
                  curve: Curves.easeInOutCubic,
                  child: SizedBox.square(
                    dimension: disc,
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _Spectrum(_time, _reduceMotion ? null : caption?.pulseMicros),
                        child: FractionallySizedBox(
                          widthFactor: .64,
                          heightFactor: .64,
                          child: RepaintBoundary(
                            child: ClipOval(
                              child: image == null
                                  ? recordLabel()
                                  : Image(
                                      image: image,
                                      fit: BoxFit.cover,
                                      excludeFromSemantics: true,
                                      errorBuilder: (_, _, _) => recordLabel(),
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FractionallySizedBox(
                  widthFactor: .52,
                  heightFactor: .74,
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(end: height * .085),
                    child: AnimatedSwitcher(
                      duration: _reduceMotion ? Duration.zero : const Duration(milliseconds: 180),
                      child: caption == null
                          ? null
                          : _StageText(
                              key: ValueKey(caption.text),
                              text: caption.text,
                              word: caption.word,
                              size: height * .107,
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.image, required this.time, required this.height});

  final ImageProvider? image;
  final ValueNotifier<double> time;
  final double height;

  @override
  Widget build(BuildContext context) {
    const fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(radius: 1.05, colors: [Color(0xFF765A97), Color(0xFF27233F), Color(0xFF101013)]),
      ),
    );
    final cover = image;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          radius: 1.06,
          center: Alignment(-.2, -.25),
          colors: [Color(0x750E0A19), Color(0xB2120F20), Color(0xDE0D0A14)],
        ),
      ),
      child: cover == null
          ? fallback
          : AnimatedBuilder(
              animation: time,
              builder: (_, child) => Transform.scale(
                scale: 1.055 + .05 * math.sin(time.value * .28),
                alignment: const Alignment(.35, -.35),
                child: child,
              ),
              // Scale the cached layer instead of blurring the artwork every frame.
              child: RepaintBoundary(
                child: ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(
                    sigmaX: height * .022,
                    sigmaY: height * .022,
                    tileMode: TileMode.mirror,
                  ),
                  child: Image(
                    image: cover,
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                    errorBuilder: (_, _, _) => fallback,
                  ),
                ),
              ),
            ),
    );
  }
}

class _StageText extends StatelessWidget {
  const _StageText({super.key, required this.text, required this.size, this.word});

  final String text;
  final double size;
  final TextRange? word;

  @override
  Widget build(BuildContext context) {
    final cue = word;
    return AutoSizeText.rich(
      cue == null
          ? TextSpan(text: text)
          : TextSpan(
              children: [
                TextSpan(text: cue.textBefore(text)),
                TextSpan(
                  text: cue.textInside(text),
                  style: const TextStyle(color: Color(0xFFE1C9FF)),
                ),
                TextSpan(text: cue.textAfter(text)),
              ],
            ),
      textDirection: Bidi.startsWithRtl(text) ? TextDirection.rtl : TextDirection.ltr,
      textAlign: TextAlign.center,
      minFontSize: math.max(1, (size * .52).floorToDouble()),
      maxLines: 6,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: size,
        height: 1.16,
        fontWeight: FontWeight.w800,
        color: const Color(0xFFFFFBF6),
        shadows: [Shadow(blurRadius: size * .55, color: const Color(0xBB080713))],
      ),
    );
  }
}
