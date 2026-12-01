// Generates the warm-orange/amber "smiling book" launcher icon for the app.
//
// The artwork is drawn deterministically at a high master resolution and then
// downscaled into every Android mipmap density, so the result is crisp on all
// screens. Run with: dart run tool/generate_icons.dart
import 'dart:io';
import 'dart:math' as math;

import 'package:image/image.dart' as img;

const int _master = 1024;

// Warm amber palette.
final img.Color _amberEdge = img.ColorRgba8(0xF5, 0x7C, 0x00, 255);
final img.Color _amberMid = img.ColorRgba8(0xFB, 0x8C, 0x00, 255);
final img.Color _amberInner = img.ColorRgba8(0xFF, 0xA7, 0x26, 255);
final img.Color _amberGlow = img.ColorRgba8(0xFF, 0xC1, 0x40, 255);
final img.Color _cream = img.ColorRgba8(0xFF, 0xFA, 0xF0, 255);
final img.Color _creamShade = img.ColorRgba8(0xF0, 0xDE, 0xC0, 255);
final img.Color _ink = img.ColorRgba8(0x4E, 0x2A, 0x0E, 255);
final img.Color _cheek = img.ColorRgba8(0xF0, 0x7A, 0x66, 150);

/// Maps a design coordinate (0..1024 space) to the master canvas.
class _Map {
  const _Map(this.scale);
  final double scale;

  int x(num v) => (512 + (v - 512) * scale).round();
  int y(num v) => (512 + (v - 512) * scale).round();
  int r(num v) => (v * scale).round();
}

img.Image _newCanvas({required bool transparent}) {
  final image = img.Image(width: _master, height: _master, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(0, 0, 0, 0));
  if (!transparent) {
    // Full-bleed amber backdrop with a soft radial glow (used for the
    // adaptive-icon background layer).
    img.fill(image, color: _amberEdge);
    img.fillCircle(
      image,
      x: 512,
      y: 512,
      radius: 470,
      color: _amberMid,
      antialias: true,
    );
    img.fillCircle(
      image,
      x: 512,
      y: 492,
      radius: 330,
      color: _amberInner,
      antialias: true,
    );
    img.fillCircle(
      image,
      x: 512,
      y: 470,
      radius: 190,
      color: _amberGlow,
      antialias: true,
    );
  }
  return image;
}

void _drawDiscBackdrop(img.Image image) {
  img.fillCircle(
    image,
    x: 512,
    y: 512,
    radius: 500,
    color: _amberEdge,
    antialias: true,
  );
  img.fillCircle(
    image,
    x: 512,
    y: 512,
    radius: 470,
    color: _amberMid,
    antialias: true,
  );
  img.fillCircle(
    image,
    x: 512,
    y: 492,
    radius: 330,
    color: _amberInner,
    antialias: true,
  );
  img.fillCircle(
    image,
    x: 512,
    y: 470,
    radius: 190,
    color: _amberGlow,
    antialias: true,
  );
}

List<img.Point> _quad(_Map m, List<List<num>> pts) {
  return pts.map((p) => img.Point(m.x(p[0]), m.y(p[1]))).toList();
}

void _drawOpenBook(img.Image image, _Map m) {
  // Soft shadow pass slightly below the pages.
  final shadow = _quad(m, [
    [215, 452],
    [512, 512],
    [809, 452],
    [809, 697],
    [512, 757],
    [215, 697],
  ]);
  img.fillPolygon(
    image,
    vertices: shadow,
    color: _creamShade,
  );

  // Left page.
  img.fillPolygon(
    image,
    vertices: _quad(m, [
      [215, 410],
      [512, 470],
      [512, 715],
      [215, 655],
    ]),
    color: _cream,
  );

  // Right page.
  img.fillPolygon(
    image,
    vertices: _quad(m, [
      [809, 410],
      [512, 470],
      [512, 715],
      [809, 655],
    ]),
    color: _cream,
  );

  // Book spine.
  img.drawLine(
    image,
    x1: m.x(512),
    y1: m.y(472),
    x2: m.x(512),
    y2: m.y(714),
    color: _ink,
    thickness: math.max(2, m.r(9)).toDouble(),
    antialias: true,
  );
}

void _dot(img.Image image, _Map m, num x, num y, num r, img.Color color) {
  img.fillCircle(
    image,
    x: m.x(x),
    y: m.y(y),
    radius: math.max(1, m.r(r)),
    color: color,
    antialias: true,
  );
}

void _drawFace(img.Image image, _Map m) {
  // Cheeks.
  _dot(image, m, 330, 612, 36, _cheek);
  _dot(image, m, 694, 612, 36, _cheek);

  // Eyes with a small catch-light.
  _dot(image, m, 362, 512, 40, _ink);
  _dot(image, m, 662, 512, 40, _ink);
  _dot(image, m, 350, 500, 13, _cream);
  _dot(image, m, 650, 500, 13, _cream);

  // Smile arc.
  for (int i = 0; i <= 90; i++) {
    final t = i / 90;
    final angle = (35 + t * 110) * math.pi / 180;
    final px = 512 + 150 * math.cos(angle);
    final py = 440 + 150 * math.sin(angle);
    _dot(image, m, px, py, 14, _ink);
  }
}

img.Image _legacyMaster() {
  final image = _newCanvas(transparent: true);
  _drawDiscBackdrop(image);
  final m = const _Map(1.0);
  _drawOpenBook(image, m);
  _drawFace(image, m);
  return image;
}

img.Image _backgroundMaster() => _newCanvas(transparent: false);

img.Image _foregroundMaster() {
  final image = _newCanvas(transparent: true);
  final m = const _Map(0.98);
  _drawOpenBook(image, m);
  _drawFace(image, m);
  return image;
}

void _write(img.Image src, String path, int size) {
  final out = img.copyResize(
    src,
    width: size,
    height: size,
    interpolation: img.Interpolation.cubic,
  );
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(img.encodePng(out));
  stdout.writeln('wrote $path (${size}px)');
}

void main() {
  final root = 'android/app/src/main/res';
  final legacy = _legacyMaster();
  final background = _backgroundMaster();
  final foreground = _foregroundMaster();

  const legacyDensities = {
    'mdpi': 48,
    'hdpi': 72,
    'xhdpi': 96,
    'xxhdpi': 144,
    'xxxhdpi': 192,
  };
  const adaptiveDensities = {
    'mdpi': 108,
    'hdpi': 162,
    'xhdpi': 216,
    'xxhdpi': 324,
    'xxxhdpi': 432,
  };

  legacyDensities.forEach((density, size) {
    _write(legacy, '$root/mipmap-$density/ic_launcher.png', size);
    _write(legacy, '$root/mipmap-$density/ic_launcher_round.png', size);
  });

  adaptiveDensities.forEach((density, size) {
    _write(
      background,
      '$root/mipmap-$density/ic_launcher_background.png',
      size,
    );
    _write(
      foreground,
      '$root/mipmap-$density/ic_launcher_foreground.png',
      size,
    );
  });

  stdout.writeln('Launcher icon generation complete.');
}
