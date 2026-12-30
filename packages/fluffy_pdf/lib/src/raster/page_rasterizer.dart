import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/content/display_list.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/graphics/path_buffer.dart';
import 'package:fluffy_pdf/src/raster/glyph_atlas.dart';

/// Whether [PageRasterizer] can draw everything that the operations [ops] do.
bool canRasterize(Int32List ops) {
  var at = 0;
  while (at < ops.length) {
    switch (ops[at]) {
      case DrawOp.fill || DrawOp.stroke:
        if (ops[at + 2] >> DrawFlags.blendShift != 0) return false;
        at += 4;
      case DrawOp.glyphs:
        if (ops[at + 3] != 0) return false;
        at += 4;
      case DrawOp.save || DrawOp.restore:
        at++;
      case DrawOp.clip:
        at += 3;
      default:
        return false;
    }
  }
  return true;
}

/// Draws the paths of a page into pixels.
///
/// This is for pages with so many paths that a GPU spends longer cutting them
/// into triangles than this takes to draw them. Every edge adds the exact area
/// it covers to the pixels it crosses, so the cost follows the length of the
/// outlines, and pages can be cut into strips that are drawn side by side.
final class PageRasterizer {
  int _width = 0;
  int _height = 0;
  int _stride = 0;

  /// The size once more, since [_line] would allocate a number each time it
  /// turned these into one.
  double _right = 0;
  double _bottom = 0;
  Uint32List _pixels = Uint32List(0);
  Float32List _cells = Float32List(0);

  /// The first and the last pixel that an edge touched in each row.
  Int32List _from = Int32List(0);
  Int32List _to = Int32List(0);
  int _firstRow = 0;
  int _lastRow = 0;

  /// How much of each pixel the clip lets through, or null for all of it.
  Uint8List? _clip;

  // The part of the strip that the clip leaves.
  int _clipLeft = 0;
  int _clipTop = 0;
  int _clipRight = 0;
  int _clipBottom = 0;

  double _scale = 1;
  double _dx = 0;
  double _dy = 0;

  /// Draws the rectangle of [width] by [height] pixels whose corner is at
  /// ([left], [top]) on the page at [scale] pixels to the point. The pixels
  /// are RGBA over [paper], an opaque color.
  ///
  /// [sprites] are the glyphs of the page at the same scale. The pixels are
  /// written to [target], if there is one.
  Uint8List draw(
    PageOps page,
    GlyphSprites sprites,
    double scale,
    int left,
    int top,
    int width,
    int height,
    int paper, {
    Uint32List? target,
  }) {
    _width = width;
    _height = height;
    _stride = width + 3;
    _right = width.toDouble();
    _bottom = height.toDouble();
    _scale = scale;
    _dx = -left.toDouble();
    _dy = -top.toDouble();
    final pixels = _pixels = target ?? Uint32List(width * height);
    pixels.fillRange(0, pixels.length, _swapped(paper));
    if (_cells.length < _stride * height) {
      _cells = Float32List(_stride * height);
    }
    if (_from.length < height) {
      _from = Int32List(height);
      _to = Int32List(height);
    }
    _from.fillRange(0, height, _stride);
    _to.fillRange(0, height, -1);
    _firstRow = height;
    _lastRow = -1;
    _clip = null;
    _clipLeft = _clipTop = 0;
    _clipRight = width;
    _clipBottom = height;
    _run(page, sprites);
    return Uint8List.sublistView(pixels);
  }

  /// `0xAARRGGBB` as a pixel whose bytes in memory are R, G, B and A.
  static int _swapped(int color) =>
      0xFF000000 |
      ((color & 255) << 16) |
      (color & 0xFF00) |
      ((color >> 16) & 255);

