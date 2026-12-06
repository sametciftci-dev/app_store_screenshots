import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'color.dart';
import 'ttf.dart';

/// An axis-aligned rectangle in pixels.
class Rect {
  const Rect(this.left, this.top, this.width, this.height);

  final double left;
  final double top;
  final double width;
  final double height;

  double get right => left + width;
  double get bottom => top + height;
  double get centerX => left + width / 2;
  double get centerY => top + height / 2;

  Rect inset(double d) =>
      Rect(left + d, top + d, width - 2 * d, height - 2 * d);
  Rect shift(double dx, double dy) => Rect(left + dx, top + dy, width, height);

  @override
  String toString() => 'Rect($left, $top, ${width}x$height)';
}

/// An RGBA8 drawing surface with anti-aliased shape primitives.
///
/// Colors use straight alpha; drawing is source-over compositing.
class Canvas {
  Canvas(this.width, this.height) : rgba = Uint8List(width * height * 4);

  final int width;
  final int height;
  final Uint8List rgba;

  /// Fills the whole canvas with an opaque [color].
  void fill(Rgba color) {
    for (var i = 0; i < rgba.length; i += 4) {
      rgba[i] = color.r;
      rgba[i + 1] = color.g;
      rgba[i + 2] = color.b;
      rgba[i + 3] = 255;
    }
  }

  /// Fills the canvas with a linear gradient through evenly spaced [colors].
  ///
  /// [angleDegrees] follows CSS: 180 runs top to bottom, 90 left to right.
  void fillLinearGradient(List<Rgba> colors, double angleDegrees) {
    if (colors.length == 1) return fill(colors.first);
    final rad = angleDegrees * math.pi / 180;
    final dx = math.sin(rad);
    final dy = -math.cos(rad);
    // Length of the gradient line so the corners get the end colors (CSS).
    final half = (width * dx.abs() + height * dy.abs()) / 2;
    final cx = width / 2, cy = height / 2;
    final segments = colors.length - 1;
    // Precompute a lookup table to keep the per-pixel loop cheap.
    const steps = 4096;
    final lut = Uint8List(steps * 3);
    for (var i = 0; i < steps; i++) {
      final t = i / (steps - 1) * segments;
      final seg = math.min(t.floor(), segments - 1);
      final c = Rgba.lerp(colors[seg], colors[seg + 1], t - seg);
      lut[i * 3] = c.r;
      lut[i * 3 + 1] = c.g;
      lut[i * 3 + 2] = c.b;
    }
    for (var y = 0; y < height; y++) {
      final py = y + 0.5 - cy;
      for (var x = 0; x < width; x++) {
        final proj = ((x + 0.5 - cx) * dx + py * dy) / (2 * half) + 0.5;
        // Ordered dither of ±0.5 LUT steps hides banding on large canvases.
        final dither = (((x * 7 + y * 13) & 15) / 15 - 0.5) / (steps - 1) * 24;
        final t = (proj + dither).clamp(0.0, 1.0);
        final li = (t * (steps - 1)).round() * 3;
        final o = (y * width + x) * 4;
        rgba[o] = lut[li];
        rgba[o + 1] = lut[li + 1];
        rgba[o + 2] = lut[li + 2];
        rgba[o + 3] = 255;
      }
    }
  }

  void _blend(int x, int y, Rgba c, double coverage) {
    final alpha = coverage * c.a / 255;
    if (alpha <= 0) return;
    final o = (y * width + x) * 4;
    if (alpha >= 1) {
      rgba[o] = c.r;
      rgba[o + 1] = c.g;
      rgba[o + 2] = c.b;
      rgba[o + 3] = 255;
      return;
    }
    final dstA = rgba[o + 3] / 255;
    final outA = alpha + dstA * (1 - alpha);
    if (outA <= 0) return;
    double mix(int src, int dst) =>
        (src * alpha + dst * dstA * (1 - alpha)) / outA;
    rgba[o] = mix(c.r, rgba[o]).round().clamp(0, 255);
    rgba[o + 1] = mix(c.g, rgba[o + 1]).round().clamp(0, 255);
    rgba[o + 2] = mix(c.b, rgba[o + 2]).round().clamp(0, 255);
    rgba[o + 3] = (outA * 255).round().clamp(0, 255);
  }

