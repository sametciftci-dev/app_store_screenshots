import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;

import 'canvas.dart';
import 'color.dart';
import 'text.dart';
import 'ttf.dart';

/// The `screenshots.yaml` that `init` writes.
const exampleConfig = r'''
# app_store_screenshots configuration
# Docs: https://github.com/sametciftci-dev/app_store_screenshots
#
# Quote colors: in YAML an unquoted # starts a comment.

output: output

# Built-in sizes: iphone_6_9, iphone_6_5, ipad_13, android_phone.
# Custom size: {id: promo, width: 1080, height: 1920, device: android}
sizes: [iphone_6_9, iphone_6_5, ipad_13, android_phone]

# Optional. Defaults to every language under texts, in order.
languages: [en, de, tr]

style:
  title_color: "#FFFFFF"
  subtitle_color: "#FFFFFFD9"
  title_size: 1.0       # multiplier on the default size
  subtitle_size: 1.0
  # title_font: fonts/YourFont-Bold.ttf      # any TrueType .ttf
  # subtitle_font: fonts/YourFont-Regular.ttf
  frame: true           # false = rounded screenshot, no device frame
  frame_color: "#16161A"
  camera: true          # camera cut-out on framed devices

texts:
  en:
    today:
      title: Build habits that stick
      subtitle: Check off your day in one tap
    progress:
      title: See your progress
      subtitle: Weekly stats at a glance
    calendar:
      title: Every day counts
      subtitle: Your month in one view
    focus:
      title: Stay in the zone
      subtitle: A focus timer for deep work
  de:
    today:
      title: Gewohnheiten, die bleiben
      subtitle: Hake deinen Tag mit einem Tipp ab
    progress:
      title: Sieh deinen Fortschritt
      subtitle: Wöchentliche Statistiken auf einen Blick
    calendar:
      title: Jeder Tag zählt
      subtitle: Dein ganzer Monat auf einen Blick
    focus:
      title: Bleib konzentriert
      subtitle: Ein Fokus-Timer für tiefe Arbeit
  tr:
    today:
      title: Kalıcı alışkanlıklar edin
      subtitle: Gününü tek dokunuşla tamamla
    progress:
      title: İlerlemeni gör
      subtitle: Haftalık istatistikler tek bakışta
    calendar:
      title: Her gün önemli
      subtitle: Tüm ayın tek ekranda
    focus:
      title: Odakta kal
      subtitle: Derin çalışma için odak zamanlayıcı

# One entry per store image, in order: 01.png, 02.png, ...
# source: one PNG, or a map by device: default, phone, tablet,
#         iphone, android, ipad, or a size id. "{lang}" in a path is
#         replaced by the language; quote such paths:
#         source: "screens/{lang}/today.png"
# background: "#RRGGBB" or {gradient: ["#..", "#.."], angle: 160}
screens:
  - source: {phone: screens/today.png, tablet: screens/today_ipad.png}
    text: today
    background: {gradient: ["#7B6CF6", "#3F2DB5"], angle: 160}
  - source: {phone: screens/progress.png, tablet: screens/progress_ipad.png}
    text: progress
    background: "#16192B"
  - source: {phone: screens/calendar.png, tablet: screens/calendar_ipad.png}
    text: calendar
    background: {gradient: ["#FF8A5B", "#E0457B"], angle: 150}
  - source: {phone: screens/focus.png, tablet: screens/focus_ipad.png}
    text: focus
    background: "#0F8F7E"
    style:
      subtitle_color: "#E6FFFA"
''';

/// Writes `screenshots.yaml` and example screens into [dir].
///
/// Returns the paths written. Existing files are kept unless [force] is set;
/// skipped paths are reported through [onSkip].
List<String> runInit(
  String dir, {
  bool force = false,
  void Function(String)? onSkip,
}) {
  final written = <String>[];
  void write(String relative, List<int> Function() bytes) {
    final file = File(p.join(dir, relative));
    if (file.existsSync() && !force) {
      onSkip?.call(file.path);
      return;
    }
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(bytes());
    written.add(file.path);
  }

  write('screenshots.yaml', () => utf8.encode(exampleConfig));
  for (final name in ExampleScreens.names) {
    write(
      'screens/$name.png',
      () => ExampleScreens.draw(name, tablet: false).toPng(),
    );
    write(
      'screens/${name}_ipad.png',
      () => ExampleScreens.draw(name, tablet: true).toPng(),
    );
  }
  return written;
}

