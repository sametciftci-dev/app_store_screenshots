import 'dart:io';

import 'package:app_store_screenshots/app_store_screenshots.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

const _minimal = '''
texts:
  en:
    home: {title: Hello, subtitle: World}
    plain: Just a title
  de:
    home: {title: Hallo, subtitle: Welt}
    plain: Nur ein Titel
screens:
  - source: shots/home.png
    text: home
    background: "#112233"
  - source: {phone: "shots/{lang}/plain.png", tablet: shots/plain_ipad.png, android_phone: shots/android.png}
    text: plain
    background: {gradient: ["#000000", "#FFFFFF"], angle: 90}
    style: {title_color: "#FF0000", frame: false}
''';

Matcher _configError(String path) =>
    throwsA(isA<ConfigException>().having((e) => e.path, 'path', path));

void main() {
  group('Config.parse', () {
    test('reads texts, screens and defaults', () {
      final c = Config.parse(_minimal, baseDir: '/proj');
      expect(c.languages, ['en', 'de']);
      expect(c.sizes.map((s) => s.id), [
        'iphone_6_9',
        'iphone_6_5',
        'ipad_13',
        'android_phone',
      ]);
      expect(c.outputDir, p.normalize(p.join('/proj', 'output')));
      expect(c.texts['en']!['home']!.subtitle, 'World');
      expect(c.texts['de']!['plain']!.title, 'Nur ein Titel');
      expect(c.texts['de']!['plain']!.subtitle, isNull);
      expect(c.screens, hasLength(2));
      expect(c.screens[1].fileName, '02.png');
    });

    test('parses solid and gradient backgrounds', () {
      final c = Config.parse(_minimal);
      expect(c.screens[0].background.isGradient, isFalse);
      expect(c.screens[0].background.solid, const Rgba(0x11, 0x22, 0x33));
      final g = c.screens[1].background;
      expect(g.isGradient, isTrue);
      expect(g.colors, [Rgba.black, Rgba.white]);
      expect(g.angle, 90);
    });

    test('merges per-screen style over the global style', () {
      final c = Config.parse('''
style: {title_color: "#00FF00", subtitle_size: 1.5, frame_color: "#FFFFFF"}
$_minimal''');
      expect(c.screens[0].style.titleColor, const Rgba(0, 255, 0));
      expect(c.screens[0].style.frame, isTrue);
      expect(c.screens[1].style.titleColor, const Rgba(255, 0, 0));
      expect(c.screens[1].style.frame, isFalse);
      expect(c.screens[1].style.subtitleSize, 1.5);
      expect(c.screens[1].style.frameColor, Rgba.white);
    });

    test('resolves sources from the most specific key', () {
      final c = Config.parse(_minimal, baseDir: '/p');
      final s = c.screens[1];
      TargetSize size(String id) => TargetSize.builtInById(id)!;
      expect(
        s.sourceFor(size('iphone_6_9'), 'de'),
        p.normalize(p.join('/p', 'shots', 'de', 'plain.png')),
      );
      expect(
        s.sourceFor(size('ipad_13'), 'en'),
        p.normalize(p.join('/p', 'shots', 'plain_ipad.png')),
      );
      expect(
        s.sourceFor(size('android_phone'), 'en'),
        p.normalize(p.join('/p', 'shots', 'android.png')),
      );
      expect(
        c.screens[0].sourceFor(size('ipad_13'), 'en'),
        p.normalize(p.join('/p', 'shots', 'home.png')),
      );
    });

    test('accepts custom sizes and a language subset', () {
      final c = Config.parse('''
languages: [de]
output: build/store
sizes: [iphone_6_9, {id: promo, width: 1200, height: 2000, device: android}]
$_minimal''', baseDir: 'app');
      expect(c.languages, ['de']);
      expect(c.outputDir, p.join('app', 'build', 'store'));
      expect(c.sizes.last.id, 'promo');
      expect(c.sizes.last.device, DeviceKind.android);
      expect(c.sizes.last.width, 1200);
    });

    test('reports errors with the key path', () {
      expect(
        () => Config.parse('screens: []\ntexts: {en: {a: b}}'),
        _configError('screens'),
      );
      expect(
        () => Config.parse('$_minimal\ncolour: red'),
        _configError('colour'),
      );
      expect(
        () => Config.parse(_minimal.replaceFirst('"#112233"', '"#12345"')),
        _configError('screens[0].background'),
      );
      expect(
        () => Config.parse('sizes: [iphone_7]\n$_minimal'),
        _configError('sizes[0]'),
      );
      expect(
        () => Config.parse(
          'sizes: [{id: x, width: 10, height: 2000, device: ipad}]\n$_minimal',
        ),
        _configError('sizes[0].width'),
      );
      expect(
        () => Config.parse(
          'sizes: [{id: x, width: 1000, height: 2000, device: tv}]\n$_minimal',
        ),
        _configError('sizes[0].device'),
      );
      expect(
        () => Config.parse('languages: [fr]\n$_minimal'),
        _configError('languages'),
      );
      expect(
        () => Config.parse('style: {title_size: -1}\n$_minimal'),
        _configError('style.title_size'),
      );
      expect(
        () => Config.parse('style: {frame: maybe}\n$_minimal'),
        _configError('style.frame'),
      );
      expect(
        () => Config.parse('texts: [en]\nscreens: [{source: a.png, text: x}]'),
        _configError('texts'),
      );
      expect(() => Config.parse('{{{'), _configError(''));
    });

    test('requires every language to have every caption', () {
      expect(
        () => Config.parse(
          _minimal.replaceFirst('    plain: Nur ein Titel\n', ''),
        ),
        throwsA(
          isA<ConfigException>()
              .having((e) => e.path, 'path', 'texts.de')
              .having((e) => e.message, 'message', contains('plain')),
        ),
      );
    });

    test('parses the example in README.md', () {
      final readme = File(
        'README.md',
      ).readAsStringSync().replaceAll('\r\n', '\n');
      final match = RegExp(
        r'## Example `screenshots.yaml`\s+```yaml\n([\s\S]*?)```',
      ).firstMatch(readme);
      expect(match, isNotNull);
      final c = Config.parse(match!.group(1)!);
      expect(c.texts['de']!['today']!.title, 'Gewohnheiten, die bleiben');
      expect(
        c.screens[1].sources['default'],
        p.join('screens', '{lang}', 'focus.png'),
      );
    });

    test('parses the example written by init', () {
      final c = Config.parse(exampleConfig);
      expect(c.languages, ['en', 'de', 'tr']);
      expect(c.screens, hasLength(4));
      expect(c.texts['tr']!['focus']!.title, 'Odakta kal');
    });
  });

  group('Rgba.parse', () {
    test('accepts short and long hex with optional alpha', () {
      expect(Rgba.parse('#fff'), Rgba.white);
      expect(Rgba.parse('000000'), Rgba.black);
      expect(Rgba.parse('#FF000080'), const Rgba(255, 0, 0, 128));
      expect(Rgba.parse('#f008'), const Rgba(255, 0, 0, 136));
    });

    test('rejects invalid colors', () {
      expect(() => Rgba.parse('red'), throwsFormatException);
      expect(() => Rgba.parse('#12345'), throwsFormatException);
    });
  });
}
