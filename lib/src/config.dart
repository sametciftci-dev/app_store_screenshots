import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'color.dart';
import 'sizes.dart';

/// A problem in `screenshots.yaml`, with the path of the offending key.
class ConfigException implements Exception {
  ConfigException(this.path, this.message);

  final String path;
  final String message;

  @override
  String toString() => path.isEmpty ? message : '$path: $message';
}

/// Title and optional subtitle of one screen in one language.
class Caption {
  const Caption(this.title, [this.subtitle]);
  final String title;
  final String? subtitle;
}

/// A solid color or linear gradient.
class Background {
  const Background.solid(Rgba color)
    : colors = const [],
      _solid = color,
      angle = 0;
  const Background.gradient(this.colors, this.angle) : _solid = null;

  final Rgba? _solid;
  final List<Rgba> colors;

  /// CSS-style angle in degrees (180 = top to bottom).
  final double angle;

  bool get isGradient => _solid == null;
  Rgba get solid => _solid!;

  /// The colors the title sits on, for contrast checks.
  List<Rgba> get allColors => isGradient ? colors : [_solid!];
}

/// Text and frame styling. Every field can be overridden per screen.
class Style {
  const Style({
    this.titleFont,
    this.subtitleFont,
    this.titleColor = Rgba.white,
    this.subtitleColor = const Rgba(255, 255, 255, 217),
    this.titleSize = 1.0,
    this.subtitleSize = 1.0,
    this.frame = true,
    this.frameColor = const Rgba(0x16, 0x16, 0x1A),
    this.camera = true,
  });

  /// Path to a `.ttf` for titles, or `null` for the bundled Roboto Bold.
  final String? titleFont;

  /// Path to a `.ttf` for subtitles, or `null` for the bundled Roboto Regular.
  final String? subtitleFont;
  final Rgba titleColor;
  final Rgba subtitleColor;

  /// Multiplier on the default title size.
  final double titleSize;

  /// Multiplier on the default subtitle size.
  final double subtitleSize;

  /// Whether to draw a device frame around the screenshot.
  final bool frame;
  final Rgba frameColor;

  /// Whether to draw the camera cut-out on framed devices.
  final bool camera;

  static const keys = {
    'title_font',
    'subtitle_font',
    'title_color',
    'subtitle_color',
    'title_size',
    'subtitle_size',
    'frame',
    'frame_color',
    'camera',
  };

  /// Returns a copy with the keys present in [yaml] replaced.
  Style merge(YamlMap? yaml, String path, String baseDir) {
    if (yaml == null) return this;
    _checkKeys(yaml, keys, path);
    String? font(String key, String? current) {
      final v = yaml[key];
      if (v == null) return current;
      if (v is! String) {
        throw ConfigException('$path.$key', 'must be a file path.');
      }
      return p.normalize(p.join(baseDir, v));
    }

    return Style(
      titleFont: font('title_font', titleFont),
      subtitleFont: font('subtitle_font', subtitleFont),
      titleColor: _color(yaml, 'title_color', path) ?? titleColor,
      subtitleColor: _color(yaml, 'subtitle_color', path) ?? subtitleColor,
      titleSize: _number(yaml, 'title_size', path) ?? titleSize,
      subtitleSize: _number(yaml, 'subtitle_size', path) ?? subtitleSize,
      frame: _bool(yaml, 'frame', path) ?? frame,
      frameColor: _color(yaml, 'frame_color', path) ?? frameColor,
      camera: _bool(yaml, 'camera', path) ?? camera,
    );
  }
}

/// One store screenshot: a source image, a caption key and a background.
class Screen {
  Screen({
    required this.index,
    required this.sources,
    required this.textKey,
    required this.background,
    required this.style,
  });

  /// 1-based position, used for the output file name.
  final int index;

  /// Source image paths keyed by `default`, `phone`, `tablet`, a device kind
  /// or a size id. Paths may contain `{lang}`.
  final Map<String, String> sources;
  final String textKey;
  final Background background;
  final Style style;

  /// File name of this screen's output image, e.g. `01.png`.
  String get fileName => '${index.toString().padLeft(2, '0')}.png';

  /// The source path for [size] in [lang]. More specific keys win:
  /// size id, then device kind, then `phone`/`tablet`, then `default`.
  String sourceFor(TargetSize size, String lang) {
    final keys = [
      size.id,
      size.device.name,
      size.device.isTablet ? 'tablet' : 'phone',
      'default',
    ];
    for (final key in keys) {
      final path = sources[key];
      if (path != null) return path.replaceAll('{lang}', lang);
    }
    throw ConfigException(
      'screens[${index - 1}].source',
      'no source for size "${size.id}". Add a "default" or "${keys[2]}" entry.',
    );
  }
}

/// The parsed contents of `screenshots.yaml`.
class Config {
  Config({
    required this.baseDir,
    required this.outputDir,
    required this.languages,
    required this.sizes,
    required this.texts,
    required this.screens,
    required this.style,
  });

  /// Directory the YAML file lives in; relative paths resolve against it.
  final String baseDir;
  final String outputDir;
  final List<String> languages;
  final List<TargetSize> sizes;