/// Draws the mock habit-tracker screens used as example input.
class ExampleScreens {
  static const names = ['today', 'progress', 'calendar', 'focus'];

  static Canvas draw(String name, {required bool tablet}) {
    final ui = _Ui(
      tablet ? 2048 : 1290,
      tablet ? 2732 : 2796,
      tablet ? 2.6 : 3.0,
      tablet,
    );
    switch (name) {
      case 'today':
        ui.today();
      case 'progress':
        ui.progress();
      case 'calendar':
        ui.calendar();
      case 'focus':
        ui.focus();
      default:
        throw ArgumentError.value(name, 'name');
    }
    return ui.c;
  }
}

const _bg = Rgba(0xF4, 0xF4, 0xF8);
const _card = Rgba(0xFF, 0xFF, 0xFF);
const _ink = Rgba(0x15, 0x16, 0x1C);
const _muted = Rgba(0x8A, 0x8D, 0x99);
const _line = Rgba(0xE6, 0xE6, 0xEE);
const _violet = Rgba(0x6C, 0x5C, 0xF5);
const _green = Rgba(0x2D, 0xB8, 0x7D);
const _orange = Rgba(0xFF, 0x8A, 0x4C);
const _pink = Rgba(0xE8, 0x4E, 0x8A);
const _teal = Rgba(0x13, 0xA8, 0x94);
const _blue = Rgba(0x3B, 0x82, 0xF6);

class _Ui {
  _Ui(int w, int h, this.u, this.tablet) : c = Canvas(w, h) {
    c.fill(_bg);
  }

  final Canvas c;

  /// Pixels per point.
  final double u;
  final bool tablet;

  TtfFont get bold => BundledFonts.bold;
  TtfFont get regular => BundledFonts.regular;

  double get wPt => c.width / u;
  double get margin => tablet ? 40 : 20;
  double get contentW => wPt - 2 * margin;

  Rect r(double x, double y, double w, double h) =>
      Rect(x * u, y * u, w * u, h * u);

  void text(
    String s,
    double x,
    double y,
    double size,
    Rgba color, {
    TtfFont? font,
    String align = 'left',
  }) {
    final f = font ?? regular;
    final px = size * u;
    final width = measure(f, s, px);
    var left = x * u;
    if (align == 'center') left -= width / 2;
    if (align == 'right') left -= width;
    final block = TextBlock(f, px, [TextLine(s, width)], px);
    drawTextBlock(c, block, left + width / 2, y * u, color);
  }

  void statusBar({Rgba color = _ink}) {
    final top = tablet ? 14.0 : 18.0;
    text(
      '9:41',
      margin + (tablet ? 0 : 14),
      top,
      tablet ? 13 : 16,
      color,
      font: bold,
    );
    final right = wPt - margin - (tablet ? 0 : 6);
    c.fillRoundedRect(
      r(right - 25, top + 1, 23, 11.5),
      3.5 * u,
      color.withAlpha(90),
    );
    c.fillRoundedRect(r(right - 23.5, top + 2.5, 17, 8.5), 2.2 * u, color);
    c.fillRoundedRect(
      r(right - 1.2, top + 4.5, 1.6, 4),
      0.8 * u,
      color.withAlpha(90),
    );
    for (var i = 0; i < 4; i++) {
      final h = 3.5 + i * 2.2;
      c.fillRoundedRect(
        r(right - 50 + i * 4.6, top + 12 - h, 3, h),
        0.8 * u,
        color,
      );
    }
  }

  void header(String title, String subtitle) {
    final y = tablet ? 56.0 : 70.0;
    text(subtitle.toUpperCase(), margin, y, 13, _muted, font: bold);
    text(title, margin, y + 22, 34, _ink, font: bold);
  }

