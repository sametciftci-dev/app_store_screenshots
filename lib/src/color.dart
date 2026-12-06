import 'dart:math' as math;

/// An sRGB color with straight (non-premultiplied) alpha, channels 0–255.
class Rgba {
  const Rgba(this.r, this.g, this.b, [this.a = 255]);

  final int r;
  final int g;
  final int b;
  final int a;

  static const black = Rgba(0, 0, 0);
  static const white = Rgba(255, 255, 255);

  /// Parses `#RGB`, `#RGBA`, `#RRGGBB` or `#RRGGBBAA` (the `#` is optional).
  static Rgba parse(String input) {
    var hex = input.trim();
    if (hex.startsWith('#')) hex = hex.substring(1);
    if (hex.length == 3 || hex.length == 4) {
      hex = hex.split('').map((c) => '$c$c').join();
    }
    if ((hex.length != 6 && hex.length != 8) ||
        !RegExp(r'^[0-9a-fA-F]+$').hasMatch(hex)) {
      throw FormatException(
        'Invalid color "$input". Use #RRGGBB or #RRGGBBAA.',
      );
    }
    int ch(int i) => int.parse(hex.substring(i, i + 2), radix: 16);
    return Rgba(ch(0), ch(2), ch(4), hex.length == 8 ? ch(6) : 255);
  }

  /// Linear interpolation between [a] and [b].
  static Rgba lerp(Rgba a, Rgba b, double t) {
    int mix(int x, int y) => (x + (y - x) * t).round().clamp(0, 255);
    return Rgba(mix(a.r, b.r), mix(a.g, b.g), mix(a.b, b.b), mix(a.a, b.a));
  }

  /// Relative luminance in `[0, 1]` (WCAG definition).
  double get luminance {
    double lin(int c) {
      final s = c / 255;
      return s <= 0.03928
          ? s / 12.92
          : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
    }

    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b);
  }

  Rgba withAlpha(int alpha) => Rgba(r, g, b, alpha);

  @override
  bool operator ==(Object other) =>
      other is Rgba &&
      other.r == r &&
      other.g == g &&
      other.b == b &&
      other.a == a;

  @override
  int get hashCode => Object.hash(r, g, b, a);

  @override
  String toString() {
    String h(int v) => v.toRadixString(16).padLeft(2, '0');
    return '#${h(r)}${h(g)}${h(b)}${a == 255 ? '' : h(a)}'.toUpperCase();
  }
}
