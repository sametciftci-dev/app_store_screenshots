import 'dart:convert';
import 'dart:math' as math;

import 'canvas.dart';
import 'color.dart';
import 'fonts/roboto.g.dart';
import 'ttf.dart';

/// Bundled fonts, decoded lazily.
abstract final class BundledFonts {
  static final TtfFont bold = TtfFont.parse(base64.decode(robotoBoldBase64));
  static final TtfFont regular = TtfFont.parse(
    base64.decode(robotoRegularBase64),
  );
}

/// One laid-out line of text.
class TextLine {
  TextLine(this.text, this.width);
  final String text;
  final double width;
}

/// A block of wrapped, centered text at a fixed pixel size.
class TextBlock {
  TextBlock(this.font, this.size, this.lines, this.lineHeight);

  final TtfFont font;
  final double size;
  final List<TextLine> lines;

  /// Distance between baselines in pixels.
  final double lineHeight;

  double get scale => size / font.unitsPerEm;

  /// Distance from the block's top to the first baseline. Uses roughly the
  /// cap height, so the block's top is where capital letters start.
  double get firstBaseline => size * 0.72;

  /// Height from the top of the capitals on the first line to the bottom of
  /// the descenders on the last line.
  double get height {
    if (lines.isEmpty) return 0;
    return firstBaseline + (lines.length - 1) * lineHeight + size * 0.22;
  }
}

/// Measures the advance width of [text] at [size] pixels, including kerning.
double measure(TtfFont font, String text, double size) {
  final scale = size / font.unitsPerEm;
  var w = 0.0;
  int? prev;
  for (final rune in text.runes) {
    final g = font.glyphIndex(rune);
    if (prev != null) w += font.kerning(prev, g) * scale;
    w += font.advance(g) * scale;
    prev = g;
  }
  return w;
}

List<String> _wrap(
  TtfFont font,
  String paragraph,
  double size,
  double maxWidth,
) {
  final words = paragraph
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  final lines = <String>[];
  var current = '';
  for (final word in words) {
    final candidate = current.isEmpty ? word : '$current $word';
    if (current.isEmpty || measure(font, candidate, size) <= maxWidth) {
      current = candidate;
    } else {
      lines.add(current);
      current = word;
    }
  }
  if (current.isNotEmpty) lines.add(current);
  return lines;
}

/// Wraps [text] (which may contain explicit `\n` breaks) to [maxWidth].
///
/// Lines are balanced: the width is narrowed as long as the line count stays
/// the same, which avoids a single orphaned word on the last line.
List<String> wrapBalanced(
  TtfFont font,
  String text,
  double size,
  double maxWidth,
) {
  final result = <String>[];
  for (final paragraph in text.split('\n')) {
    var lines = _wrap(font, paragraph, size, maxWidth);
    if (lines.length > 1) {
      var lo = maxWidth * 0.5, hi = maxWidth;
      for (var i = 0; i < 12; i++) {
        final mid = (lo + hi) / 2;
        final attempt = _wrap(font, paragraph, size, mid);
        final widest = attempt
            .map((l) => measure(font, l, size))
            .reduce(math.max);
        if (attempt.length == lines.length && widest <= mid + 0.01) {
          hi = mid;
        } else {
          lo = mid;
        }
      }
      lines = _wrap(font, paragraph, size, hi);
    }
    result.addAll(lines);
  }
  return result;
}

/// Lays out [text] so it fits [maxWidth] in at most [maxLines] lines,
/// shrinking from [size] if needed (never below 45% of it).
TextBlock layoutText(
  TtfFont font,
  String text,
  double size,
  double maxWidth, {
  int maxLines = 3,
  double lineSpacing = 1.12,
}) {
  var s = size;
  while (true) {
    final lines = wrapBalanced(font, text, s, maxWidth);
    final widest = lines.isEmpty
        ? 0.0
        : lines.map((l) => measure(font, l, s)).reduce(math.max);
    final fits = lines.length <= maxLines && widest <= maxWidth;
    if (fits || s <= size * 0.45) {
      return TextBlock(font, s, [
        for (final l in lines) TextLine(l, measure(font, l, s)),
      ], s * lineSpacing);
    }
    s *= 0.94;
  }
}

/// Draws [block] centered horizontally on [centerX], with its top at [top].
void drawTextBlock(
  Canvas canvas,
  TextBlock block,
  double centerX,
  double top,
  Rgba color,
) {
  final font = block.font;
  final scale = block.scale;
  var baseline = top + block.firstBaseline;
  for (final line in block.lines) {
    var x = centerX - line.width / 2;
    int? prev;
    for (final rune in line.text.runes) {
      final g = font.glyphIndex(rune);
      if (prev != null) x += font.kerning(prev, g) * scale;
      final bitmap = font.rasterize(g, scale, x, baseline);
      if (bitmap != null) canvas.drawGlyph(bitmap, color);
      x += font.advance(g) * scale;
      prev = g;
    }
    baseline += block.lineHeight;
  }
}