  void tabBar(int active) {
    final h = tablet ? 74.0 : 92.0;
    final top = c.height / u - h;
    c.fillRoundedRect(r(0, top, wPt, h + 40), 0, _card);
    c.fillRoundedRect(r(0, top, wPt, 0.6), 0, _line);
    const labels = ['Today', 'Progress', 'Calendar', 'Focus'];
    final slot = (tablet ? 520.0 : wPt) / 4;
    final start = (wPt - slot * 4) / 2;
    for (var i = 0; i < 4; i++) {
      final cx = start + slot * (i + 0.5);
      final color = i == active ? _violet : const Rgba(0xA9, 0xAB, 0xB6);
      final iy = top + 10;
      switch (i) {
        case 0:
          c.fillArc(
            cx * u,
            (iy + 11) * u,
            9 * u,
            2.6 * u,
            0,
            2 * math.pi,
            color,
          );
          c.fillCircle(cx * u, (iy + 11) * u, 3.2 * u, color);
        case 1:
          for (var b = 0; b < 3; b++) {
            final bh = 8.0 + b * 5;
            c.fillRoundedRect(
              r(cx - 9 + b * 7, iy + 20 - bh, 4.6, bh),
              1.4 * u,
              color,
            );
          }
        case 2:
          c.fillRoundedRect(r(cx - 10, iy + 2, 20, 18), 4 * u, color);
          c.fillRoundedRect(r(cx - 7.5, iy + 8, 15, 9.5), 2 * u, _card);
        case 3:
          c.fillArc(
            cx * u,
            (iy + 12) * u,
            8.5 * u,
            2.6 * u,
            0,
            2 * math.pi,
            color,
          );
          c.fillRoundedRect(r(cx - 1.2, iy + 6, 2.4, 7), 1.2 * u, color);
      }
      text(labels[i], cx, iy + 28, 10.5, color, font: bold, align: 'center');
    }
  }

  // ------------------------------------------------------------- screens

  void today() {
    statusBar();
    header('Today', 'Friday, March 14');
    const habits = [
      ('Morning run', '5 km · 12 day streak', _orange, true),
      ('Read 20 pages', 'Evening · 31 day streak', _violet, true),
      ('Drink water', '6 of 8 glasses', _blue, false),
      ('Meditate', '10 min · 7 day streak', _teal, true),
      ('Journal', 'Before bed', _pink, false),
      ('Stretch', '15 min · 4 day streak', _green, false),
      ('No sugar', 'All day · 9 day streak', _orange, true),
      ('Walk 8k steps', '6,240 so far', _blue, false),
      ('Learn Spanish', '15 min · 18 day streak', _violet, true),
      ('Sleep by 11', '3 day streak', _teal, false),
    ];
    var y = tablet ? 140.0 : 150.0;
    // Progress summary card.
    c.fillRoundedRect(r(margin, y, contentW, 92), 22 * u, _violet);
    text('4 of 7 done', margin + 20, y + 22, 22, Rgba.white, font: bold);
    text(
      'Keep going, you are on a roll',
      margin + 20,
      y + 54,
      14,
      const Rgba(255, 255, 255, 210),
    );
    final ringX = margin + contentW - 50;
    c.fillArc(
      ringX * u,
      (y + 46) * u,
      26 * u,
      7 * u,
      0,
      2 * math.pi,
      const Rgba(255, 255, 255, 70),
    );
    c.fillArc(
      ringX * u,
      (y + 46) * u,
      26 * u,
      7 * u,
      0,
      2 * math.pi * 4 / 7,
      Rgba.white,
    );
    y += 116;
    final cols = tablet ? 2 : 1;
    final gap = 14.0;
    final cardW = (contentW - gap * (cols - 1)) / cols;
    const cardH = 78.0;
    for (var i = 0; i < habits.length; i++) {
      final (name, detail, color, done) = habits[i];
      final col = i % cols;
      final row = i ~/ cols;
      final x = margin + col * (cardW + gap);
      final cy = y + row * (cardH + 12);
      c.fillRoundedRect(r(x, cy, cardW, cardH), 20 * u, _card);
      c.fillRoundedRect(
        r(x + 14, cy + 15, 48, 48),
        15 * u,
        color.withAlpha(36),
      );
      c.fillCircle((x + 38) * u, (cy + 39) * u, 9 * u, color);
      text(name, x + 76, cy + 20, 17, _ink, font: bold);
      text(detail, x + 76, cy + 46, 13.5, _muted);
      final checkX = x + cardW - 34;
      if (done) {
        c.fillCircle(checkX * u, (cy + 39) * u, 15 * u, color);
        _check(checkX, cy + 39, Rgba.white);
      } else {
        c.fillArc(
          checkX * u,
          (cy + 39) * u,
          14 * u,
          2.4 * u,
          0,
          2 * math.pi,
          _line,
        );
      }
    }
    tabBar(0);
  }

