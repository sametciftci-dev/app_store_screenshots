import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;
import 'package:app_store_screenshots/app_store_screenshots.dart';

const version = '0.1.0';

ArgParser _parser() {
  final build = ArgParser()
    ..addOption(
      'config',
      abbr: 'c',
      defaultsTo: 'screenshots.yaml',
      help: 'Path to the config file.',
    )
    ..addMultiOption(
      'lang',
      abbr: 'l',
      help: 'Only build these languages, e.g. --lang en,de.',
    )
    ..addMultiOption(
      'size',
      abbr: 's',
      help: 'Only build these sizes, e.g. --size iphone_6_9.',
    )
    ..addOption(
      'output',
      abbr: 'o',
      help: 'Output directory (overrides the config).',
    )
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this help.');
  final init = ArgParser()
    ..addOption(
      'dir',
      abbr: 'd',
      defaultsTo: '.',
      help: 'Directory to write the example into.',
    )
    ..addFlag(
      'force',
      abbr: 'f',
      negatable: false,
      help: 'Overwrite existing files.',
    )
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this help.');
  return ArgParser()
    ..addCommand('build', build)
    ..addCommand('init', init)
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this help.')
    ..addFlag('version', negatable: false, help: 'Print the version.');
}

void _usage(ArgParser parser) {
  stdout.writeln('''
Generate App Store and Google Play images from app screenshots.

Usage: storeshots <command> [options]
       (also installed as app_store_screenshots)

Commands:
  init     Write an example screenshots.yaml and example screens.
  build    Render output/<lang>/<size>/01.png ...

Run "storeshots <command> --help" for command options.''');
}

Future<void> main(List<String> arguments) async {
  final parser = _parser();
  final ArgResults args;
  try {
    args = parser.parse(arguments);
  } on FormatException catch (e) {
    stderr.writeln(e.message);
    _usage(parser);
    exit(64);
  }
  if (args['version'] as bool) {
    stdout.writeln(version);
    return;
  }
  final command = args.command;
  if (command == null || args['help'] as bool) {
    _usage(parser);
    if (command == null && !(args['help'] as bool)) exit(64);
    return;
  }
  if (command['help'] as bool) {
    stdout.writeln('Usage: storeshots ${command.name} [options]\n');
    stdout.writeln(parser.commands[command.name]!.usage);
    return;
  }
  try {
    switch (command.name) {
      case 'init':
        _init(command);
      case 'build':
        await _build(command);
    }
  } on ConfigException catch (e) {
    stderr.writeln('Error in config: $e');
    exit(65);
  } on FileSystemException catch (e) {
    stderr.writeln('Error: ${e.message}${e.path == null ? '' : ': ${e.path}'}');
    exit(66);
  } on FormatException catch (e) {
    stderr.writeln('Error: ${e.message}');
    exit(65);
  }
}

void _init(ArgResults args) {
  final dir = args['dir'] as String;
  final written = runInit(
    dir,
    force: args['force'] as bool,
    onSkip: (path) =>
        stdout.writeln('  skipped ${p.relative(path)} (exists; use --force)'),
  );
  for (final path in written) {
    stdout.writeln('  wrote ${p.relative(path)}');
  }
  stdout.writeln('\nNext: edit screenshots.yaml, then run "storeshots build".');
}

Future<void> _build(ArgResults args) async {
  final configPath = args['config'] as String;
  final file = File(configPath);
  if (!file.existsSync()) {
    stderr.writeln('No $configPath here. Run "storeshots init" to create one.');
    exit(66);
  }
  var config = Config.parse(
    file.readAsStringSync(),
    baseDir: p.dirname(configPath),
  );
  final output = args['output'] as String?;
  final outputDir = output == null ? config.outputDir : p.normalize(output);
  final tasks = planBuild(
    config,
    langs: _split(args['lang'] as List<String>),
    sizes: _split(args['size'] as List<String>),
  );
  config = Config(
    baseDir: config.baseDir,
    outputDir: outputDir,
    languages: config.languages,
    sizes: config.sizes,
    texts: config.texts,
    screens: config.screens,
    style: config.style,
  );
  final watch = Stopwatch()..start();
  stdout.writeln(
    'Rendering ${tasks.length} images into ${p.relative(outputDir)}/ ...',
  );
  final result = await runBuild(config, tasks);
  for (final path in result.written..sort()) {
    stdout.writeln('  ${p.relative(path)}');
  }
  for (final w in result.warnings) {
    stdout.writeln('Warning: $w');
  }
  stdout.writeln(
    'Done: ${result.written.length} images in '
    '${(watch.elapsedMilliseconds / 1000).toStringAsFixed(1)}s.',
  );
}

/// Accepts both "--lang en --lang de" and "--lang en,de".
List<String> _split(List<String> values) => [
  for (final v in values)
    ...v.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty),
];