  /// Captions by language, then by text key.
  final Map<String, Map<String, Caption>> texts;
  final List<Screen> screens;
  final Style style;

  static const _topKeys = {
    'output',
    'languages',
    'sizes',
    'style',
    'texts',
    'screens',
  };

  /// Parses [source] (YAML text). [baseDir] is used to resolve relative paths.
  static Config parse(String source, {String baseDir = '.'}) {
    final Object? doc;
    try {
      doc = loadYaml(source);
    } on YamlException catch (e) {
      throw ConfigException(
        '',
        'Invalid YAML: ${e.message} (${e.span?.start.toolString ?? ''})',
      );
    }
    if (doc is! YamlMap) {
      throw ConfigException('', 'The file must be a YAML map.');
    }
    _checkKeys(doc, _topKeys, '');

    final output = doc['output'] ?? 'output';
    if (output is! String) throw ConfigException('output', 'must be a path.');

    final style = const Style().merge(
      _map(doc, 'style', 'style'),
      'style',
      baseDir,
    );
    final texts = _parseTexts(doc);
    final languages = _parseLanguages(doc, texts);
    final sizes = _parseSizes(doc);
    final screens = _parseScreens(doc, style, baseDir);

    for (final screen in screens) {
      for (final lang in languages) {
        if (!texts[lang]!.containsKey(screen.textKey)) {
          throw ConfigException(
            'texts.$lang',
            'missing "${screen.textKey}" (used by screens[${screen.index - 1}]).',
          );
        }
      }
    }

    return Config(
      baseDir: baseDir,
      outputDir: p.normalize(p.join(baseDir, output)),
      languages: languages,
      sizes: sizes,
      texts: texts,
      screens: screens,
      style: style,
    );
  }

  static Map<String, Map<String, Caption>> _parseTexts(YamlMap doc) {
    final raw = _map(doc, 'texts', 'texts');
    if (raw == null || raw.isEmpty) {
      throw ConfigException(
        'texts',
        'add at least one language with captions.',
      );
    }
    final texts = <String, Map<String, Caption>>{};
    for (final entry in raw.entries) {
      final lang = '${entry.key}';
      final path = 'texts.$lang';
      final value = entry.value;
      if (value is! YamlMap) {
        throw ConfigException(path, 'must map text keys to captions.');
      }
      final captions = <String, Caption>{};
      for (final c in value.entries) {
        final key = '${c.key}';
        final v = c.value;
        if (v is String) {
          captions[key] = Caption(v);
        } else if (v is YamlMap) {
          _checkKeys(v, const {'title', 'subtitle'}, '$path.$key');
          final title = v['title'];
          final subtitle = v['subtitle'];
          if (title is! String || title.trim().isEmpty) {
            throw ConfigException('$path.$key.title', 'is required.');
          }
          if (subtitle != null && subtitle is! String) {
            throw ConfigException('$path.$key.subtitle', 'must be text.');
          }
          captions[key] = Caption(title, subtitle as String?);
        } else {
          throw ConfigException(
            '$path.$key',
            'must be a title or {title, subtitle}.',
          );
        }
      }
      texts[lang] = captions;
    }
    return texts;
  }

  static List<String> _parseLanguages(
    YamlMap doc,
    Map<String, Map<String, Caption>> texts,
  ) {
    final raw = doc['languages'];
    if (raw == null) return texts.keys.toList();
    if (raw is! YamlList || raw.isEmpty) {
      throw ConfigException(
        'languages',
        'must be a non-empty list such as [en, de].',
      );
    }
    final langs = [for (final l in raw) '$l'];
    for (final lang in langs) {
      if (!texts.containsKey(lang)) {
        throw ConfigException('languages', '"$lang" has no entry under texts.');
      }
    }
    return langs;
  }

  static List<TargetSize> _parseSizes(YamlMap doc) {
    final raw = doc['sizes'];
    if (raw == null) return TargetSize.builtIn;
    if (raw is! YamlList || raw.isEmpty) {
      throw ConfigException('sizes', 'must be a non-empty list.');
    }
    final sizes = <TargetSize>[];
    for (var i = 0; i < raw.length; i++) {
      final path = 'sizes[$i]';
      final item = raw[i];
      if (item is String) {
        final size = TargetSize.builtInById(item);
        if (size == null) {
          throw ConfigException(
            path,
            'unknown size "$item". Built-in sizes: ${TargetSize.builtIn.map((s) => s.id).join(', ')}.',
          );
        }
        sizes.add(size);
      } else if (item is YamlMap) {
        _checkKeys(item, const {'id', 'width', 'height', 'device'}, path);
        final id = item['id'];
        final width = item['width'];
        final height = item['height'];
        final device = item['device'];
        if (id is! String || !RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(id)) {
          throw ConfigException('$path.id', 'must be a folder-safe name.');
        }
        if (width is! int || width < 100 || width > 8000) {
          throw ConfigException(
            '$path.width',
            'must be a whole number of pixels (100–8000).',
          );
        }
        if (height is! int || height < 100 || height > 8000) {
          throw ConfigException(
            '$path.height',
            'must be a whole number of pixels (100–8000).',
          );
        }
        if (device is! String) {
          throw ConfigException(
            '$path.device',
            'must be iphone, android or ipad.',
          );
        }
        final DeviceKind kind;
        try {
          kind = DeviceKind.parse(device);
        } on FormatException catch (e) {
          throw ConfigException('$path.device', e.message);
        }
        sizes.add(TargetSize(id, width, height, kind));
      } else {
        throw ConfigException(
          path,
          'must be a size id or {id, width, height, device}.',
        );
      }
    }
    final ids = <String>{};
    for (final s in sizes) {
      if (!ids.add(s.id)) {
        throw ConfigException('sizes', 'duplicate size "${s.id}".');
      }
    }
    return sizes;
  }

