// Renders small images and compares them with test/goldens/*.png.
//
// To accept intentional visual changes, regenerate the goldens with:
//   UPDATE_GOLDENS=1 dart test test/golden_test.dart
import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:app_store_screenshots/src/text.dart';
import 'package:app_store_screenshots/app_store_screenshots.dart';
import 'package:test/test.dart';

final _update = Platform.environment['UPDATE_GOLDENS'] == '1';

/// A simple, deterministic app screenshot.
img.Image fakeScreenshot(int w, int h, Rgba accent) {
  final c = Canvas(w, h)..fill(const Rgba(0xF4, 0xF4, 0xF8));
  c.fillRoundedRect(Rect(0, 0, w.toDouble(), h * 0.22), 0, accent);
  for (var i = 0; i < 5; i++) {
    final top = h * 0.26 + i * h * 0.13;
    c.fillRoundedRect(
      Rect(w * 0.06, top, w * 0.88, h * 0.11),
      w * 0.04,
      Rgba.white,
    );
    c.fillCircle(w * 0.16, top + h * 0.055, w * 0.045, accent);
  }
  return c.toImage();
}

void expectMatchesGolden(Canvas canvas, String name) {
  final file = File('test/goldens/$name.png');
  final actual = canvas.toImage();
  if (_update || !file.existsSync()) {
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(img.encodePng(actual));
    if (!_update) {
      fail('Golden $name.png was missing and has been written; re-run.');
    }
    return;
  }
  final expected = img.decodePng(file.readAsBytesSync())!;
  expect(
    '${actual.width}x${actual.height}',
    '${expected.width}x${expected.height}',
  );
  var differing = 0;
  var worst = 0;
  for (var y = 0; y < actual.height; y++) {
    for (var x = 0; x < actual.width; x++) {
      final a = actual.getPixel(x, y);
      final e = expected.getPixel(x, y);
      final d = [
        (a.r - e.r).abs(),
        (a.g - e.g).abs(),
        (a.b - e.b).abs(),
      ].reduce((p, q) => p > q ? p : q).toInt();
      if (d > worst) worst = d;
      if (d > 3) differing++;
    }
  }
  final ratio = differing / (actual.width * actual.height);
  if (ratio > 0.002) {
    final out = File('test/goldens/failures/$name.png');
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(img.encodePng(actual));
  }
  expect(
    ratio,
    lessThanOrEqualTo(0.002),
    reason:
        '$name: ${(ratio * 100).toStringAsFixed(2)}% of pixels differ '
        '(max channel delta $worst). Actual image written to test/goldens/failures/.',
  );
}

RenderJob job(
  TargetSize size,
  Caption caption,
  Background bg,
  Style style,
  img.Image src,
) => RenderJob(
  size: size,
  caption: caption,
  background: bg,
  style: style,
  source: src,
  titleFont: BundledFonts.bold,
  subtitleFont: BundledFonts.regular,
);

void main() {
  final phoneShot = fakeScreenshot(390, 844, const Rgba(0x6C, 0x5C, 0xF5));
  final tabletShot = fakeScreenshot(600, 800, const Rgba(0x13, 0xA8, 0x94));

  test('iphone frame with gradient and two-line title', () {
    final canvas = render(
      job(
        const TargetSize('golden_iphone', 330, 717, DeviceKind.iphone),
        const Caption(
          'Build habits that stick for good',
          'Check off your day in one tap',
        ),
        const Background.gradient([
          Rgba(0x7B, 0x6C, 0xF6),
          Rgba(0x3F, 0x2D, 0xB5),
        ], 160),
        const Style(),
        phoneShot,
      ),
    );
    expectMatchesGolden(canvas, 'iphone_gradient');
  });

  test('android frame on a light background with dark text', () {
    final canvas = render(
      job(
        const TargetSize('golden_android', 270, 480, DeviceKind.android),
        const Caption('Jeder Tag zählt', 'Dein Monat auf einen Blick'),
        const Background.solid(Rgba(0xFF, 0xE8, 0xD6)),
        const Style(
          titleColor: Rgba(0x1B, 0x1B, 0x1F),
          subtitleColor: Rgba(0x55, 0x55, 0x60),
          frameColor: Rgba(0xF2, 0xF2, 0xF5),
        ),
        phoneShot,
      ),
    );
    expectMatchesGolden(canvas, 'android_light');
  });

  test('ipad frame', () {
    final canvas = render(
      job(
        const TargetSize('golden_ipad', 516, 688, DeviceKind.ipad),
        const Caption('Odakta kal'),
        const Background.solid(Rgba(0x0F, 0x8F, 0x7E)),
        const Style(),
        tabletShot,
      ),
    );
    expectMatchesGolden(canvas, 'ipad_solid');
  });

  test('no frame, larger title', () {
    final canvas = render(
      job(
        const TargetSize('golden_plain', 330, 717, DeviceKind.iphone),
        const Caption('Stay in the zone', 'A focus timer for deep work'),
        const Background.solid(Rgba(0x16, 0x19, 0x2B)),
        const Style(frame: false, titleSize: 1.3),
        phoneShot,
      ),
    );
    expectMatchesGolden(canvas, 'iphone_no_frame');
  });

  test('output is opaque RGB, as App Store Connect requires', () {
    final canvas = render(
      job(
        const TargetSize('t', 200, 400, DeviceKind.iphone),
        const Caption('Hi'),
        const Background.solid(Rgba.black),
        const Style(),
        phoneShot,
      ),
    );
    final decoded = img.decodePng(canvas.toPng())!;
    expect(decoded.numChannels, 3);
  });
}
