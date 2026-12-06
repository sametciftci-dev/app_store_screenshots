import 'dart:io';

import 'package:image/image.dart' as img;

import 'canvas.dart';
import 'color.dart';
import 'config.dart';
import 'sizes.dart';
import 'text.dart';
import 'ttf.dart';

/// Loads fonts from disk once per path.
class FontCache {
  final _fonts = <String, TtfFont>{};

  TtfFont title(Style style) => _load(style.titleFont) ?? BundledFonts.bold;
  TtfFont subtitle(Style style) =>
      _load(style.subtitleFont) ?? BundledFonts.regular;

  TtfFont? _load(String? path) {
    if (path == null) return null;
    return _fonts.putIfAbsent(path, () {
      final file = File(path);
      if (!file.existsSync()) throw FileSystemException('Font not found', path);
      try {
        return TtfFont.parse(file.readAsBytesSync());
      } on FormatException catch (e) {
        throw FormatException('$path: ${e.message}');
      }
    });
  }
}

/// The caption laid out for one target size.
class CaptionLayout {
  CaptionLayout(this.title, this.subtitle, this.subtitleOffset);

  final TextBlock title;
  final TextBlock? subtitle;

  /// Distance from the top of the title block to the top of the subtitle.
  final double subtitleOffset;

  double get height =>
      subtitle == null ? title.height : subtitleOffset + subtitle!.height;
}

/// Wraps and sizes [caption] for the canvas described by [m].
CaptionLayout layoutCaption(
  Metrics m,
  Caption caption,
  Style style,
  TtfFont titleFont,
  TtfFont subtitleFont,
) {
  final title = layoutText(
    titleFont,
    caption.title,
    m.titleSize(style.titleSize),
    m.textMaxWidth,
  );
  final text = caption.subtitle;
  if (text == null || text.trim().isEmpty) return CaptionLayout(title, null, 0);
  final subtitle = layoutText(
    subtitleFont,
    text,
    m.subtitleSize(style.subtitleSize),
    m.textMaxWidth,
    lineSpacing: 1.25,
  );
  // title.height includes room for descenders; the gap is measured from
  // the baseline area so one- and two-line titles space the same.
  final offset = title.height - title.size * 0.22 + m.titleGap(title.size);
  return CaptionLayout(title, subtitle, offset);
}

/// Everything needed to draw one output image.
class RenderJob {
  RenderJob({
    required this.size,
    required this.caption,
    required this.background,
    required this.style,
    required this.source,
    required this.titleFont,
    required this.subtitleFont,
    this.captionHeight,
  });

  final TargetSize size;
  final Caption caption;
  final Background background;
  final Style style;
  final img.Image source;
  final TtfFont titleFont;
  final TtfFont subtitleFont;

  /// Height reserved for the caption. Screens of one set share the tallest
  /// caption's height, so their devices line up even when one title wraps
  /// to more lines. `null` uses this caption's own height.
  final double? captionHeight;
}

/// Draws one store image: background, caption on top, framed device below.
Canvas render(RenderJob job) {
  final size = job.size;
  final m = Metrics.of(size);
  final canvas = Canvas(size.width, size.height);

  final bg = job.background;
  if (bg.isGradient) {
    canvas.fillLinearGradient(bg.colors, bg.angle);
  } else {
    canvas.fill(bg.solid);
  }

  final caption = layoutCaption(
    m,
    job.caption,
    job.style,
    job.titleFont,
    job.subtitleFont,
  );
  final reserved = job.captionHeight == null
      ? caption.height
      : (job.captionHeight! > caption.height
            ? job.captionHeight!
            : caption.height);
  // A shorter caption is centered in the reserved space.
  final top = m.textTop + (reserved - caption.height) / 2;
  final centerX = size.width / 2;
  drawTextBlock(canvas, caption.title, centerX, top, job.style.titleColor);
  if (caption.subtitle != null) {
    drawTextBlock(
      canvas,
      caption.subtitle!,
      centerX,
      top + caption.subtitleOffset,
      job.style.subtitleColor,
    );
  }

  final aspect = job.source.width / job.source.height;
  final placement = placeDevice(
    m,
    size.device,
    aspect,
    areaTop: m.textTop + reserved + m.deviceGap,
    framed: job.style.frame,
  );
  drawDevice(canvas, placement, size.device, job.source, job.style);
  return canvas;
}

/// Draws the device body, the screenshot and the camera cut-out.
///
/// The frame is a plain generic shape, not a likeness of any real product.
void drawDevice(
  Canvas canvas,
  DevicePlacement pl,
  DeviceKind kind,
  img.Image source,
  Style style,
) {
  final d = pl.device;
  final shadowBlur = d.width * 0.045;
  canvas.fillShadow(
    d.shift(0, d.width * 0.02),
    pl.outerRadius,
    shadowBlur,
    const Rgba(0, 0, 0, 90),
  );

  if (!style.frame) {
    canvas.drawImage(source, pl.screen, pl.screenRadius);
    return;
  }

  final body = style.frameColor;
  final rimWidth = (d.width * 0.005).clamp(1.5, 12.0);
  final rim = Rgba.lerp(body, Rgba.white, body.luminance > 0.5 ? 0.0 : 0.28);
  final rimInner = Rgba.lerp(body, Rgba.black, 0.35);
  canvas.fillRoundedRect(d, pl.outerRadius, rim);
  canvas.fillRoundedRect(d.inset(rimWidth), pl.outerRadius - rimWidth, body);
  // A thin dark line just outside the screen reads as the glass edge.
  final glassEdge = (d.width * 0.002).clamp(1.0, 4.0);
  canvas.fillRoundedRect(
    pl.screen.inset(-glassEdge),
    pl.screenRadius + glassEdge,
    rimInner,
  );
  canvas.drawImage(source, pl.screen, pl.screenRadius);

  if (!style.camera) return;
  final s = pl.screen;
  const cutout = Rgba(0, 0, 0);
  switch (kind) {
    case DeviceKind.iphone:
      final w = s.width * 0.27;
      final h = s.width * 0.078;
      final top = s.top + s.width * 0.026;
      canvas.fillRoundedRect(Rect(s.centerX - w / 2, top, w, h), h / 2, cutout);
    case DeviceKind.android:
      final r = s.width * 0.019;
      canvas.fillCircle(s.centerX, s.top + s.width * 0.036, r, cutout);
    case DeviceKind.ipad:
      final bezel = s.top - d.top;
      canvas.fillCircle(
        s.centerX,
        d.top + bezel / 2,
        bezel * 0.16,
        Rgba.lerp(body, Rgba.white, 0.12),
      );
  }
}