  void _check(double cx, double cy, Rgba color) {
    // Two rounded strokes approximate a check mark.
    void stroke(double x0, double y0, double x1, double y1) {
      const steps = 24;
      for (var i = 0; i <= steps; i++) {
        final t = i / steps;
        c.fillCircle(
          (x0 + (x1 - x0) * t) * u,
          (y0 + (y1 - y0) * t) * u,
          1.6 * u,
          color,
        );
      }
    }

    stroke(cx - 6, cy, cx - 2, cy + 4.5);
    stroke(cx - 2, cy + 4.5, cx + 6.5, cy - 4.5);
  }

  void progress() {
    statusBar();
    header('Progress', 'This week');
    var y = tablet ? 140.0 : 150.0;
    final chartH = tablet ? 560.0 : 300.0;
    c.fillRoundedRect(r(margin, y, contentW, chartH), 24 * u, _card);
    text('Completion', margin + 22, y + 24, 14, _muted, font: bold);
    text('86%', margin + 22, y + 46, 40, _ink, font: bold);
    text('+12% vs last week', margin + 112, y + 64, 14, _green, font: bold);
    const values = [0.62, 0.8, 0.71, 0.95, 0.88, 1.0, 0.76];
    const days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    final barArea = contentW - 44;
    final slot = barArea / 7;
    final barW = math.min(slot * 0.52, 44.0);
    final baseY = y + chartH - 44;
    final maxH = chartH - 150;
    for (var i = 0; i < 7; i++) {
      final cx = margin + 22 + slot * (i + 0.5);
      final bh = maxH * values[i];
      c.fillRoundedRect(
        r(cx - barW / 2, baseY - maxH, barW, maxH),
        barW / 2 * u,
        _bg,
      );
      c.fillRoundedRect(
        r(cx - barW / 2, baseY - bh, barW, bh),
        barW / 2 * u,
        i == 5 ? _violet : _violet.withAlpha(120),
      );
      text(days[i], cx, baseY + 14, 13, _muted, font: bold, align: 'center');
    }
    y += chartH + 16;
    const stats = [
      ('Best streak', '31 days', _orange),
      ('Completed', '142', _green),
      ('Focus time', '9h 20m', _teal),
      ('Perfect days', '5', _pink),
    ];
    final cols = tablet ? 4 : 2;
    final gap = 12.0;
    final w = (contentW - gap * (cols - 1)) / cols;
    for (var i = 0; i < stats.length; i++) {
      final (label, value, color) = stats[i];
      final x = margin + (i % cols) * (w + gap);
      final sy = y + (i ~/ cols) * (112 + gap);
      c.fillRoundedRect(r(x, sy, w, 112), 20 * u, _card);
      c.fillCircle((x + 26) * u, (sy + 28) * u, 8 * u, color);
      text(label, x + 18, sy + 50, 14, _muted, font: bold);
      text(value, x + 18, sy + 72, 24, _ink, font: bold);
    }
    tabBar(1);
  }

