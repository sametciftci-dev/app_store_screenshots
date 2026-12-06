import 'dart:math' as math;

import 'canvas.dart';

/// The kind of device a target size is drawn for. It picks the frame shape.
enum DeviceKind {
  iphone,
  android,
  ipad;

  bool get isTablet => this == ipad;

  static DeviceKind parse(String value) {
    for (final kind in values) {
      if (kind.name == value) return kind;
    }
    throw FormatException(
      'Unknown device "$value". Use one of: ${values.map((v) => v.name).join(', ')}.',
    );
  }
}

/// An output image size required by a store.
class TargetSize {
  const TargetSize(
    this.id,
    this.width,
    this.height,
    this.device, [
    this.label = '',
  ]);

  /// Folder name under `output/<lang>/`.
  final String id;
  final int width;
  final int height;
  final DeviceKind device;
  final String label;

  /// Store sizes built in by default.
  static const builtIn = <TargetSize>[
    TargetSize(
      'iphone_6_9',
      1320,
      2868,
      DeviceKind.iphone,
      'iPhone 6.9" display',
    ),
    TargetSize(
      'iphone_6_5',
      1284,
      2778,
      DeviceKind.iphone,
      'iPhone 6.5" display',
    ),
    TargetSize('ipad_13', 2064, 2752, DeviceKind.ipad, 'iPad 13" display'),
    TargetSize(
      'android_phone',
      1080,
      1920,
      DeviceKind.android,
      'Google Play phone',
    ),
  ];

  static TargetSize? builtInById(String id) {
    for (final s in builtIn) {
      if (s.id == id) return s;
    }
    return null;
  }

  @override
  String toString() => '$id (${width}x$height)';
}

/// Proportions of a device frame, relative to the device's outer width.
class FrameSpec {
  const FrameSpec({
    required this.bezel,
    required this.outerRadius,
    required this.maxWidth,
  });

  /// Bezel thickness as a fraction of the device width.
  final double bezel;

  /// Corner radius of the device body as a fraction of its width.
  final double outerRadius;

  /// Largest device width as a fraction of the canvas width.
  final double maxWidth;

  static FrameSpec of(DeviceKind kind, {required bool framed}) {
    switch (kind) {
      case DeviceKind.iphone:
        return framed
            ? const FrameSpec(bezel: 0.032, outerRadius: 0.145, maxWidth: 0.80)
            : const FrameSpec(bezel: 0, outerRadius: 0.075, maxWidth: 0.78);
      case DeviceKind.android:
        return framed
            ? const FrameSpec(bezel: 0.03, outerRadius: 0.10, maxWidth: 0.80)
            : const FrameSpec(bezel: 0, outerRadius: 0.06, maxWidth: 0.78);
      case DeviceKind.ipad:
        return framed
            ? const FrameSpec(bezel: 0.042, outerRadius: 0.058, maxWidth: 0.86)
            : const FrameSpec(bezel: 0, outerRadius: 0.035, maxWidth: 0.84);
    }
  }
}

/// Size-dependent measurements shared by every screen of one target size.
class Metrics {
  Metrics._(this.size, this.base);

  /// Derives the metrics for [size]. All values scale with [base], which is
  /// the canvas width capped by its height, so wide tablet canvases do not
  /// get oversized text.
  factory Metrics.of(TargetSize size) =>
      Metrics._(size, math.min(size.width.toDouble(), size.height * 0.46));

  final TargetSize size;

  /// The length every other measurement is a fraction of.
  final double base;

  /// Horizontal safe margin.
  double get padding => (base * 0.07).roundToDouble();

  /// Top of the title block.
  double get textTop => math.max(padding, size.height * 0.05).roundToDouble();

  /// Widest a text line may be.
  double get textMaxWidth => math.min(size.width - 2 * padding, base * 1.25);

  double titleSize(double scale) => base * 0.086 * scale;
  double subtitleSize(double scale) => base * 0.044 * scale;

  /// Gap between title and subtitle, from the title size.
  double titleGap(double titleSize) => titleSize * 0.5;

  /// Gap between the text and the device.
  double get deviceGap => base * 0.065;

  /// Space kept free below the device.
  double get bottomMargin => (base * 0.06).roundToDouble();
}

/// Where the device body and its screen go on the canvas.
class DevicePlacement {
  DevicePlacement(
    this.device,
    this.screen,
    this.outerRadius,
    this.screenRadius,
  );

  final Rect device;
  final Rect screen;
  final double outerRadius;
  final double screenRadius;
}

/// Fits a device whose screen has [screenAspect] (width / height) between
/// [areaTop] and the bottom margin, centered horizontally.
DevicePlacement placeDevice(
  Metrics m,
  DeviceKind kind,
  double screenAspect, {
  required double areaTop,
  required bool framed,
}) {
  final spec = FrameSpec.of(kind, framed: framed);
  final w = m.size.width.toDouble();
  final h = m.size.height.toDouble();
  final b = spec.bezel;
  // Device height / device width for this screen aspect and bezel.
  final ratio = (1 - 2 * b) / screenAspect + 2 * b;
  final availableHeight = math.max(h - m.bottomMargin - areaTop, h * 0.2);
  final dw = math.min(w * spec.maxWidth, availableHeight / ratio);
  final dh = dw * ratio;
  final left = (w - dw) / 2;
  final top = areaTop + math.max(0.0, (availableHeight - dh) / 2);
  final device = Rect(left, top, dw, dh);
  final bezel = dw * b;
  final screen = device.inset(bezel);
  final outer = dw * spec.outerRadius;
  return DevicePlacement(device, screen, outer, math.max(0.0, outer - bezel));
}
