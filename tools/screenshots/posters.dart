// Compose the README and Fastlane panels from unmodified widget captures.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Image;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _store = 'fastlane/metadata/android/en-US/images';
const _lavender = Color(0xffc4adff);
const _peach = Color(0xffffc6aa);
const _mint = Color(0xff9fe4cf);
const _pages = [
  ('home', 'Start with a song', _lavender),
  ('player', 'Follow the lyrics', _peach),
  ('search', 'Search in Arabizi', _mint),
  ('queue', 'Choose what plays next', _lavender),
  ('lyrics', 'Sing along', _peach),
  ('playlists', 'Revisit your playlists', _mint),
  ('mix', 'Tune your Home feed', _lavender),
];

final _images = <String, ui.Image>{};

Future<ui.Image> _decode(String path) async {
  final decoder = await ui.instantiateImageCodec(File(path).readAsBytesSync());
  final image = (await decoder.getNextFrame()).image;
  decoder.dispose();
  return image;
}

Future<void> _draw(String path, Size size, void Function(Canvas) paint, {double scale = 2}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(scale);
  paint(canvas);
  final picture = recorder.endRecording();
  final image = await picture.toImage((size.width * scale).round(), (size.height * scale).round());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
  picture.dispose();
  image.dispose();
}

void _text(
  Canvas canvas,
  String text,
  Offset at,
  double size, {
  Color color = Colors.white,
  bool centered = false,
  FontWeight weight = FontWeight.w700,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: 'Roboto',
        fontSize: size,
        fontWeight: weight,
        height: 1.12,
        letterSpacing: -size * .038,
        color: color,
      ),
    ),
    textDirection: TextDirection.ltr,
    textAlign: centered ? TextAlign.center : TextAlign.left,
  )..layout();
  painter.paint(canvas, at - Offset(centered ? painter.width / 2 : 0, 0));
  painter.dispose();
}

void _background(Canvas canvas, Size size, Color tint) {
  final bounds = Offset.zero & size;
  canvas.drawRect(bounds, Paint()..color = const Color(0xff100f16));
  canvas.drawRect(
    bounds,
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(.55, -.25),
        radius: 1.26,
        colors: [tint.withValues(alpha: .47), tint.withValues(alpha: 0)],
      ).createShader(bounds),
  );
  // An overlapping stack of waveforms derived from a single sine curve.
  for (var i = 0; i < 41; i++) {
    final path = Path();
    for (var x = 0; x <= size.width; x += 2) {
      final t = x / size.width;
      final y = size.height * (.82 + .055 * math.sin(t * 15 + i / 16) + .0026 * i - .26 * t);
      if (x == 0) {
        path.moveTo(x.toDouble(), y);
      } else {
        path.lineTo(x.toDouble(), y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .68
        ..color = Color.lerp(tint, _peach, i / 40)!.withValues(alpha: .38),
    );
  }
}

void _image(Canvas canvas, ui.Image image, Rect target) {
  canvas.drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    target,
    Paint()..filterQuality = FilterQuality.high,
  );
}

void _phone(Canvas canvas, String page, Offset center, double width, {double angle = 0}) {
  final image = _images[page]!;
  canvas.save();
  canvas.translate(center.dx, center.dy);
  canvas.rotate(angle);
  final screen = RRect.fromRectAndRadius(
    Rect.fromCenter(center: Offset.zero, width: width, height: width * image.height / image.width),
    Radius.circular(width * .094),
  );
  final frame = screen.inflate(width * .021);
  canvas.drawShadow(Path()..addRRect(frame), Colors.black, 21, true);
  canvas.drawRRect(frame, Paint()..color = const Color(0xff09090d));
  canvas.drawRRect(
    frame,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = const Color(0xff847e99),
  );
  canvas.clipRRect(screen);
  _image(canvas, image, screen.outerRect);
  canvas.restore();
}

void _banner(Canvas canvas) {
  _background(canvas, const Size(1024, 500), const Color(0xff9364ee));
  _image(canvas, _images['icon']!, const Rect.fromLTWH(45, 88, 67, 67));
  _text(canvas, 'FinampTube', const Offset(43, 161), 77, weight: FontWeight.w900);
  _text(
    canvas,
    'Your Jellyfin library,\none song at a time.',
    const Offset(48, 262),
    34,
    color: const Color(0xffdfd6fa),
    weight: FontWeight.w400,
  );
  _phone(canvas, 'home', const Offset(614, 309), 235, angle: -.115);
  _phone(canvas, 'player', const Offset(860, 290), 235, angle: .092);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final sdk = Platform.environment['FLUTTER_ROOT']!;
    final loader = FontLoader('Roboto');
    for (final weight in ['Regular', 'Bold', 'Black']) {
      final file = File('$sdk/bin/cache/artifacts/material_fonts/Roboto-$weight.ttf');
      loader.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    }
    await loader.load();
    _images['icon'] = await _decode('images/finamp_cropped.png');
    for (final (scene, _, _) in _pages) {
      _images[scene] = await _decode('images/screenshots/$scene.png');
    }
  });
  tearDownAll(() {
    for (final image in _images.values) {
      image.dispose();
    }
  });

  test('README hero and Fastlane graphic', () async {
    await _draw('images/finamptube.png', const Size(1024, 500), _banner);
    await _draw('$_store/featureGraphic.png', const Size(1024, 500), _banner, scale: 1);
  });
  test('README listening sequence', () async {
    const size = Size(340, 708);
    await _draw('images/listening.png', Size(size.width * 3, size.height), (canvas) {
      for (final (i, (page, title, color)) in _pages.skip(2).take(3).indexed) {
        canvas.save();
        canvas.translate(i * size.width, 0);
        canvas.clipRect(Offset.zero & size);
        _background(canvas, size, color);
        _text(canvas, title, Offset(size.width / 2, 30), 25, centered: true, color: color);
        _phone(canvas, page, Offset(size.width / 2, 383), 268);
        canvas.restore();
      }
    });
  });
  test('Fastlane phone panels', () async {
    const size = Size(540, 960);
    for (final (i, (page, title, color)) in _pages.indexed) {
      await _draw('$_store/phoneScreenshots/${i + 1}.png', size, (canvas) {
        _background(canvas, size, color);
        _text(canvas, title, const Offset(270, 48), 39, centered: true, color: color);
        _phone(canvas, page, const Offset(270, 528), 358);
      });
    }
  });
}
