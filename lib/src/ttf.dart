import 'dart:math' as math;
import 'dart:typed_data';

/// A minimal TrueType (`glyf` outline) font reader.
///
/// Supports what headline rendering needs: `cmap` formats 4 and 12, simple
/// and composite glyphs, horizontal metrics and pair kerning from either the
/// legacy `kern` table or GPOS pair adjustment lookups. CFF-flavoured OpenType
/// fonts (`.otf` with a `CFF ` table) are not supported.
class TtfFont {
  TtfFont._(this._d, this._tables) {
    final head = _table('head');
    unitsPerEm = _d.getUint16(head + 18);
    _locFormat = _d.getInt16(head + 50);
    numGlyphs = _d.getUint16(_table('maxp') + 4);
    final hhea = _table('hhea');
    ascender = _d.getInt16(hhea + 4);
    descender = _d.getInt16(hhea + 6);
    lineGap = _d.getInt16(hhea + 8);
    _numHMetrics = _d.getUint16(hhea + 34);
    _parseCmap();
    _parseKern();
    _parseGposKern();
  }

  /// Parses [bytes] as a TrueType font.
  ///
  /// Throws a [FormatException] if the data is not a TrueType font with
  /// `glyf` outlines.
  factory TtfFont.parse(Uint8List bytes) {
    final d = ByteData.sublistView(bytes);
    if (bytes.length < 12) {
      throw const FormatException('Font file is too short.');
    }
    final tag = d.getUint32(0);
    if (tag == 0x4F54544F) {
      throw const FormatException(
        'CFF-based OpenType fonts (.otf) are not supported; use a .ttf font.',
      );
    }
    if (tag != 0x00010000 && tag != 0x74727565) {
      throw const FormatException('Not a TrueType font.');
    }
    final numTables = d.getUint16(4);
    final tables = <String, int>{};
    for (var i = 0; i < numTables; i++) {
      final rec = 12 + 16 * i;
      final name = String.fromCharCodes(bytes, rec, rec + 4);
      tables[name] = d.getUint32(rec + 8);
    }
    for (final required in [
      'head',
      'maxp',
      'hhea',
      'hmtx',
      'loca',
      'glyf',
      'cmap',
    ]) {
      if (!tables.containsKey(required)) {
        throw FormatException('Font is missing the "$required" table.');
      }
    }
    return TtfFont._(d, tables);
  }

  final ByteData _d;
  final Map<String, int> _tables;

  late final int unitsPerEm;
  late final int numGlyphs;
  late final int ascender;
  late final int descender;
  late final int lineGap;
  late final int _numHMetrics;
  late final int _locFormat;

  final Map<int, int> _cmap = {};
  final Map<int, int> _kern = {};
  final _outlineCache = <int, List<List<_Pt>>>{};
  List<_PairSubtable> _gposPairs = const [];

  int _table(String tag) => _tables[tag]!;

  /// Glyph index for a Unicode [codePoint], or 0 (`.notdef`) if missing.
  int glyphIndex(int codePoint) => _cmap[codePoint] ?? 0;

  /// Whether the font has a glyph for [codePoint].
  bool hasGlyph(int codePoint) => _cmap.containsKey(codePoint);

  /// Horizontal advance of [glyph] in font units.
  int advance(int glyph) {
    final hmtx = _table('hmtx');
    final i = glyph < _numHMetrics ? glyph : _numHMetrics - 1;
    return _d.getUint16(hmtx + 4 * i);
  }

  /// Kerning adjustment between [left] and [right] glyphs, in font units.
  int kerning(int left, int right) {
    final legacy = _kern[(left << 16) | right];
    if (legacy != null) return legacy;
    for (final sub in _gposPairs) {
      final v = sub.lookup(this, left, right);
      if (v != null) return v;
    }
    return 0;
  }

  // ---------------------------------------------------------------- cmap