  void calendar() {
    statusBar();
    header('Calendar', 'March 2026');
    var y = tablet ? 140.0 : 150.0;
    final cell = contentW / 7;
    final gridH = 40 + cell * 5 + 20;
    c.fillRoundedRect(r(margin, y, contentW, gridH), 24 * u, _card);
    const week = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];
    for (var i = 0; i < 7; i++) {
      text(
        week[i],
        margin + cell * (i + 0.5),
        y + 18,
        12.5,
        _muted,
        font: bold,
        align: 'center',
      );
    }
    final rnd = math.Random(7);
    for (var d = 0; d < 31; d++) {
      final col = d % 7;
      final row = d ~/ 7;
      final cx = margin + cell * (col + 0.5);
      final cy = y + 48 + cell * (row + 0.5);
      final level = d > 13 ? 0 : 1 + rnd.nextInt(4);
      final radius = math.min(cell * 0.4, tablet ? 36.0 : 22.0);
      if (d == 13) {
        c.fillCircle(cx * u, cy * u, radius * u, _ink);
      } else if (level > 0) {
        c.fillCircle(
          cx * u,
          cy * u,
          radius * u,
          _orange.withAlpha(40 + level * 50),
        );
      }
      text(
        '${d + 1}',
        cx,
        cy - (tablet ? 9 : 7.5),
        tablet ? 17 : 14,
        d == 13 || level >= 3 ? Rgba.white : _ink,
        font: bold,
        align: 'center',
      );
    }
    y += gridH + 16;
    const items = [
      ('Longest streak this month', '14 days', _orange),
      ('Habits completed', '58 of 70', _violet),
      ('Missed days', '1', _pink),
    ];
    for (final (label, value, color) in items) {
      c.fillRoundedRect(r(margin, y, contentW, 62), 18 * u, _card);
      c.fillCircle((margin + 26) * u, (y + 31) * u, 7 * u, color);
      text(label, margin + 46, y + 22, 15.5, _ink, font: bold);
      text(
        value,
        margin + contentW - 20,
        y + 22,
        15.5,
        _muted,
        font: bold,
        align: 'right',
      );
      y += 74;
    }
    tabBar(2);
  }

  void focus() {
    c.fill(const Rgba(0x12, 0x13, 0x1A));
    statusBar(color: Rgba.white);
    final hPt = c.height / u;
    text(
      'FOCUS',
      wPt / 2,
      tablet ? 70 : 84,
      13,
      const Rgba(255, 255, 255, 150),
      font: bold,
      align: 'center',
    );
    text(
      'Deep work',
      wPt / 2,
      tablet ? 92 : 106,
      28,
      Rgba.white,
      font: bold,
      align: 'center',
    );
    final cx = wPt / 2;
    final cy = hPt * 0.42;
    final radius = math.min(wPt * 0.36, 260.0);
    c.fillArc(
      cx * u,
      cy * u,
      radius * u,
      18 * u,
      0,
      2 * math.pi,
      const Rgba(255, 255, 255, 28),
    );
    c.fillArc(cx * u, cy * u, radius * u, 18 * u, 0, 2 * math.pi * 0.62, _teal);
    text('18:24', cx, cy - 30, 60, Rgba.white, font: bold, align: 'center');
    text(
      'of 30 minutes',
      cx,
      cy + 36,
      16,
      const Rgba(255, 255, 255, 150),
      align: 'center',
    );
    final by = cy + radius + 60;
    final bw = math.min(contentW / 2 - 8, 220.0);
    c.fillRoundedRect(
      r(cx - bw - 8, by, bw, 56),
      28 * u,
      const Rgba(255, 255, 255, 30),
    );
    text(
      'Pause',
      cx - 8 - bw / 2,
      by + 18,
      18,
      Rgba.white,
      font: bold,
      align: 'center',
    );
    c.fillRoundedRect(r(cx + 8, by, bw, 56), 28 * u, _teal);
    text(
      'Finish',
      cx + 8 + bw / 2,
      by + 18,
      18,
      Rgba.white,
      font: bold,
      align: 'center',
    );
    text(
      '3 sessions today · 1h 12m',
      cx,
      by + 92,
      15,
      const Rgba(255, 255, 255, 140),
      align: 'center',
    );
  }
}
