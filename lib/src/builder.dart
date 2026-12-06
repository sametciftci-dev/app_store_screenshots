import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import 'config.dart';
import 'renderer.dart';
import 'sizes.dart';

/// One image to produce.
class BuildTask {
  BuildTask(this.screen, this.size, this.lang, this.caption);
  final Screen screen;
  final TargetSize size;
  final String lang;
  final Caption caption;

  /// Caption height shared by every screen of this language and size.
  double? captionHeight;

  String outputPath(String outputDir) =>
      p.join(outputDir, lang, size.id, screen.fileName);
}

/// What a build produced.
class BuildResult {
  BuildResult(this.written, this.warnings);
  final List<String> written;
  final List<String> warnings;
}

/// Picks the tasks for [config], limited to [langs] and [sizes] if given.
///
/// Throws a [ConfigException] for a filter value the config does not have.
List<BuildTask> planBuild(
  Config config, {
  List<String>? langs,
  List<String>? sizes,
}) {
  final selectedLangs = langs == null || langs.isEmpty
      ? config.languages
      : langs;
  for (final lang in selectedLangs) {
    if (!config.languages.contains(lang)) {
      throw ConfigException(
        '--lang',
        'unknown language "$lang". Available: ${config.languages.join(', ')}.',
      );
    }
  }
  final selectedSizes = <TargetSize>[];
  if (sizes == null || sizes.isEmpty) {
    selectedSizes.addAll(config.sizes);
  } else {
    for (final id in sizes) {
      final match = config.sizes.where((s) => s.id == id);
      if (match.isEmpty) {
        throw ConfigException(
          '--size',
          'unknown size "$id". Available: ${config.sizes.map((s) => s.id).join(', ')}.',
        );
      }
      selectedSizes.add(match.first);
    }
  }
  return [
    for (final lang in selectedLangs)
      for (final size in selectedSizes)
        for (final screen in config.screens)
          BuildTask(screen, size, lang, config.texts[lang]![screen.textKey]!),
  ];
}

/// Renders [tasks] in parallel isolates and writes the PNG files.
Future<BuildResult> runBuild(
  Config config,
  List<BuildTask> tasks, {
  int? workers,
  void Function(String path)? onWritten,
}) async {
  // Check sources up front so a missing file fails fast with a clear error.
  for (final t in tasks) {
    final path = t.screen.sourceFor(t.size, t.lang);
    if (!File(path).existsSync()) {
      throw ConfigException(
        'screens[${t.screen.index - 1}].source',
        'file not found: ${p.relative(path)}',
      );
    }
  }
  reserveCaptionHeights(tasks);
  final n = math.max(
    1,
    math.min(workers ?? Platform.numberOfProcessors, tasks.length),
  );
  final batches = List.generate(n, (_) => <BuildTask>[]);
  for (var i = 0; i < tasks.length; i++) {
    batches[i % n].add(tasks[i]);
  }
  final outputDir = config.outputDir;
  final results = await Future.wait([
    for (final batch in batches)
      Isolate.run(() => _renderBatch(batch, outputDir)).then((r) {
        r.written.forEach(onWritten ?? (_) {});
        return r;
      }),
  ]);
  final warnings = <String>{for (final r in results) ...r.warnings}.toList()
    ..sort();
  return BuildResult([for (final r in results) ...r.written], warnings);
}

BuildResult _renderBatch(List<BuildTask> batch, String outputDir) {
  final fonts = FontCache();
  final images = <String, img.Image>{};
  final written = <String>[];
  final warnings = <String>[];
  for (final t in batch) {
    final sourcePath = t.screen.sourceFor(t.size, t.lang);
    final source = images.putIfAbsent(sourcePath, () {
      final decoded = img.decodeImage(File(sourcePath).readAsBytesSync());
      if (decoded == null) {
        throw FormatException('Cannot read image ${p.relative(sourcePath)}.');
      }
      return decoded;
    });
    warnings.addAll(sourceWarnings(source, t.size, sourcePath));
    final canvas = render(
      RenderJob(
        size: t.size,
        caption: t.caption,
        background: t.screen.background,
        style: t.screen.style,
        source: source,
        titleFont: fonts.title(t.screen.style),
        subtitleFont: fonts.subtitle(t.screen.style),
        captionHeight: t.captionHeight,
      ),
    );
    final out = File(t.outputPath(outputDir));
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(canvas.toPng());
    written.add(out.path);
  }
  return BuildResult(written, warnings);
}

/// Sets [BuildTask.captionHeight] to the tallest caption among the tasks
/// that share a language and size.
void reserveCaptionHeights(List<BuildTask> tasks) {
  final fonts = FontCache();
  final tallest = <String, double>{};
  for (final t in tasks) {
    final style = t.screen.style;
    final h = layoutCaption(
      Metrics.of(t.size),
      t.caption,
      style,
      fonts.title(style),
      fonts.subtitle(style),
    ).height;
    final key = '${t.lang}/${t.size.id}';
    tallest[key] = math.max(tallest[key] ?? 0, h);
  }
  for (final t in tasks) {
    t.captionHeight = tallest['${t.lang}/${t.size.id}'];
  }
}

/// Warnings about a source image that will not look right in [size].
List<String> sourceWarnings(img.Image source, TargetSize size, String path) {
  final warnings = <String>[];
  final aspect = source.width / source.height;
  final name = p.relative(path);
  if (size.device.isTablet && aspect < 0.6) {
    warnings.add(
      '$name looks like a phone screenshot but is used for ${size.id}. '
      'Add a "tablet" source for this screen.',
    );
  } else if (!size.device.isTablet && aspect > 0.6) {
    warnings.add(
      '$name looks like a tablet screenshot but is used for ${size.id}.',
    );
  }
  final m = Metrics.of(size);
  final screenWidth =
      size.width * FrameSpec.of(size.device, framed: true).maxWidth;
  if (source.width < screenWidth * 0.85 && m.base > 0) {
    warnings.add(
      '$name is ${source.width}px wide and will be upscaled for ${size.id}; '
      'it may look soft.',
    );
  }
  return warnings;
}