  void _parseCmap() {
    final cmap = _table('cmap');
    final n = _d.getUint16(cmap + 2);
    int? best;
    var bestScore = -1;
    for (var i = 0; i < n; i++) {
      final rec = cmap + 4 + 8 * i;
      final platform = _d.getUint16(rec);
      final encoding = _d.getUint16(rec + 2);
      final offset = cmap + _d.getUint32(rec + 4);
      final format = _d.getUint16(offset);
      var score = -1;
      if (format == 12 && (platform == 3 && encoding == 10 || platform == 0)) {
        score = 3;
      } else if (format == 4 &&
          (platform == 3 && encoding == 1 || platform == 0)) {
        score = 2;
      }
      if (score > bestScore) {
        bestScore = score;
        best = offset;
      }
    }
    if (best == null) {
      throw const FormatException('Font has no Unicode cmap subtable.');
    }
    final format = _d.getUint16(best);
    if (format == 4) {
      final segX2 = _d.getUint16(best + 6);
      final ends = best + 14;
      final starts = ends + segX2 + 2;
      final deltas = starts + segX2;
      final ranges = deltas + segX2;
      for (var s = 0; s < segX2; s += 2) {
        final end = _d.getUint16(ends + s);
        final start = _d.getUint16(starts + s);
        final delta = _d.getUint16(deltas + s);
        final rangeOffset = _d.getUint16(ranges + s);
        for (var c = start; c <= end && c != 0xFFFF; c++) {
          int g;
          if (rangeOffset == 0) {
            g = (c + delta) & 0xFFFF;
          } else {
            final addr = ranges + s + rangeOffset + 2 * (c - start);
            g = _d.getUint16(addr);
            if (g != 0) g = (g + delta) & 0xFFFF;
          }
          if (g != 0) _cmap[c] = g;
        }
      }
    } else {
      final groups = _d.getUint32(best + 12);
      for (var i = 0; i < groups; i++) {
        final rec = best + 16 + 12 * i;
        final start = _d.getUint32(rec);
        final end = _d.getUint32(rec + 4);
        final glyph = _d.getUint32(rec + 8);
        for (var c = start; c <= end; c++) {
          _cmap[c] = glyph + (c - start);
        }
      }
    }
  }

  // ---------------------------------------------------------------- kerning

  void _parseKern() {
    final kern = _tables['kern'];
    if (kern == null) return;
    if (_d.getUint16(kern) != 0) return;
    final n = _d.getUint16(kern + 2);
    var p = kern + 4;
    for (var t = 0; t < n; t++) {
      final length = _d.getUint16(p + 2);
      final coverage = _d.getUint16(p + 4);
      if (coverage >> 8 == 0 && coverage & 1 == 1) {
        final pairs = _d.getUint16(p + 6);
        for (var i = 0; i < pairs; i++) {
          final rec = p + 14 + 6 * i;
          final key = (_d.getUint16(rec) << 16) | _d.getUint16(rec + 2);
          _kern[key] = _d.getInt16(rec + 4);
        }
      }
      p += length;
    }
  }

  void _parseGposKern() {
    final gpos = _tables['GPOS'];
    if (gpos == null) return;
    final featureList = gpos + _d.getUint16(gpos + 6);
    final lookupList = gpos + _d.getUint16(gpos + 8);
    final lookupIndices = <int>{};
    final featureCount = _d.getUint16(featureList);
    for (var i = 0; i < featureCount; i++) {
      final rec = featureList + 2 + 6 * i;
      final tag = String.fromCharCodes([
        _d.getUint8(rec),
        _d.getUint8(rec + 1),
        _d.getUint8(rec + 2),
        _d.getUint8(rec + 3),
      ]);
      if (tag != 'kern') continue;
      final feature = featureList + _d.getUint16(rec + 4);
      final count = _d.getUint16(feature + 2);
      for (var j = 0; j < count; j++) {
        lookupIndices.add(_d.getUint16(feature + 4 + 2 * j));
      }
    }
    final subs = <_PairSubtable>[];
    for (final index in lookupIndices.toList()..sort()) {
      final lookup = lookupList + _d.getUint16(lookupList + 2 + 2 * index);
      final type = _d.getUint16(lookup);
      final subCount = _d.getUint16(lookup + 4);
      for (var s = 0; s < subCount; s++) {
        var sub = lookup + _d.getUint16(lookup + 6 + 2 * s);
        var subType = type;
        if (type == 9) {
          subType = _d.getUint16(sub + 2);
          sub = sub + _d.getUint32(sub + 4);
        }
        if (subType != 2) continue;
        final format = _d.getUint16(sub);
        if (format == 1 || format == 2) subs.add(_PairSubtable(sub, format));
      }
    }
    _gposPairs = subs;
  }