  /// Signed distance from (px, py) to a rounded rectangle; negative inside.
  static double roundedRectDistance(
    Rect r,
    double radius,
    double px,
    double py,
  ) {
    final hw = r.width / 2, hh = r.height / 2;
    final rad = math.min(radius, math.min(hw, hh));
    final qx = (px - r.centerX).abs() - (hw - rad);
    final qy = (py - r.centerY).abs() - (hh - rad);
    final ox = math.max(qx, 0.0), oy = math.max(qy, 0.0);
    return math.sqrt(ox * ox + oy * oy) + math.min(math.max(qx, qy), 0.0) - rad;
  }

  /// Fills an anti-aliased rounded rectangle.
  void fillRoundedRect(Rect r, double radius, Rgba color) {
    final x0 = math.max(0, r.left.floor());
    final y0 = math.max(0, r.top.floor());
    final x1 = math.min(width, r.right.ceil());
    final y1 = math.min(height, r.bottom.ceil());
    final rad = math.min(radius, math.min(r.width, r.height) / 2);
    for (var y = y0; y < y1; y++) {
      final py = y + 0.5;
      // Rows away from the corners are fully covered between the edges.
      final inStraight = py - r.top >= rad && r.bottom - py >= rad;
      for (var x = x0; x < x1; x++) {
        final px = x + 0.5;
        double cov;
        if (inStraight || (px - r.left >= rad && r.right - px >= rad)) {
          final edge = math.min(
            math.min(px - r.left, r.right - px),
            math.min(py - r.top, r.bottom - py),
          );
          cov = (edge + 0.5).clamp(0.0, 1.0);
        } else {
          cov = (0.5 - roundedRectDistance(r, rad, px, py)).clamp(0.0, 1.0);
        }
        if (cov > 0) _blend(x, y, color, cov);
      }
    }
  }