  void _run(PageOps page, GlyphSprites sprites) {
    final ops = page.ops;
    final numbers = page.numbers;
    var number = 0;
    var verb = 0;
    var point = 0;
    // The outlines of glyphs that are too large for sprites come in order.
    var outline = 0;
    var outlineVerb = 0;
    var outlinePoint = 0;
    final saved = <(Uint8List?, int, int, int, int)>[];
    var at = 0;
    while (at < ops.length) {
      switch (ops[at]) {
        case DrawOp.fill:
          final end = verb + ops[at + 3];
          point = _fill(
            page,
            verb,
            end,
            point,
            ops[at + 1],
            isEvenOdd: ops[at + 2] & DrawFlags.evenOdd != 0,
          );
          verb = end;
          at += 4;
        case DrawOp.stroke:
          final end = verb + ops[at + 3];
          final flags = ops[at + 2];
          point = _stroke(
            page,
            verb,
            end,
            point,
            ops[at + 1],
            width: numbers[number],
            miter: numbers[number + 1],
            cap: (flags >> DrawFlags.capShift) & 3,
            join: (flags >> DrawFlags.joinShift) & 3,
          );
          number += 2;
          verb = end;
          at += 4;
        case DrawOp.glyphs:
          final start = ops[at + 1];
          final end = start + ops[at + 2];
          _glyphs(page.glyphColors, sprites, start, end);
          while (outline < sprites.outlines.length &&
              sprites.outlines[outline] < end) {
            final verbEnd = outlineVerb + sprites.outlines[outline + 1];
            outlinePoint = _trace(
              sprites.verbs,
              sprites.points,
              outlineVerb,
              verbEnd,
              outlinePoint,
            );
            _paint(
              page.glyphColors[sprites.outlines[outline]],
              isEvenOdd: false,
            );
            outlineVerb = verbEnd;
            outline += 2;
          }
          at += 4;
        case DrawOp.save:
          saved.add((_clip, _clipLeft, _clipTop, _clipRight, _clipBottom));
          at++;
        case DrawOp.restore:
          if (saved.isNotEmpty) {
            final (mask, left, top, right, bottom) = saved.removeLast();
            _clip = mask;
            _clipLeft = left;
            _clipTop = top;
            _clipRight = right;
            _clipBottom = bottom;
          }
          at++;
        case DrawOp.clip:
          final end = verb + ops[at + 2];
          point = _addClip(
            page,
            verb,
            end,
            point,
            isEvenOdd: ops[at + 1] == 1,
          );
          verb = end;
          at += 3;
        default:
          return;
      }
    }
  }

  /// Where the points of the verbs from [verb] up to [end] stop.
  static int _pointEnd(Uint8List verbs, int verb, int end, int point) {
    var at = point;
    for (var i = verb; i < end; i++) {
      at += switch (verbs[i]) {
        PathVerb.move || PathVerb.line => 2,
        PathVerb.cubic => 6,
        _ => 0,
      };
    }
    return at;
  }

  int _fill(
    PageOps page,
    int verb,
    int end,
    int point,
    int color, {
    required bool isEvenOdd,
  }) {
    final next = _trace(page.verbs, page.points, verb, end, point);
    _paint(color, isEvenOdd: isEvenOdd);
    return next;
  }

  /// Adds the edges of a shape.
  int _trace(
    Uint8List verbs,
    Float32List points,
    int verb,
    int end,
    int point,
  ) {
    final scale = _scale;
    final dx = _dx;
    final dy = _dy;
    final bottom = _clipBottom.toDouble();
    final top = _clipTop.toDouble();
    var at = point;
    var x = 0.0;
    var y = 0.0;
    var startX = 0.0;
    var startY = 0.0;
    for (var i = verb; i < end; i++) {
      switch (verbs[i]) {
        case PathVerb.move:
          if (x != startX || y != startY) _line(x, y, startX, startY);
          // Outlines are closed, so one that is out of sight changes nothing.
          var last = i + 1;
          while (last < end && verbs[last] != PathVerb.move) {
            last++;
          }
          final next = _pointEnd(verbs, i, last, at);
          var low = double.infinity;
          var high = double.negativeInfinity;
          var near = double.infinity;
          var far = double.negativeInfinity;
          for (var n = at; n < next; n += 2) {
            final px = points[n];
            final py = points[n + 1];
            if (px < near) near = px;
            if (px > far) far = px;
            if (py < low) low = py;
            if (py > high) high = py;
          }
          final isHidden =
              high * scale + dy <= top ||
              low * scale + dy >= bottom ||
              far * scale + dx <= _clipLeft ||
              near * scale + dx >= _clipRight;
          if (isHidden) {
            startX = x;
            startY = y;
            at = next;
            i = last - 1;
            continue;
          }
          startX = x = points[at] * scale + dx;
          startY = y = points[at + 1] * scale + dy;
          at += 2;
        case PathVerb.line:
          final nx = points[at] * scale + dx;
          final ny = points[at + 1] * scale + dy;
          at += 2;
          _line(x, y, nx, ny);
          x = nx;
          y = ny;
        case PathVerb.cubic:
          final x1 = points[at] * scale + dx;
          final y1 = points[at + 1] * scale + dy;
          final x2 = points[at + 2] * scale + dx;
          final y2 = points[at + 3] * scale + dy;
          final x3 = points[at + 4] * scale + dx;
          final y3 = points[at + 5] * scale + dy;
          at += 6;
          final isAbove = y < top && y1 < top && y2 < top && y3 < top;
          final isBelow =
              y > bottom && y1 > bottom && y2 > bottom && y3 > bottom;
          if (!isAbove && !isBelow) {
            final steps = _steps(x, y, x1, y1, x2, y2, x3, y3);
            var px = x;
            var py = y;
            final step = 1 / steps;
            for (var n = 1; n < steps; n++) {
              final t = n * step;
              final u = 1 - t;
              final w0 = u * u * u;
              final w1 = 3 * u * u * t;
              final w2 = 3 * u * t * t;
              final w3 = t * t * t;
              final qx = w0 * x + w1 * x1 + w2 * x2 + w3 * x3;
              final qy = w0 * y + w1 * y1 + w2 * y2 + w3 * y3;
              _line(px, py, qx, qy);
              px = qx;
              py = qy;
            }
            _line(px, py, x3, y3);
          }
          x = x3;
          y = y3;
        default:
          if (x != startX || y != startY) _line(x, y, startX, startY);
          x = startX;
          y = startY;
      }
    }
    if (x != startX || y != startY) _line(x, y, startX, startY);
    return at;
  }