  int _coverageIndex(int coverage, int glyph) {
    final format = _d.getUint16(coverage);
    if (format == 1) {
      var lo = 0, hi = _d.getUint16(coverage + 2) - 1;
      while (lo <= hi) {
        final mid = (lo + hi) >> 1;
        final g = _d.getUint16(coverage + 4 + 2 * mid);
        if (g == glyph) return mid;
        if (g < glyph) {
          lo = mid + 1;
        } else {
          hi = mid - 1;
        }
      }
      return -1;
    }
    if (format == 2) {
      var lo = 0, hi = _d.getUint16(coverage + 2) - 1;
      while (lo <= hi) {
        final mid = (lo + hi) >> 1;
        final rec = coverage + 4 + 6 * mid;
        final start = _d.getUint16(rec);
        final end = _d.getUint16(rec + 2);
        if (glyph < start) {
          hi = mid - 1;
        } else if (glyph > end) {
          lo = mid + 1;
        } else {
          return _d.getUint16(rec + 4) + glyph - start;
        }
      }
    }
    return -1;
  }

  int _classOf(int classDef, int glyph) {
    final format = _d.getUint16(classDef);
    if (format == 1) {
      final start = _d.getUint16(classDef + 2);
      final count = _d.getUint16(classDef + 4);
      final i = glyph - start;
      if (i < 0 || i >= count) return 0;
      return _d.getUint16(classDef + 6 + 2 * i);
    }
    if (format == 2) {
      var lo = 0, hi = _d.getUint16(classDef + 2) - 1;
      while (lo <= hi) {
        final mid = (lo + hi) >> 1;
        final rec = classDef + 4 + 6 * mid;
        if (glyph < _d.getUint16(rec)) {
          hi = mid - 1;
        } else if (glyph > _d.getUint16(rec + 2)) {
          lo = mid + 1;
        } else {
          return _d.getUint16(rec + 4);
        }
      }
    }
    return 0;
  }

  // ---------------------------------------------------------------- glyf

  int _glyphOffset(int glyph) {
    final loca = _table('loca');
    if (_locFormat == 0) return _d.getUint16(loca + 2 * glyph) * 2;
    return _d.getUint32(loca + 4 * glyph);
  }

  int _glyphLength(int glyph) => _glyphOffset(glyph + 1) - _glyphOffset(glyph);

  /// The contours of [glyph] in font units (y up). Composite glyphs are
  /// flattened into their components.
  List<List<_Pt>> _contours(int glyph, [int depth = 0]) {
    final cached = _outlineCache[glyph];
    if (cached != null) return cached;
    if (glyph >= numGlyphs || depth > 8 || _glyphLength(glyph) == 0) {
      return const [];
    }
    final off = _table('glyf') + _glyphOffset(glyph);
    final nContours = _d.getInt16(off);
    final result = nContours >= 0
        ? _simple(off, nContours)
        : _composite(off, depth);
    _outlineCache[glyph] = result;
    return result;
  }

