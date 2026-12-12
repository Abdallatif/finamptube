part of 'remix_stage.dart';

/// A pair of mirrored fans around the label. The bars are choreography, not
/// FFT data. Each timed syllable (or line) gives the envelope a short attack.
class _Spectrum extends CustomPainter {
  _Spectrum(this.time, this.pulseMicros) : super(repaint: time);

  final ValueNotifier<double> time;
  final int? pulseMicros;

  static const _rim = SweepGradient(
    colors: [Color(0xFFFFE0CC), Color(0xFFC4ADFF), Color(0xFFE1F2FF), Color(0xFFFFFFFF), Color(0xFFFFE0CC)],
  );

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide / 2;
    final center = size.center(Offset.zero);
    final seconds = time.value;
    final attack = pulseMicros == null ? 0.0 : math.exp(-6 * (seconds - pulseMicros! / 1e6).abs());
    final ring = Paint()
      ..shader = _rim.createShader(Offset.zero & size)
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * .014
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius * .65, ring);
    ring.strokeWidth = radius * .019;

    // Interference between broad, travelling lobes and much finer ripples.
    const count = 72;
    for (var i = 0; i <= count; i++) {
      final angle = math.pi * i / count;
      final low = .5 + .5 * math.cos(7 * angle - seconds * 3.5);
      final mid = .5 + .5 * math.cos(16 * angle + seconds * 5.3);
      final high = .5 + .5 * math.sin(59 * angle - seconds * 9.4);
      final energy = (.18 + .82 * low) * (.36 + .64 * mid) * (.55 + .45 * high);
      final length = .017 + energy * (.205 + .081 * attack);
      final x = math.sin(angle);
      final y = math.cos(angle);
      final start = radius * .693;
      final end = radius * (.693 + length);
      final direction = Offset(x, y);
      canvas.drawLine(center + direction * start, center + direction * end, ring);
      if (i > 0 && i < count) {
        final reflected = Offset(-x, y);
        canvas.drawLine(center + reflected * start, center + reflected * end, ring);
      }
    }
  }

  @override
  bool shouldRepaint(_Spectrum oldDelegate) => time != oldDelegate.time || pulseMicros != oldDelegate.pulseMicros;
}

class _Motes extends CustomPainter {
  _Motes(this.time) : super(repaint: time);

  final ValueNotifier<double> time;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    final seconds = time.value;
    for (var i = 1; i <= 66; i++) {
      final depth = (i * .731) % 1;
      final x = (i * .618 + .025 * math.sin(seconds * .35 + i)) % 1;
      final y = (i * .397 - seconds * (.016 + depth * .022)) % 1;
      final light = math.sin(y * math.pi) * (.37 + .24 * math.cos(i + seconds * 1.2));
      paint.color = const Color(0xFFFFF0D9).withValues(alpha: light);
      canvas.drawCircle(Offset(x * size.width, y * size.height), size.height * (.001 + depth * depth * .005), paint);
    }
  }

  @override
  bool shouldRepaint(_Motes oldDelegate) => time != oldDelegate.time;
}