  /// How many lines a curve takes to stay within a quarter of a pixel.
  static int _steps(
    double x0,
    double y0,
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {
    final dx1 = x0 - 2 * x1 + x2;
    final dy1 = y0 - 2 * y1 + y2;
    final dx2 = x1 - 2 * x2 + x3;
    final dy2 = y1 - 2 * y2 + y3;
    final bend = math.max(dx1 * dx1 + dy1 * dy1, dx2 * dx2 + dy2 * dy2);
    return (math.sqrt(math.sqrt(bend) * 3) + 1).toInt().clamp(1, 100);
  }

  // Strokes.
  //
  // Every line, join and cap becomes a shape of its own that winds the same
  // way round. Their areas add up, and the sum is cut off at a full pixel.

  double _half = 0;
  double _miter = 0;
  int _join = 0;
  int _cap = 0;

  int _stroke(
    PageOps page,
    int verb,
    int end,
    int point,
    int color, {
    required double width,
    required double miter,
    required int cap,
    required int join,
  }) {
    // As in most viewers, thinner ones would be too light to see.
    _half = math.max(width * _scale, 1) / 2;
    _miter = miter;
    _cap = cap;
    _join = join;
    final verbs = page.verbs;
    final points = page.points;
    final scale = _scale;
    final dx = _dx;
    final dy = _dy;
    final reach = _half * math.max(1.5, miter);
    final top = _clipTop - reach;
    final bottom = _clipBottom + reach;
    final left = _clipLeft - reach;
    final right = _clipRight + reach;
    // Lines of one opaque color can go down one by one, which keeps the rows
    // short. Others would show where they cross.
    final isOpaque = color >>> 24 & 255 == 255;
    var at = point;
    var x = 0.0;
    var y = 0.0;
    var i = verb;
    while (i < end) {
      // One open or closed line at a time.
      if (verbs[i] == PathVerb.move) {
        x = points[at] * scale + dx;
        y = points[at + 1] * scale + dy;
        at += 2;
        i++;
      }
      _begin(x, y);
      var low = y;
      var high = y;
      var near = x;
      var far = x;
      final firstVerb = i;
      final firstPoint = at;
      var last = i;
      while (last < end &&
          verbs[last] != PathVerb.move &&
          verbs[last] != PathVerb.close) {
        last++;
      }
      at = _pointEnd(verbs, i, last, at);
      for (var n = firstPoint; n < at; n += 2) {
        final px = points[n] * scale + dx;
        final py = points[n + 1] * scale + dy;
        if (px < near) near = px;
        if (px > far) far = px;
        if (py < low) low = py;
        if (py > high) high = py;
      }
      final isClosed = last < end && verbs[last] == PathVerb.close;
      i = last;
      if (isClosed) i++;
      if (high < top || low > bottom || far < left || near > right) continue;
      var from = firstPoint;
      for (var n = firstVerb; n < last; n++) {
        if (verbs[n] == PathVerb.line) {
          x = points[from] * scale + dx;
          y = points[from + 1] * scale + dy;
          from += 2;
          _lineTo(x, y);
          continue;
        }
        final x1 = points[from] * scale + dx;
        final y1 = points[from + 1] * scale + dy;
        final x2 = points[from + 2] * scale + dx;
        final y2 = points[from + 3] * scale + dy;
        final x3 = points[from + 4] * scale + dx;
        final y3 = points[from + 5] * scale + dy;
        from += 6;
        _curveTo(x, y, x1, y1, x2, y2, x3, y3);
        x = x3;
        y = y3;
      }
      _finish(isClosed: isClosed);
      if (isClosed) {
        x = _startX;
        y = _startY;
      }
      if (isOpaque) {
        _paint(color, isEvenOdd: false);
      }
    }
    _paint(color, isEvenOdd: false);
    return at;
  }

  double _startX = 0;
  double _startY = 0;
  double _firstNx = 0;
  double _firstNy = 0;
  double _penX = 0;
  double _penY = 0;
  double _nx = 0;
  double _ny = 0;
  bool _hasLine = false;

  void _begin(double x, double y) {
    _startX = _penX = x;
    _startY = _penY = y;
    _hasLine = false;
  }

  void _lineTo(double x, double y) {
    final dx = x - _penX;
    final dy = y - _penY;
    final length = math.sqrt(dx * dx + dy * dy);
    if (length < 1e-4) return;
    final toHalf = _half / length;
    final nx = -dy * toHalf;
    final ny = dx * toHalf;
    if (_hasLine) {
      _joinAt(_penX, _penY, _nx, _ny, nx, ny);
    } else {
      _firstNx = nx;
      _firstNy = ny;
      _hasLine = true;
    }
    _line(_penX + nx, _penY + ny, _penX - nx, _penY - ny);
    _line(_penX - nx, _penY - ny, x - nx, y - ny);
    _line(x - nx, y - ny, x + nx, y + ny);
    _line(x + nx, y + ny, _penX + nx, _penY + ny);
    _nx = nx;
    _ny = ny;
    _penX = x;
    _penY = y;
  }

  /// Strokes a curve as a ribbon: one chain of edges down each side. Where it
  /// turns too sharply for that, the ribbon ends and a corner is made.
  void _curveTo(
    double x0,
    double y0,
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {
    final steps = _steps(x0, y0, x1, y1, x2, y2, x3, y3);
    final step = 1 / steps;
    final half = _half;
    // A line along the curve at its start, found from the first control point
    // that is somewhere else.
    var tx = x1 - x0;
    var ty = y1 - y0;
    if (tx * tx + ty * ty < 1e-6) {
      tx = x2 - x0;
      ty = y2 - y0;
    }
    if (tx * tx + ty * ty < 1e-6) {
      tx = x3 - x0;
      ty = y3 - y0;
    }
    var length = math.sqrt(tx * tx + ty * ty);
    if (length < 1e-4) return;
    var nx = -ty * half / length;
    var ny = tx * half / length;
    if (_hasLine) {
      _joinAt(x0, y0, _nx, _ny, nx, ny);
    } else {
      _firstNx = nx;
      _firstNy = ny;
      _hasLine = true;
    }
    final limit = half * half * 0.8;
    var px = x0;
    var py = y0;
    _line(px + nx, py + ny, px - nx, py - ny);
    for (var i = 1; i <= steps; i++) {
      final t = i * step;
      final u = 1 - t;
      var qx = x3;
      var qy = y3;
      if (i < steps) {
        final w0 = u * u * u;
        final w1 = 3 * u * u * t;
        final w2 = 3 * u * t * t;
        final w3 = t * t * t;
        qx = w0 * x0 + w1 * x1 + w2 * x2 + w3 * x3;
        qy = w0 * y0 + w1 * y1 + w2 * y2 + w3 * y3;
      }
      tx = u * u * (x1 - x0) + 2 * u * t * (x2 - x1) + t * t * (x3 - x2);
      ty = u * u * (y1 - y0) + 2 * u * t * (y2 - y1) + t * t * (y3 - y2);
      length = math.sqrt(tx * tx + ty * ty);
      if (length < 1e-4) {
        tx = qx - px;
        ty = qy - py;
        length = math.sqrt(tx * tx + ty * ty);
        if (length < 1e-4) continue;
      }
      final mx = -ty * half / length;
      final my = tx * half / length;
      if (nx * mx + ny * my >= limit) {
        _line(px - nx, py - ny, qx - mx, qy - my);
        _line(qx + mx, qy + my, px + nx, py + ny);
      } else {
        // The straight line across the turn, with a corner at both ends.
        final dx = qx - px;
        final dy = qy - py;
        final across = math.sqrt(dx * dx + dy * dy);
        _line(px - nx, py - ny, px + nx, py + ny);
        if (across > 1e-4) {
          final kx = -dy * half / across;
          final ky = dx * half / across;
          _joinAt(px, py, nx, ny, kx, ky);
          _line(px + kx, py + ky, px - kx, py - ky);
          _line(px - kx, py - ky, qx - kx, qy - ky);
          _line(qx - kx, qy - ky, qx + kx, qy + ky);
          _line(qx + kx, qy + ky, px + kx, py + ky);
          _joinAt(qx, qy, kx, ky, mx, my);
        }
        _line(qx + mx, qy + my, qx - mx, qy - my);
      }
      nx = mx;
      ny = my;
      px = qx;
      py = qy;
    }
    _line(px - nx, py - ny, px + nx, py + ny);
    _nx = nx;
    _ny = ny;
    _penX = x3;
    _penY = y3;
  }

  void _finish({required bool isClosed}) {
    if (isClosed) {
      _lineTo(_startX, _startY);
      if (_hasLine) _joinAt(_penX, _penY, _nx, _ny, _firstNx, _firstNy);
      return;
    }
    if (!_hasLine) {
      // A dot shows only if its pen has a shape.
      if (_cap == 0) return;
      _nx = 0;
      _ny = _half;
      _firstNx = _nx;
      _firstNy = _ny;
    }
    if (_cap == 0) return;
    _capAt(_startX, _startY, _firstNx, _firstNy);
    _capAt(_penX, _penY, -_nx, -_ny);
  }

  /// Ends a line at (x, y). The cap reaches out to the left of the normal.
  void _capAt(double x, double y, double nx, double ny) {
    if (_cap == 1) return _wedge(x, y, nx, ny, -nx, -ny, math.pi);
    // Along the line, away from it.
    final ox = -ny;
    final oy = nx;
    _line(x - nx, y - ny, x + nx, y + ny);
    _line(x + nx, y + ny, x + nx + ox, y + ny + oy);
    _line(x + nx + ox, y + ny + oy, x - nx + ox, y - ny + oy);
    _line(x - nx + ox, y - ny + oy, x - nx, y - ny);
  }

  /// A pie from the edge at [ax], [ay] around to the one at [bx], [by].
  void _wedge(
    double x,
    double y,
    double ax,
    double ay,
    double bx,
    double by,
    double angle,
  ) {
    final steps = math.max(1, (angle * math.sqrt(_half) * 1.2).ceil());
    final step = angle / steps;
    final cos = math.cos(step);
    final sin = math.sin(step);
    var px = ax;
    var py = ay;
    _line(x, y, x + px, y + py);
    for (var i = 1; i < steps; i++) {
      final qx = px * cos - py * sin;
      final qy = px * sin + py * cos;
      _line(x + px, y + py, x + qx, y + qy);
      px = qx;
      py = qy;
    }
    _line(x + px, y + py, x + bx, y + by);
    _line(x + bx, y + by, x, y);
  }

  /// Fills the gap on the outer side of a corner.
  void _joinAt(
    double x,
    double y,
    double ax,
    double ay,
    double bx,
    double by,
  ) {
    final square = _half * _half;
    final cross = (ax * by - ay * bx) / square;
    final dot = (ax * bx + ay * by) / square;
    // Flattened curves turn so little that the gap cannot be seen.
    if (dot > 0.99 && _half < 4) return;
    if (cross.abs() < 1e-6 && dot > 0) return;
    // The outer side is the one the line turns away from.
    double fromX;
    double fromY;
    double toX;
    double toY;
    if (cross > 0) {
      fromX = -ax;
      fromY = -ay;
      toX = -bx;
      toY = -by;
    } else {
      fromX = bx;
      fromY = by;
      toX = ax;
      toY = ay;
    }
    if (_join == 1) {
      final angle = math.acos(dot.clamp(-1.0, 1.0));
      return _wedge(x, y, fromX, fromY, toX, toY, angle);
    }
    _line(x, y, x + fromX, y + fromY);
    // The miter is as long as 1 / sin(half the angle between the lines).
    final isSharp = _join == 0 && 2 / (1 + dot) <= _miter * _miter;
    if (isSharp && dot > -0.9999) {
      final mx = (fromX + toX) / (1 + dot);
      final my = (fromY + toY) / (1 + dot);
      _line(x + fromX, y + fromY, x + mx, y + my);
      _line(x + mx, y + my, x + toX, y + toY);
    } else {
      _line(x + fromX, y + fromY, x + toX, y + toY);
    }
    _line(x + toX, y + toY, x, y);
  }

  // Clips.

  int _addClip(
    PageOps page,
    int verb,
    int end,
    int point, {
    required bool isEvenOdd,
  }) {
    final next = _pointEnd(page.verbs, verb, end, point);
    if (_isRectangle(page, verb, end, point)) {
      final points = page.points;
      var left = double.infinity;
      var top = double.infinity;
      var right = double.negativeInfinity;
      var bottom = double.negativeInfinity;
      for (var i = point; i < next; i += 2) {
        final x = points[i] * _scale + _dx;
        final y = points[i + 1] * _scale + _dy;
        left = math.min(left, x);
        right = math.max(right, x);
        top = math.min(top, y);
        bottom = math.max(bottom, y);
      }
      int within(double value, int limit) =>
          value.clamp(0.0, limit.toDouble()).round();
      _clipLeft = math.max(_clipLeft, within(left, _width));
      _clipTop = math.max(_clipTop, within(top, _height));
      _clipRight = math.min(_clipRight, within(right, _width));
      _clipBottom = math.min(_clipBottom, within(bottom, _height));
      if (_clipRight < _clipLeft) _clipRight = _clipLeft;
      if (_clipBottom < _clipTop) _clipBottom = _clipTop;
      return next;
    }
    _trace(page.verbs, page.points, verb, end, point);
    final mask = Uint8List(_width * _height);
    final before = _clip;
    _sweep((row, x, cover) {
      final at = row * _width + x;
      var alpha = _alpha(cover, isEvenOdd: isEvenOdd);
      if (before != null) alpha = alpha * before[at] ~/ 255;
      mask[at] = alpha;
    });
    _clip = mask;
    return next;
  }

  /// Whether a path is one rectangle along the axes.
  static bool _isRectangle(PageOps page, int verb, int end, int point) {
    final verbs = page.verbs;
    final points = page.points;
    final count = _pointEnd(verbs, verb, end, point) - point;
    if (count != 8 && count != 10) return false;
    for (var i = verb; i < end; i++) {
      if (verbs[i] == PathVerb.cubic) return false;
      if (verbs[i] == PathVerb.move && i != verb) return false;
    }
    if (count == 10) {
      final isBack =
          points[point] == points[point + 8] &&
          points[point + 1] == points[point + 9];
      if (!isBack) return false;
    }
    final x0 = points[point];
    final y0 = points[point + 1];
    final x1 = points[point + 2];
    final y1 = points[point + 3];
    final x2 = points[point + 4];
    final y2 = points[point + 5];
    final x3 = points[point + 6];
    final y3 = points[point + 7];
    return (x0 == x1 && y1 == y2 && x2 == x3 && y3 == y0) ||
        (y0 == y1 && x1 == x2 && y2 == y3 && x3 == x0);
  }

  // Pixels.

  /// Blends the sprites of the glyphs from [start] up to [end].
  void _glyphs(
    Int32List colors,
    GlyphSprites sprites,
    int start,
    int end,
  ) {
    if (sprites.height == 0) return;
    final atlas = sprites.pixels;
    final atlasStride = sprites.width * 4;
    final transforms = sprites.transforms;
    final rects = sprites.rects;
    final pixels = _pixels;
    final clip = _clip;
    for (var i = start; i < end; i++) {
      final at = i * 4;
      final sourceX = rects[at].toInt();
      final sourceY = rects[at + 1].toInt();
      final width = rects[at + 2].toInt() - sourceX;
      if (width <= 0) continue;
      final height = rects[at + 3].toInt() - sourceY;
      final x = (transforms[at + 2] * _scale + _dx).round();
      final y = (transforms[at + 3] * _scale + _dy).round();
      final left = math.max(0, _clipLeft - x);
      final right = math.min(width, _clipRight - x);
      final top = math.max(0, _clipTop - y);
      final bottom = math.min(height, _clipBottom - y);
      if (left >= right || top >= bottom) continue;
      final color = colors[i];
      final pair = ((color & 255) << 16) | ((color >> 16) & 255);
      final green = color & 0xFF00;
      // 256 is all, so that a shift can stand in for a division.
      final opacity = ((color >> 24) & 255) * 257;
      for (var row = top; row < bottom; row++) {
        final from = (sourceY + row) * atlasStride + sourceX * 4 + 3;
        final to = (y + row) * _width + x;
        for (var column = left; column < right; column++) {
          final cover = atlas[from + column * 4];
          if (cover == 0) continue;
          var alpha = (cover * opacity + 0x7F00) >> 16;
          alpha += alpha >> 7;
          if (clip != null) {
            alpha = (alpha * clip[to + column] + 127) ~/ 255;
          }
          final under = pixels[to + column];
          final rest = 256 - alpha;
          final both = (under & 0xFF00FF) * rest + pair * alpha + 0x800080;
          final middle = (under & 0xFF00) * rest + green * alpha + 0x8000;
          pixels[to + column] =
              0xFF000000 |
              ((both >>> 8) & 0xFF00FF) |
              ((middle >>> 8) & 0xFF00);
        }
      }
    }
  }

  static int _alpha(double cover, {required bool isEvenOdd}) {
    var value = cover.abs();
    if (isEvenOdd) {
      value %= 2;
      if (value > 1) value = 2 - value;
    }
    if (value >= 1) return 255;
    return (value * 255 + 0.5).toInt();
  }

  /// Calls [visit] for every pixel that the traced shape may cover, and
  /// empties the cells.
  void _sweep(void Function(int row, int x, double cover) visit) {
    for (var row = _firstRow; row <= _lastRow; row++) {
      final base = row * _stride;
      final last = math.min(_to[row], _stride - 1);
      var sum = 0.0;
      for (var x = _from[row]; x <= last; x++) {
        sum += _cells[base + x];
        _cells[base + x] = 0;
        if (x < _width) visit(row, x, sum);
      }
      _from[row] = _stride;
      _to[row] = -1;
    }
    _firstRow = _height;
    _lastRow = -1;
  }

  /// Fills what was traced with [color] and empties the cells.
  void _paint(int color, {required bool isEvenOdd}) {
    if (_clip == null && !isEvenOdd) return _paintPlain(color);
    final cells = _cells;
    final pixels = _pixels;
    final clip = _clip;
    final width = _width;
    final red = (color >> 16) & 255;
    final green = color & 0xFF00;
    final blue = color & 255;
    final solid = _swapped(color);
    final pair = (blue << 16) | red;
    // 256 is all, so that a shift can stand in for a division.
    final opacity = ((color >> 24) & 255) * (256 / 255);
    final left = _clipLeft;
    final right = _clipRight;
    for (var row = _firstRow; row <= _lastRow; row++) {
      final base = row * _stride;
      final line = row * width;
      final from = _from[row];
      final to = _to[row];
      _from[row] = _stride;
      _to[row] = -1;
      if (row < _clipTop || row >= _clipBottom) {
        if (to >= from) cells.fillRange(base + from, base + to + 1, 0);
        continue;
      }
      var sum = 0.0;
      var level = 0;
      for (var x = from; x <= to; x++) {
        // Between two edges the coverage stays what it is.
        final change = cells[base + x];
        if (change != 0) {
          cells[base + x] = 0;
          sum += change;
          var cover = sum;
          if (cover < 0) cover = -cover;
          if (isEvenOdd) {
            // A remainder of doubles would be a call, and make every pixel
            // of this loop slower.
            cover -= 2 * (cover * 0.5).toInt();
            if (cover > 1) cover = 2 - cover;
          } else if (cover > 1) {
            cover = 1;
          }
          level = (cover * opacity + 0.5).toInt();
        }
        if (level == 0 || x < left || x >= right) continue;
        var alpha = level;
        if (clip != null) alpha = (alpha * clip[line + x] + 127) ~/ 255;
        if (alpha >= 256) {
          pixels[line + x] = solid;
          continue;
        }
        // Red and blue in one go: a product with 8 bits leaves both apart.
        final under = pixels[line + x];
        final rest = 256 - alpha;
        final both = (under & 0xFF00FF) * rest + pair * alpha + 0x800080;
        final middle = (under & 0xFF00) * rest + green * alpha + 0x8000;
        pixels[line + x] =
            0xFF000000 | ((both >>> 8) & 0xFF00FF) | ((middle >>> 8) & 0xFF00);
      }
    }
    _firstRow = _height;
    _lastRow = -1;
  }

  /// Does what [_paint] does for the shapes that most pages consist of. With
  /// less to keep track of, everything stays in the processor's registers.
  void _paintPlain(int color) {
    final cells = _cells;
    final pixels = _pixels;
    final green = color & 0xFF00;
    final pair = ((color & 255) << 16) | ((color >> 16) & 255);
    final solid = _swapped(color);
    // 256 is all, so that a shift can stand in for a division.
    final opacity = ((color >> 24) & 255) * (256 / 255);
    for (var row = _firstRow; row <= _lastRow; row++) {
      final from = _from[row];
      var to = _to[row];
      _from[row] = _stride;
      _to[row] = -1;
      if (to < from) continue;
      final base = row * _stride;
      if (row < _clipTop || row >= _clipBottom) {
        cells.fillRange(base + from, base + to + 1, 0);
        continue;
      }
      var sum = 0.0;
      var x = from;
      for (; x < _clipLeft && x <= to; x++) {
        sum += cells[base + x];
        cells[base + x] = 0;
      }
      if (to >= _clipRight) {
        cells.fillRange(base + math.max(x, _clipRight), base + to + 1, 0);
        to = _clipRight - 1;
      }
      final line = row * _width - base;
      var level = switch (x > from) {
        true => (math.min(sum.abs(), 1) * opacity + 0.5).toInt(),
        false => 0,
      };
      final last = base + to;
      for (var at = base + x; at <= last; at++) {
        // Between two edges the coverage stays what it is.
        final change = cells[at];
        if (change != 0) {
          cells[at] = 0;
          sum += change;
          var cover = sum;
          if (cover < 0) cover = -cover;
          if (cover > 1) cover = 1;
          level = (cover * opacity + 0.5).toInt();
        }
        if (level == 0) continue;
        if (level >= 256) {
          pixels[line + at] = solid;
          continue;
        }
        // Red and blue in one go: a product with 8 bits leaves both apart.
        final under = pixels[line + at];
        final rest = 256 - level;
        final both = (under & 0xFF00FF) * rest + pair * level + 0x800080;
        final middle = (under & 0xFF00) * rest + green * level + 0x8000;
        pixels[line + at] =
            0xFF000000 | ((both >>> 8) & 0xFF00FF) | ((middle >>> 8) & 0xFF00);
      }
    }
    _firstRow = _height;
    _lastRow = -1;
  }

  /// Adds the area to the right of an edge to the cells it crosses.
  void _line(double x0, double y0, double x1, double y1) {
    if (y0 == y1) return;
    var direction = 1.0;
    var topX = x0;
    var topY = y0;
    var endX = x1;
    var endY = y1;
    if (y0 > y1) {
      direction = -1;
      topX = x1;
      topY = y1;
      endX = x0;
      endY = y0;
    }
    final bottom = _bottom;
    if (endY <= 0 || topY >= bottom) return;
    final slope = (endX - topX) / (endY - topY);
    var x = topX;
    if (topY < 0) {
      x -= topY * slope;
      topY = 0;
    }
    if (endY > bottom) endY = bottom;
    final limit = _right;
    final isInside = topX >= 0 && endX >= 0 && topX <= limit && endX <= limit;
    // What a full column that the edge crosses gets, the same in every row.
    final step = switch (slope == 0) {
      true => 0.0,
      false => direction / slope.abs(),
    };
    final cells = _cells;
    final stride = _stride;
    final starts = _from;
    final ends = _to;
    var row = topY.toInt();
    if (row < _firstRow) _firstRow = row;
    var y = topY;
    while (y < endY) {
      var to = row + 1.0;
      if (endY < to) to = endY;
      final dy = to - y;
      final next = x + slope * dy;
      final area = direction * dy;
      var low = x;
      var high = next;
      if (low > high) {
        low = next;
        high = x;
      }
      var across = step;
      if (!isInside) {
        if (low < 0) low = 0;
        if (high < 0) high = 0;
        if (low > limit) low = limit;
        if (high > limit) high = limit;
        if (high > low) across = area / (high - low);
      }
      final first = low.toInt();
      final last = high.toInt();
      final base = row * stride + first;
      if (first < starts[row]) starts[row] = first;
      if (last + 1 > ends[row]) ends[row] = last + 1;
      if (last == first) {
        final part = area * ((low + high) * 0.5 - first);
        cells[base] += area - part;
        cells[base + 1] += part;
      } else {
        final one = first + 1 - low;
        final end = high - last;
        final a0 = 0.5 * across * one * one;
        final am = 0.5 * across * end * end;
        cells[base] += a0;
        final count = last - first;
        if (count == 1) {
          cells[base + 1] += area - a0 - am;
        } else {
          final a1 = across * (one + 0.5);
          cells[base + 1] += a1 - a0;
          for (var i = 2; i < count; i++) {
            cells[base + i] += across;
          }
          cells[base + count] += area - a1 - (count - 2) * across - am;
        }
        cells[base + count + 1] += am;
      }
      x = next;
      y = to;
      row++;
    }
    if (row - 1 > _lastRow) _lastRow = row - 1;
  }
}