  List<List<_Pt>> _simple(int off, int nContours) {
    if (nContours == 0) return const [];
    final endPts = [
      for (var i = 0; i < nContours; i++) _d.getUint16(off + 10 + 2 * i),
    ];
    var p = off + 10 + 2 * nContours;
    p += 2 + _d.getUint16(p);
    final nPts = endPts.last + 1;
    final flags = Uint8List(nPts);
    for (var i = 0; i < nPts;) {
      final f = _d.getUint8(p++);
      flags[i++] = f;
      if (f & 8 != 0) {
        var repeat = _d.getUint8(p++);
        while (repeat-- > 0 && i < nPts) {
          flags[i++] = f;
        }
      }
    }
    final xs = Int32List(nPts);
    var x = 0;
    for (var i = 0; i < nPts; i++) {
      final f = flags[i];
      if (f & 2 != 0) {
        final dx = _d.getUint8(p++);
        x += f & 16 != 0 ? dx : -dx;
      } else if (f & 16 == 0) {
        x += _d.getInt16(p);
        p += 2;
      }
      xs[i] = x;
    }
    var y = 0;
    final contours = <List<_Pt>>[];
    var start = 0;
    var c = 0;
    var current = <_Pt>[];
    for (var i = 0; i < nPts; i++) {
      final f = flags[i];
      if (f & 4 != 0) {
        final dy = _d.getUint8(p++);
        y += f & 32 != 0 ? dy : -dy;
      } else if (f & 32 == 0) {
        y += _d.getInt16(p);
        p += 2;
      }
      current.add(_Pt(xs[i].toDouble(), y.toDouble(), f & 1 != 0));
      if (i == endPts[c]) {
        contours.add(current);
        current = <_Pt>[];
        start = i + 1;
        c++;
      }
    }
    assert(start == nPts);
    return contours;
  }

  List<List<_Pt>> _composite(int off, int depth) {
    final result = <List<_Pt>>[];
    var p = off + 10;
    int flags;
    do {
      flags = _d.getUint16(p);
      final glyph = _d.getUint16(p + 2);
      p += 4;
      int arg1, arg2;
      if (flags & 1 != 0) {
        arg1 = _d.getInt16(p);
        arg2 = _d.getInt16(p + 2);
        p += 4;
      } else {
        arg1 = _d.getInt8(p);
        arg2 = _d.getInt8(p + 1);
        p += 2;
      }
      var a = 1.0, b = 0.0, c = 0.0, d = 1.0;
      if (flags & 8 != 0) {
        a = d = _f2dot14(p);
        p += 2;
      } else if (flags & 0x40 != 0) {
        a = _f2dot14(p);
        d = _f2dot14(p + 2);
        p += 4;
      } else if (flags & 0x80 != 0) {
        a = _f2dot14(p);
        b = _f2dot14(p + 2);
        c = _f2dot14(p + 4);
        d = _f2dot14(p + 6);
        p += 8;
      }
      // Point-matching placement (ARGS_ARE_XY_VALUES unset) is rare in
      // Latin fonts; it is treated as no offset.
      final dx = flags & 2 != 0 ? arg1.toDouble() : 0.0;
      final dy = flags & 2 != 0 ? arg2.toDouble() : 0.0;
      for (final contour in _contours(glyph, depth + 1)) {
        result.add([
          for (final pt in contour)
            _Pt(a * pt.x + c * pt.y + dx, b * pt.x + d * pt.y + dy, pt.on),
        ]);
      }
    } while (flags & 0x20 != 0);
    return result;
  }

  double _f2dot14(int p) => _d.getInt16(p) / 16384.0;

  /// Rasterizes [glyph] at [scale] (pixels per font unit), with its origin
  /// (baseline, left side bearing origin) at the fractional pixel position
  /// [originX], [originY]. Returns `null` for empty glyphs such as spaces.
  GlyphBitmap? rasterize(
    int glyph,
    double scale,
    double originX,
    double originY,
  ) {
    final contours = _contours(glyph);
    if (contours.isEmpty) return null;
    var minX = double.infinity, minY = double.infinity;
    var maxX = -double.infinity, maxY = -double.infinity;
    for (final contour in contours) {
      for (final pt in contour) {
        final x = originX + pt.x * scale;
        final y = originY - pt.y * scale;
        minX = math.min(minX, x);
        maxX = math.max(maxX, x);
        minY = math.min(minY, y);
        maxY = math.max(maxY, y);
      }
    }
    final left = minX.floor() - 1;
    final top = minY.floor() - 1;
    final width = maxX.ceil() - left + 2;
    final height = maxY.ceil() - top + 2;
    final raster = _Rasterizer(width, height);
    for (final contour in contours) {
      final pts = [
        for (final pt in contour)
          _Pt(
            originX + pt.x * scale - left,
            originY - pt.y * scale - top,
            pt.on,
          ),
      ];
      _drawContour(raster, pts);
    }
    return GlyphBitmap(left, top, width, height, raster.accumulate());
  }

