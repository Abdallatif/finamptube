// Regenerate the platform icons from the same SVG the app displays.
// Run with Dart and librsvg's rsvg-convert on PATH, from the project root.
import 'dart:io';
import 'dart:typed_data';

const background = '#161320';

void main() {
  final svg = File('images/finamp_cropped.svg').readAsStringSync();
  final symbol = svg.substring(svg.indexOf('<defs>'), svg.indexOf('</svg>'));
  final temp = Directory.systemTemp.createTempSync('finamptube-icons-');
  final input = File('${temp.path}/icon.svg');

  Uint8List render(int size, {int inset = 0, String? fill, int radius = 0, bool white = false}) {
    final mark = white ? symbol.replaceAll('url(#sound)', '#fff') : symbol;
    final edge = radius == 0 ? 0 : 7;
    final width = 100 - edge * 2;
    input.writeAsStringSync('''
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">
        ${fill == null ? '' : '<rect x="$edge" y="$edge" width="$width" height="$width" fill="$fill" rx="$radius"/>'}
        <g transform="translate($inset $inset) scale(${1 - 2 * inset / 100})">$mark</g>
      </svg>''');
    final result = Process.runSync('rsvg-convert', ['-w', '$size', '-h', '$size', input.path], stdoutEncoding: null);
    if (result.exitCode != 0) throw StateError(result.stderr.toString());
    return result.stdout as Uint8List;
  }

  void save(String path, List<int> bytes) {
    final file = File(path);
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(bytes);
  }

  try {
    save('images/finamp.png', render(432, inset: 8));
    save('images/finamp_cropped.png', render(512));
    save('assets/icon/icon_combined.png', render(1024, inset: 14, fill: background));
    save('assets/icon/icon_combined_macos.png', render(1024, inset: 19, fill: background, radius: 20));
    save('assets/icon/icon_foreground.png', render(1152, inset: 22));
    save('assets/icon/icon_white_noborder.png', render(512, white: true));
    save('assets/icon/icon_square_bg-black.png', render(512, inset: 14, fill: '#000'));
    save('assets/icon/icon_square_bg-white.png', render(512, inset: 14, fill: '#fff'));
    save('assets/icon/splash_ios_light.png', render(512, inset: 12));
    save('fastlane/metadata/android/en-US/images/icon.png', render(512, inset: 14, fill: background));

    const res = 'android/app/src/main/res';
    for (final (density, scale) in [('mdpi', 1.0), ('hdpi', 1.5), ('xhdpi', 2.0), ('xxhdpi', 3.0), ('xxxhdpi', 4.0)]) {
      final legacy = (48 * scale).round();
      final adaptive = (108 * scale).round();
      save('$res/mipmap-$density/ic_launcher.png', render(legacy, inset: 18, fill: background, radius: 20));
      save('$res/mipmap-$density/white.png', render(legacy, white: true));
      save('$res/drawable-$density/ic_launcher_foreground.png', render(adaptive, inset: 22));
      save('$res/drawable-$density/ic_launcher_monochrome.png', render(adaptive, inset: 22, white: true));
    }
    for (final file in Directory('ios/Runner/Assets.xcassets/AppIcon.appiconset').listSync()) {
      final dims = RegExp(r'Icon-App-([0-9.]+)x[0-9.]+@(\d)x.png$').firstMatch(file.path);
      if (dims == null) continue;
      final size = (double.parse(dims[1]!) * int.parse(dims[2]!)).round();
      save(file.path, render(size, inset: 14, fill: background));
    }
    for (final size in [16, 32, 48, 64, 128, 256, 384, 512, 1024]) {
      save('assets/icon/linux/${size}x$size/apps/finamptube.png', render(size));
      if (size != 48 && size != 384) {
        save(
          'macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$size.png',
          render(size, inset: 19, fill: background, radius: 20),
        );
      }
    }
    save('assets/tray/tray_icon.png', render(64));
    final ico = _ico([
      for (final size in [16, 24, 32, 48, 64, 128, 256]) (size, render(size)),
    ]);
    save('assets/tray/tray_icon.ico', ico);
    save('windows/runner/resources/app_icon.ico', ico);
  } finally {
    temp.deleteSync(recursive: true);
  }
}

// An ICO directory followed by the PNG at each native resolution.
Uint8List _ico(List<(int, Uint8List)> icons) {
  final header = ByteData(6 + icons.length * 16);
  header.setUint16(2, 1, Endian.little);
  header.setUint16(4, icons.length, Endian.little);
  var offset = header.lengthInBytes;
  for (final (index, (size, bytes)) in icons.indexed) {
    final start = 6 + 16 * index;
    header.setUint8(start, size % 256);
    header.setUint8(start + 1, size % 256);
    header.setUint16(start + 4, 1, Endian.little);
    header.setUint16(start + 6, 32, Endian.little);
    header.setUint32(start + 8, bytes.length, Endian.little);
    header.setUint32(start + 12, offset, Endian.little);
    offset += bytes.length;
  }
  final output = BytesBuilder()..add(header.buffer.asUint8List());
  for (final (_, png) in icons) {
    output.add(png);
  }
  return output.toBytes();
}
