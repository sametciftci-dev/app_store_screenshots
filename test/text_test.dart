import 'dart:typed_data';

import 'package:app_store_screenshots/src/text.dart';
import 'package:app_store_screenshots/app_store_screenshots.dart';
import 'package:test/test.dart';

void main() {
  final font = BundledFonts.bold;

  test('bundled font maps Latin, German and Turkish letters', () {
    for (final ch in 'AZaz09äöüßçğıİşÇĞŞÖÜ€'.runes) {
      expect(font.hasGlyph(ch), isTrue, reason: String.fromCharCode(ch));
    }
    expect(font.unitsPerEm, greaterThan(0));
  });

  test('applies pair kerning', () {
    final a = font.glyphIndex('A'.codeUnitAt(0));
    final v = font.glyphIndex('V'.codeUnitAt(0));
    expect(font.kerning(a, v), lessThan(0));
    expect(
      measure(font, 'AV', 100),
      lessThan(measure(font, 'A', 100) + measure(font, 'V', 100)),
    );
  });

  test('rasterizes glyphs into an anti-aliased mask', () {
    final bitmap = font.rasterize(
      font.glyphIndex('O'.codeUnitAt(0)),
      0.05,
      10.3,
      100,
    )!;
    final values = bitmap.coverage;
    expect(values.every((v) => v >= 0 && v <= 1), isTrue);
    expect(values.where((v) => v > 0.99), isNotEmpty);
    expect(values.where((v) => v > 0.05 && v < 0.95), isNotEmpty);
    // The counter of the O is empty.
    final center = (bitmap.height ~/ 2) * bitmap.width + bitmap.width ~/ 2;
    expect(values[center], lessThan(0.01));
    // Composite glyphs (base + accent) produce ink too.
    expect(
      font.rasterize(font.glyphIndex('Ş'.runes.first), 0.05, 0, 100),
      isNotNull,
    );
    expect(
      font.rasterize(font.glyphIndex(' '.codeUnitAt(0)), 0.05, 0, 100),
      isNull,
    );
  });

  test('balances wrapped lines', () {
    final lines = wrapBalanced(
      font,
      'Build habits that really stick',
      100,
      1100,
    );
    expect(lines, hasLength(2));
    final widths = lines.map((l) => measure(font, l, 100)).toList();
    expect((widths[0] - widths[1]).abs(), lessThan(400));
  });

  test('keeps explicit line breaks', () {
    expect(wrapBalanced(font, 'One\nTwo', 100, 5000), ['One', 'Two']);
  });

  test('shrinks text that does not fit', () {
    final block = layoutText(
      font,
      'Donaudampfschifffahrtsgesellschaft',
      120,
      900,
    );
    expect(block.size, lessThan(120));
    expect(block.lines.single.width, lessThanOrEqualTo(900));
  });

  test('rejects CFF fonts with a clear message', () {
    final bytes = 'OTTO'.codeUnits + List.filled(20, 0);
    expect(
      () => TtfFont.parse(Uint8List.fromList(bytes)),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('.ttf'),
        ),
      ),
    );
  });
}