  static void _drawContour(_Rasterizer r, List<_Pt> raw) {
    if (raw.length < 2) return;
    // Insert implied on-curve points between consecutive off-curve points.
    final pts = <_Pt>[];
    for (var i = 0; i < raw.length; i++) {
      final cur = raw[i];
      final next = raw[(i + 1) % raw.length];
      pts.add(cur);
      if (!cur.on && !next.on) {
        pts.add(_Pt((cur.x + next.x) / 2, (cur.y + next.y) / 2, true));
      }
    }
    final first = pts.indexWhere((p) => p.on);
    if (first < 0) return;
    final n = pts.length;
    var cur = pts[first];
    final start = cur;
    var i = 1;
    while (i <= n) {
      final p = pts[(first + i) % n];
      if (p.on) {
        r.line(cur.x, cur.y, p.x, p.y);
        cur = p;
        i++;
      } else {
        final end = pts[(first + i + 1) % n];
        r.quad(cur.x, cur.y, p.x, p.y, end.x, end.y);
        cur = end;
        i += 2;
      }
    }
    if (cur.x != start.x || cur.y != start.y) {
      r.line(cur.x, cur.y, start.x, start.y);
    }
  }
}

class _PairSubtable {
  _PairSubtable(this.offset, this.format);
  final int offset;
  final int format;

  static int _valueSize(int vf) {
    var n = 0;
    for (var v = vf; v != 0; v >>= 1) {
      if (v & 1 == 1) n++;
    }
    return 2 * n;
  }

  static int? _xAdvance(ByteData d, int record, int vf) {
    if (vf & 4 == 0) return null;
    var skip = 0;
    if (vf & 1 != 0) skip += 2;
    if (vf & 2 != 0) skip += 2;
    return d.getInt16(record + skip);
  }

  int? lookup(TtfFont font, int left, int right) {
    final d = font._d;
    final coverage = offset + d.getUint16(offset + 2);
    final index = font._coverageIndex(coverage, left);
    if (index < 0) return null;
    final vf1 = d.getUint16(offset + 4);
    final vf2 = d.getUint16(offset + 6);
    final size1 = _valueSize(vf1);
    final size2 = _valueSize(vf2);
    if (format == 1) {
      final pairSet = offset + d.getUint16(offset + 10 + 2 * index);
      final count = d.getUint16(pairSet);
      final recordSize = 2 + size1 + size2;
      var lo = 0, hi = count - 1;
      while (lo <= hi) {
        final mid = (lo + hi) >> 1;
        final rec = pairSet + 2 + recordSize * mid;
        final second = d.getUint16(rec);
        if (second == right) return _xAdvance(d, rec + 2, vf1) ?? 0;
        if (second < right) {
          lo = mid + 1;
        } else {
          hi = mid - 1;
        }
      }
      return null;
    }
    final classDef1 = offset + d.getUint16(offset + 8);
    final classDef2 = offset + d.getUint16(offset + 10);
    final class2Count = d.getUint16(offset + 14);
    final c1 = font._classOf(classDef1, left);
    final c2 = font._classOf(classDef2, right);
    final rec = offset + 16 + (c1 * class2Count + c2) * (size1 + size2);
    return _xAdvance(d, rec, vf1) ?? 0;
  }
}

class _Pt {
  const _Pt(this.x, this.y, this.on);
  final double x;
  final double y;
  final bool on;
}

