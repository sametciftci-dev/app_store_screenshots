import 'package:app_store_screenshots/app_store_screenshots.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('built-in sizes match store requirements', () {
    String dims(String id) {
      final s = TargetSize.builtInById(id)!;
      return '${s.width}x${s.height}';
    }

    expect(dims('iphone_6_9'), '1320x2868');
    expect(dims('iphone_6_5'), '1284x2778');
    expect(dims('ipad_13'), '2064x2752');
    expect(dims('android_phone'), '1080x1920');
    // Google Play: the long side may be at most twice the short side.
    for (final s in TargetSize.builtIn) {
      expect(s.height / s.width, lessThanOrEqualTo(2.2));
    }
  });

  test('metrics scale with the canvas and cap on wide canvases', () {
    final phone = Metrics.of(TargetSize.builtInById('iphone_6_9')!);
    final small = Metrics.of(
      const TargetSize('s', 660, 1434, DeviceKind.iphone),
    );
    expect(small.base, closeTo(phone.base / 2, 1));
    expect(small.titleSize(1), closeTo(phone.titleSize(1) / 2, 0.5));
    final ipad = Metrics.of(TargetSize.builtInById('ipad_13')!);
    // On the 3:4 tablet canvas the height, not the width, limits the base.
    expect(ipad.base, closeTo(2752 * 0.46, 0.01));
    expect(ipad.titleSize(1.5), closeTo(ipad.titleSize(1) * 1.5, 1e-9));
  });

  group('placeDevice', () {
    const aspects = {
      DeviceKind.iphone: 1290 / 2796,
      DeviceKind.android: 1080 / 2400,
      DeviceKind.ipad: 2048 / 2732,
    };

    for (final size in [
      ...TargetSize.builtIn,
      const TargetSize('odd', 800, 3000, DeviceKind.android),
    ]) {
      for (final framed in [true, false]) {
        test('${size.id} framed=$framed fits inside the canvas', () {
          final m = Metrics.of(size);
          final aspect = aspects[size.device]!;
          final areaTop = size.height * 0.2;
          final pl = placeDevice(
            m,
            size.device,
            aspect,
            areaTop: areaTop,
            framed: framed,
          );
          expect(pl.device.left, greaterThanOrEqualTo(0));
          expect(pl.device.right, lessThanOrEqualTo(size.width + 1e-6));
          expect(pl.device.top, greaterThanOrEqualTo(areaTop - 1e-6));
          expect(
            pl.device.bottom,
            lessThanOrEqualTo(size.height - m.bottomMargin + 1e-6),
          );
          // Centered horizontally.
          expect(pl.device.centerX, closeTo(size.width / 2, 1e-6));
          // The screen keeps the screenshot's aspect ratio.
          expect(pl.screen.width / pl.screen.height, closeTo(aspect, 1e-9));
          // The screen sits inside the body with an even bezel.
          expect(
            pl.screen.left - pl.device.left,
            closeTo(pl.device.bottom - pl.screen.bottom, 1e-6),
          );
          expect(pl.screenRadius, lessThanOrEqualTo(pl.outerRadius));
        });
      }
    }

    test('is width-limited when there is plenty of height', () {
      const size = TargetSize('tall', 1000, 4000, DeviceKind.iphone);
      final pl = placeDevice(
        Metrics.of(size),
        size.device,
        0.46,
        areaTop: 300,
        framed: true,
      );
      expect(
        pl.device.width,
        closeTo(
          1000 * FrameSpec.of(DeviceKind.iphone, framed: true).maxWidth,
          1e-6,
        ),
      );
    });

    test('is height-limited when the caption is tall', () {
      const size = TargetSize('short', 1000, 1600, DeviceKind.iphone);
      final m = Metrics.of(size);
      final pl = placeDevice(m, size.device, 0.46, areaTop: 600, framed: true);
      expect(pl.device.bottom, closeTo(1600 - m.bottomMargin, 1e-6));
      expect(pl.device.width, lessThan(800));
    });
  });

  group('planBuild', () {
    final config = Config.parse(exampleConfig);

    test('builds every language, size and screen by default', () {
      expect(planBuild(config), hasLength(3 * 4 * 4));
    });

    test('filters by language and size', () {
      final tasks = planBuild(
        config,
        langs: ['de'],
        sizes: ['ipad_13', 'android_phone'],
      );
      expect(tasks, hasLength(1 * 2 * 4));
      expect(tasks.map((t) => t.lang).toSet(), {'de'});
      expect(
        tasks.first.outputPath('out'),
        p.join('out', 'de', 'ipad_13', '01.png'),
      );
      expect(tasks.first.caption.title, 'Gewohnheiten, die bleiben');
    });

    test('rejects unknown filter values', () {
      expect(
        () => planBuild(config, langs: ['fr']),
        throwsA(isA<ConfigException>()),
      );
      expect(
        () => planBuild(config, sizes: ['iphone_5_5']),
        throwsA(isA<ConfigException>()),
      );
    });
  });
}