  static List<Screen> _parseScreens(YamlMap doc, Style style, String baseDir) {
    final raw = doc['screens'];
    if (raw is! YamlList || raw.isEmpty) {
      throw ConfigException('screens', 'add at least one screen.');
    }
    final screens = <Screen>[];
    for (var i = 0; i < raw.length; i++) {
      final path = 'screens[$i]';
      final item = raw[i];
      if (item is! YamlMap) throw ConfigException(path, 'must be a map.');
      _checkKeys(item, const {'source', 'text', 'background', 'style'}, path);

      final sources = <String, String>{};
      final source = item['source'];
      if (source is String) {
        sources['default'] = source;
      } else if (source is YamlMap) {
        const allowed = {
          'default',
          'phone',
          'tablet',
          'iphone',
          'android',
          'ipad',
        };
        for (final e in source.entries) {
          final key = '${e.key}';
          if (e.value is! String) {
            throw ConfigException('$path.source.$key', 'must be a file path.');
          }
          if (!allowed.contains(key) && TargetSize.builtInById(key) == null) {
            // Custom size ids are allowed too; they are checked at build time.
            if (!RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(key)) {
              throw ConfigException('$path.source.$key', 'unknown key.');
            }
          }
          sources[key] = e.value as String;
        }
        if (sources.isEmpty) throw ConfigException('$path.source', 'is empty.');
      } else {
        throw ConfigException(
          '$path.source',
          'is required: a PNG path or a map by device.',
        );
      }
      sources.updateAll((_, v) => p.normalize(p.join(baseDir, v)));

      final text = item['text'];
      if (text is! String) {
        throw ConfigException('$path.text', 'is required: a key under texts.');
      }

      final screenStyle = style.merge(
        _map(item, 'style', '$path.style'),
        '$path.style',
        baseDir,
      );
      screens.add(
        Screen(
          index: i + 1,
          sources: sources,
          textKey: text,
          background: _parseBackground(item['background'], '$path.background'),
          style: screenStyle,
        ),
      );
    }
    return screens;
  }

  static Background _parseBackground(Object? raw, String path) {
    if (raw == null) return const Background.solid(Rgba(0x1F, 0x23, 0x2B));
    if (raw is String) return Background.solid(_parseColor(raw, path));
    if (raw is YamlMap) {
      _checkKeys(raw, const {'gradient', 'angle'}, path);
      final g = raw['gradient'];
      if (g is! YamlList || g.length < 2) {
        throw ConfigException(
          '$path.gradient',
          'must list at least two colors.',
        );
      }
      final colors = [
        for (var i = 0; i < g.length; i++)
          _parseColor('${g[i]}', '$path.gradient[$i]'),
      ];
      final angle = raw['angle'] ?? 180;
      if (angle is! num) {
        throw ConfigException('$path.angle', 'must be a number of degrees.');
      }
      return Background.gradient(colors, angle.toDouble());
    }
    throw ConfigException(
      path,
      'must be a color like "#5B4BDB" or {gradient: [...], angle: 160}.',
    );
  }
}

void _checkKeys(YamlMap map, Set<String> allowed, String path) {
  for (final key in map.keys) {
    if (!allowed.contains('$key')) {
      final where = path.isEmpty ? '$key' : '$path.$key';
      throw ConfigException(
        where,
        'unknown key. Allowed: ${allowed.join(', ')}.',
      );
    }
  }
}

YamlMap? _map(YamlMap parent, String key, String path) {
  final v = parent[key];
  if (v == null) return null;
  if (v is! YamlMap) throw ConfigException(path, 'must be a map.');
  return v;
}

Rgba _parseColor(String value, String path) {
  try {
    return Rgba.parse(value);
  } on FormatException catch (e) {
    throw ConfigException(path, e.message);
  }
}

Rgba? _color(YamlMap map, String key, String path) {
  final v = map[key];
  if (v == null) return null;
  return _parseColor('$v', '$path.$key');
}

double? _number(YamlMap map, String key, String path) {
  final v = map[key];
  if (v == null) return null;
  if (v is! num || v <= 0 || v > 5) {
    throw ConfigException(
      '$path.$key',
      'must be a positive number (1.0 = default).',
    );
  }
  return v.toDouble();
}

bool? _bool(YamlMap map, String key, String path) {
  final v = map[key];
  if (v == null) return null;
  if (v is! bool) throw ConfigException('$path.$key', 'must be true or false.');
  return v;
}