/// An anti-aliased coverage mask for one glyph, positioned in pixels.
class GlyphBitmap {
  GlyphBitmap(this.left, this.top, this.width, this.height, this.coverage);
  final int left;
  final int top;
  final int width;
  final int height;

  /// Row-major coverage values in `[0, 1]`.
  final Float32List coverage;
}

/// Signed-area accumulation rasterizer (after font-rs by Raph Levien).
class _Rasterizer {
  _Rasterizer(this.w, this.h) : a = Float32List(w * h + 4);
  final int w;
  final int h;
  final Float32List a;

  void line(double x0, double y0, double x1, double y1) {
    if ((y0 - y1).abs() <= 1e-9) return;
    double dir;
    if (y0 < y1) {
      dir = 1.0;
    } else {
      dir = -1.0;
      final tx = x0, ty = y0;
      x0 = x1;
      y0 = y1;
      x1 = tx;
      y1 = ty;
    }
    final dxdy = (x1 - x0) / (y1 - y0);
    var x = x0;
    final yStart = y0 < 0 ? 0 : y0.floor();
    if (y0 < 0) x -= y0 * dxdy;
    final yEnd = math.min(h, y1.ceil());
    for (var y = yStart; y < yEnd; y++) {
      final lineStart = y * w;
      final dy = math.min((y + 1).toDouble(), y1) - math.max(y.toDouble(), y0);
      final xNext = x + dxdy * dy;
      final d = dy * dir;
      final xa = x < xNext ? x : xNext;
      final xb = x < xNext ? xNext : x;
      final xaFloor = xa.floorToDouble();
      final xai = xaFloor.toInt();
      final xbCeil = xb.ceilToDouble();
      final xbi = xbCeil.toInt();
      final base = lineStart + xai;
      if (base < 0) {
        x = xNext;
        continue;
      }
      if (xbi <= xai + 1) {
        final xmf = 0.5 * (x + xNext) - xaFloor;
        a[base] += d - d * xmf;
        a[base + 1] += d * xmf;
      } else {
        final s = 1.0 / (xb - xa);
        final xaf = xa - xaFloor;
        final a0 = 0.5 * s * (1.0 - xaf) * (1.0 - xaf);
        final xbf = xb - xbCeil + 1.0;
        final am = 0.5 * s * xbf * xbf;
        a[base] += d * a0;
        if (xbi == xai + 2) {
          a[base + 1] += d * (1.0 - a0 - am);
        } else {
          final a1 = s * (1.5 - xaf);
          a[base + 1] += d * (a1 - a0);
          for (var xi = xai + 2; xi < xbi - 1; xi++) {
            a[lineStart + xi] += d * s;
          }
          final a2 = a1 + (xbi - xai - 3) * s;
          a[lineStart + xbi - 1] += d * (1.0 - a2 - am);
        }
        a[lineStart + xbi] += d * am;
      }
      x = xNext;
    }
  }

  void quad(double x0, double y0, double x1, double y1, double x2, double y2) {
    final devX = x0 - 2 * x1 + x2;
    final devY = y0 - 2 * y1 + y2;
    final dd = devX * devX + devY * devY;
    final n = 1 + math.sqrt(math.sqrt(3 * dd)).floor();
    var px = x0, py = y0;
    final step = 1.0 / n;
    var t = 0.0;
    for (var i = 0; i < n - 1; i++) {
      t += step;
      final mt = 1 - t;
      final nx = mt * mt * x0 + 2 * mt * t * x1 + t * t * x2;
      final ny = mt * mt * y0 + 2 * mt * t * y1 + t * t * y2;
      line(px, py, nx, ny);
      px = nx;
      py = ny;
    }
    line(px, py, x2, y2);
  }

  Float32List accumulate() {
    final out = Float32List(w * h);
    var acc = 0.0;
    for (var i = 0; i < w * h; i++) {
      acc += a[i];
      final v = acc.abs();
      out[i] = v > 1 ? 1 : v;
    }
    return out;
  }
}
