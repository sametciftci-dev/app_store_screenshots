import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:app_store_screenshots/app_store_screenshots.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  setUp(
    () => dir = Directory.systemTemp.createTempSync('app_store_screenshots_'),
  );
  tearDown(() => dir.deleteSync(recursive: true));

  test('init writes the example and keeps existing files', () {
    final written = runInit(dir.path);
    expect(
      written.map(
        (f) => p.posix.joinAll(p.split(p.relative(f, from: dir.path))),
      ),
      containsAll([
        'screenshots.yaml',
        'screens/today.png',
        'screens/focus_ipad.png',
      ]),
    );
    final skipped = <String>[];
    expect(runInit(dir.path, onSkip: skipped.add), isEmpty);
    expect(skipped, hasLength(written.length));
    expect(runInit(dir.path, force: true), hasLength(written.length));
  });

  test('build writes output/<lang>/<size>/NN.png at the exact size', () async {
    runInit(dir.path);
    final config = Config.parse(
      File(p.join(dir.path, 'screenshots.yaml')).readAsStringSync(),
      baseDir: dir.path,
    );
    final tasks = planBuild(config, langs: ['tr'], sizes: ['android_phone']);
    final result = await runBuild(config, tasks, workers: 2);
    expect(result.written, hasLength(4));
    expect(result.warnings, isEmpty);
    for (var i = 1; i <= 4; i++) {
      final file = File(
        p.join(dir.path, 'output', 'tr', 'android_phone', '0$i.png'),
      );
      expect(file.existsSync(), isTrue);
      final image = img.decodePng(file.readAsBytesSync())!;
      expect([image.width, image.height], [1080, 1920]);
    }
    expect(Directory(p.join(dir.path, 'output', 'en')).existsSync(), isFalse);
  });

  test('build fails clearly when a source is missing', () async {
    final config = Config.parse('''
texts: {en: {a: Hello}}
screens: [{source: missing.png, text: a}]
''', baseDir: dir.path);
    expect(
      () => runBuild(config, planBuild(config)),
      throwsA(
        isA<ConfigException>().having(
          (e) => e.message,
          'message',
          contains('missing.png'),
        ),
      ),
    );
  });
}