  /// Draws a soft shadow of a rounded rectangle.
  void fillShadow(Rect r, double radius, double blur, Rgba color) {
    final x0 = math.max(0, (r.left - blur * 2).floor());
    final y0 = math.max(0, (r.top - blur * 2).floor());
    final x1 = math.min(width, (r.right + blur * 2).ceil());
    final y1 = math.min(height, (r.bottom + blur * 2).ceil());
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        final d = roundedRectDistance(r, radius, x + 0.5, y + 0.5);
        // Smooth falloff approximating a gaussian blur of the shape.
        final t = ((d + blur) / (3 * blur)).clamp(0.0, 1.0);
        final cov = 1 - t * t * (3 - 2 * t);
        if (cov > 0) _blend(x, y, color, cov);
      }
    }
  }

  /// Fills an anti-aliased circle.
  void fillCircle(double cx, double cy, double radius, Rgba color) {
    fillRoundedRect(
      Rect(cx - radius, cy - radius, radius * 2, radius * 2),
      radius,
      color,
    );
  }

  /// Draws [source] scaled into [dst] (rounded to whole pixels), clipped to
  /// a rounded rectangle with [radius].
  void drawImage(img.Image source, Rect dst, double radius) {
    final left = dst.left.round();
    final top = dst.top.round();
    final w = dst.width.round();
    final h = dst.height.round();
    if (w <= 0 || h <= 0) return;
    final scaled = (source.width == w && source.height == h)
        ? source
        : img.copyResize(
            source,
            width: w,
            height: h,
            interpolation: w < source.width
                ? img.Interpolation.average
                : img.Interpolation.cubic,
          );
    final px = scaled
        .convert(format: img.Format.uint8, numChannels: 4, alpha: 255)
        .getBytes(order: img.ChannelOrder.rgba);
    final clip = Rect(
      left.toDouble(),
      top.toDouble(),
      w.toDouble(),
      h.toDouble(),
    );
    final rad = math.min(radius, math.min(w, h) / 2);
    for (var y = 0; y < h; y++) {
      final cy = top + y;
      if (cy < 0 || cy >= height) continue;
      final nearRow = y < rad || y >= h - rad;
      for (var x = 0; x < w; x++) {
        final cx = left + x;
        if (cx < 0 || cx >= width) continue;
        var cov = 1.0;
        if (nearRow && (x < rad || x >= w - rad)) {
          cov = (0.5 - roundedRectDistance(clip, rad, cx + 0.5, cy + 0.5))
              .clamp(0.0, 1.0);
          if (cov <= 0) continue;
        }
        final s = (y * w + x) * 4;
        _blend(cx, cy, Rgba(px[s], px[s + 1], px[s + 2], px[s + 3]), cov);
      }
    }
  }

  /// Composites a glyph coverage mask in [color].
  void drawGlyph(GlyphBitmap g, Rgba color) {
    for (var y = 0; y < g.height; y++) {
      final cy = g.top + y;
      if (cy < 0 || cy >= height) continue;
      for (var x = 0; x < g.width; x++) {
        final cx = g.left + x;
        if (cx < 0 || cx >= width) continue;
        final cov = g.coverage[y * g.width + x];
        if (cov > 0) _blend(cx, cy, color, cov);
      }
    }
  }

  /// The canvas as an opaque RGB image (store uploads must not have alpha).
  img.Image toImage() {
    final rgb = Uint8List(width * height * 3);
    for (var i = 0, j = 0; i < rgba.length; i += 4, j += 3) {
      rgb[j] = rgba[i];
      rgb[j + 1] = rgba[i + 1];
      rgb[j + 2] = rgba[i + 2];
    }
    return img.Image.fromBytes(
      width: width,
      height: height,
      bytes: rgb.buffer,
      numChannels: 3,
    );
  }

  /// Encodes the canvas as an RGB PNG.
  Uint8List toPng() => img.encodePng(toImage());
}

/// Extra shapes used by the example screens that `init` generates.
extension CanvasShapes on Canvas {
  /// Fills an anti-aliased ring segment centered on ([cx], [cy]).
  ///
  /// Angles are in radians, clockwise from 12 o'clock.
  void fillArc(
    double cx,
    double cy,
    double radius,
    double thickness,
    double start,
    double sweep,
    Rgba color,
  ) {
    final outer = radius + thickness / 2;
    final inner = radius - thickness / 2;
    final x0 = math.max(0, (cx - outer - 1).floor());
    final x1 = math.min(width, (cx + outer + 1).ceil());
    final y0 = math.max(0, (cy - outer - 1).floor());
    final y1 = math.min(height, (cy + outer + 1).ceil());
    final full = sweep >= 2 * math.pi;
    final capR = thickness / 2;
    final ex = cx + radius * math.sin(start + sweep);
    final ey = cy - radius * math.cos(start + sweep);
    final sx = cx + radius * math.sin(start);
    final sy = cy - radius * math.cos(start);
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        final px = x + 0.5 - cx, py = y + 0.5 - cy;
        final dist = math.sqrt(px * px + py * py);
        var cov = math
            .min(outer - dist + 0.5, dist - inner + 0.5)
            .clamp(0.0, 1.0);
        if (!full && cov > 0) {
          var a = math.atan2(px, -py) - start;
          a %= 2 * math.pi;
          if (a > sweep) cov = 0;
        }
        if (!full) {
          // Round caps at both ends.
          for (final (qx, qy) in [(sx, sy), (ex, ey)]) {
            final dx = x + 0.5 - qx, dy = y + 0.5 - qy;
            final c = (capR - math.sqrt(dx * dx + dy * dy) + 0.5).clamp(
              0.0,
              1.0,
            );
            if (c > cov) cov = c;
          }
        }
        if (cov > 0) _blend(x, y, color, cov);
      }
    }
  }
}
