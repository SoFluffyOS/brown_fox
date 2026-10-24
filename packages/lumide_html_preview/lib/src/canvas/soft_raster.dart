import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/src/canvas/soft_paint.dart';

/// A CPU copy of a canvas: premultiplied RGBA bytes plus the transform and
/// clip stack, enough to answer `getImageData` and `toDataURL` without an
/// asynchronous GPU read-back. It paints fills, strokes, gradients,
/// patterns, canvas-to-canvas images and pixel writes; text, shadows,
/// decoded images and blend modes beyond Porter-Duff are left to the GPU
/// path.
final class SoftRaster {
  SoftRaster(this.width, this.height)
    : pixels = Uint8List(width * height * 4),
      _coverage = Float32List(width);

  final int width;
  final int height;

  /// Premultiplied `r, g, b, a` per pixel.
  final Uint8List pixels;

  Affine matrix = Affine.identity;

  /// One coverage byte per pixel, or `null` when nothing is clipped.
  Uint8List? clip;

  final List<(Affine, Uint8List?)> _saved = [];
  final Float32List _coverage;

  static const int _subRows = 4;

  /// How much one user unit grows on screen, for flattening tolerance.
  double get scale =>
      math.sqrt((matrix.a * matrix.d - matrix.b * matrix.c).abs());

  void save() => _saved.add((matrix, clip));

  void restore() {
    if (_saved.isEmpty) return;
    final (savedMatrix, savedClip) = _saved.removeLast();
    matrix = savedMatrix;
    clip = savedClip;
  }

  void transform(Affine step) => matrix = matrix.multiply(step);

  /// Narrows the clip to the inside of [polygons], given in user space.
  void clipTo(List<Float64List> polygons, {required bool evenOdd}) {
    final mask = Uint8List(width * height);
    final current = clip;
    _scan(polygons, evenOdd, (y, minX, maxX, coverage) {
      for (var x = minX; x <= maxX; x++) {
        final amount = (coverage[x] * 255).round().clamp(0, 255);
        final base = y * width + x;
        mask[base] = switch (current) {
          final Uint8List existing => (amount * existing[base] + 127) ~/ 255,
          null => amount,
        };
      }
    });
    clip = mask;
  }

  /// Paints [polygons] (user space) with [paint].
  void fill(
    List<Float64List> polygons, {
    required SoftPaint paint,
    required bool evenOdd,
    double alpha = 1,
    String composite = 'source-over',
  }) {
    final inverse = matrix.inverse();
    final solid = switch (paint) {
      final SoftSolid value => value.argb,
      _ => 0,
    };
    final shader = switch (paint) {
      final SoftShader value => value,
      _ => null,
    };
    if (shader != null && inverse == null) return;
    final mask = clip;
    _scan(polygons, evenOdd, (y, minX, maxX, coverage) {
      for (var x = minX; x <= maxX; x++) {
        var amount = coverage[x];
        if (amount <= 0.001) continue;
        final base = y * width + x;
        if (mask != null) {
          amount *= mask[base] / 255;
          if (amount <= 0) continue;
        }
        var argb = solid;
        if (shader != null && inverse != null) {
          final (ux, uy) = inverse.apply(x + 0.5, y + 0.5);
          argb = shader.colorAt(ux, uy);
        }
        _blend(base * 4, argb, alpha, math.min(amount, 1.0), composite);
      }
    });
  }

  /// Erases [polygons] (user space).
  void erase(List<Float64List> polygons) {
    fill(
      polygons,
      paint: const SoftSolid(0xFF000000),
      evenOdd: false,
      composite: 'clear',
    );
  }

  void _blend(int at, int argb, double alpha, double amount, String mode) {
    final sa = ((argb >> 24) & 0xFF) / 255 * alpha;
    final sr = ((argb >> 16) & 0xFF) / 255 * sa;
    final sg = ((argb >> 8) & 0xFF) / 255 * sa;
    final sb = (argb & 0xFF) / 255 * sa;
    final dr = pixels[at] / 255;
    final dg = pixels[at + 1] / 255;
    final db = pixels[at + 2] / 255;
    final da = pixels[at + 3] / 255;
    final (fa, fb) = switch (mode) {
      'source-in' => (da, 0.0),
      'source-out' => (1 - da, 0.0),
      'source-atop' => (da, 1 - sa),
      'destination-over' => (1 - da, 1.0),
      'destination-in' => (0.0, sa),
      'destination-out' => (0.0, 1 - sa),
      'destination-atop' => (1 - da, sa),
      'xor' => (1 - da, 1 - sa),
      'lighter' => (1.0, 1.0),
      'copy' => (1.0, 0.0),
      'clear' => (0.0, 0.0),
      _ => (1.0, 1 - sa),
    };
    int mix(double destination, double source) {
      final target = math.min(1.0, source * fa + destination * fb);
      final value = destination + (target - destination) * amount;
      return (value * 255 + 0.5).floor().clamp(0, 255);
    }

    pixels[at] = mix(dr, sr);
    pixels[at + 1] = mix(dg, sg);
    pixels[at + 2] = mix(db, sb);
    pixels[at + 3] = mix(da, sa);
  }

  /// Writes straight RGBA [source] ([sourceWidth] by [sourceHeight]) at
  /// `(dx, dy)`, limited to the dirty rectangle, replacing what is there and
  /// ignoring transform, clip and alpha, as `putImageData` does.
  void put(
    Uint8List source,
    int sourceWidth,
    int sourceHeight,
    int dx,
    int dy, {
    int dirtyX = 0,
    int dirtyY = 0,
    int? dirtyWidth,
    int? dirtyHeight,
  }) {
    final w = dirtyWidth ?? sourceWidth;
    final h = dirtyHeight ?? sourceHeight;
    final left = math.max(dirtyX, 0);
    final top = math.max(dirtyY, 0);
    final right = math.min(dirtyX + w, sourceWidth);
    final bottom = math.min(dirtyY + h, sourceHeight);
    for (var sy = top; sy < bottom; sy++) {
      final y = dy + sy;
      if (y < 0 || y >= height) continue;
      for (var sx = left; sx < right; sx++) {
        final x = dx + sx;
        if (x < 0 || x >= width) continue;
        final from = (sy * sourceWidth + sx) * 4;
        final to = (y * width + x) * 4;
        final alpha = source[from + 3];
        pixels[to] = (source[from] * alpha + 127) ~/ 255;
        pixels[to + 1] = (source[from + 1] * alpha + 127) ~/ 255;
        pixels[to + 2] = (source[from + 2] * alpha + 127) ~/ 255;
        pixels[to + 3] = alpha;
      }
    }
  }

  /// Straight RGBA of the rectangle `(x, y, w, h)`; outside the canvas is
  /// transparent black.
  Uint8List read(int x, int y, int w, int h) {
    final out = Uint8List(w * h * 4);
    for (var row = 0; row < h; row++) {
      final sy = y + row;
      if (sy < 0 || sy >= height) continue;
      for (var column = 0; column < w; column++) {
        final sx = x + column;
        if (sx < 0 || sx >= width) continue;
        final from = (sy * width + sx) * 4;
        final to = (row * w + column) * 4;
        final alpha = pixels[from + 3];
        if (alpha == 0) continue;
        out[to] = _straight(pixels[from], alpha);
        out[to + 1] = _straight(pixels[from + 1], alpha);
        out[to + 2] = _straight(pixels[from + 2], alpha);
        out[to + 3] = alpha;
      }
    }
    return out;
  }

  static int _straight(int value, int alpha) =>
      math.min(255, (value * 255 + alpha ~/ 2) ~/ alpha);

  /// Walks the rows [polygons] touch and calls [onRow] with the coverage of
  /// each pixel, `0` to `1`, from `minX` to `maxX`.
  void _scan(
    List<Float64List> polygons,
    bool evenOdd,
    void Function(int y, int minX, int maxX, Float32List coverage) onRow,
  ) {
    var edgeCount = 0;
    for (final polygon in polygons) {
      edgeCount += polygon.length ~/ 2;
    }
    if (edgeCount < 2) return;
    final top = Float64List(edgeCount);
    final bottom = Float64List(edgeCount);
    final startX = Float64List(edgeCount);
    final slope = Float64List(edgeCount);
    final direction = Int8List(edgeCount);
    var edges = 0;
    var minY = double.infinity;
    var maxY = -double.infinity;
    for (final polygon in polygons) {
      final count = polygon.length ~/ 2;
      if (count < 2) continue;
      final (firstX, firstY) = matrix.apply(polygon[0], polygon[1]);
      var previousX = firstX;
      var previousY = firstY;
      for (var i = 1; i <= count; i++) {
        final (nextX, nextY) = switch (i == count) {
          true => (firstX, firstY),
          false => matrix.apply(polygon[2 * i], polygon[2 * i + 1]),
        };
        if (previousY != nextY) {
          final down = previousY < nextY;
          final y0 = switch (down) {
            true => previousY,
            false => nextY,
          };
          final y1 = switch (down) {
            true => nextY,
            false => previousY,
          };
          final x0 = switch (down) {
            true => previousX,
            false => nextX,
          };
          final x1 = switch (down) {
            true => nextX,
            false => previousX,
          };
          top[edges] = y0;
          bottom[edges] = y1;
          startX[edges] = x0;
          slope[edges] = (x1 - x0) / (y1 - y0);
          direction[edges] = switch (down) {
            true => 1,
            false => -1,
          };
          edges++;
          minY = math.min(minY, y0);
          maxY = math.max(maxY, y1);
        }
        previousX = nextX;
        previousY = nextY;
      }
    }
    if (edges == 0) return;
    final order = List<int>.generate(edges, (i) => i)
      ..sort((a, b) => top[a].compareTo(top[b]));
    final firstRow = math.max(0, minY.floor());
    final lastRow = math.min(height - 1, maxY.ceil());
    final active = <int>[];
    final crossings = Float64List(edges);
    final windings = Int8List(edges);
    var next = 0;
    const share = 1 / _subRows;
    for (var y = firstRow; y <= lastRow; y++) {
      var minX = width;
      var maxX = -1;
      for (var sub = 0; sub < _subRows; sub++) {
        final sampleY = y + (sub + 0.5) * share;
        while (next < edges && top[order[next]] <= sampleY) {
          active.add(order[next]);
          next++;
        }
        active.removeWhere((edge) => bottom[edge] <= sampleY);
        var crossingCount = 0;
        for (final edge in active) {
          final x = startX[edge] + (sampleY - top[edge]) * slope[edge];
          var at = crossingCount++;
          while (at > 0 && crossings[at - 1] > x) {
            crossings[at] = crossings[at - 1];
            windings[at] = windings[at - 1];
            at--;
          }
          crossings[at] = x;
          windings[at] = direction[edge];
        }
        var winding = 0;
        for (var i = 0; i < crossingCount - 1; i++) {
          winding += windings[i];
          final inside = switch (evenOdd) {
            true => winding.isOdd,
            false => winding != 0,
          };
          if (!inside) continue;
          final from = math.max(crossings[i], 0.0);
          final to = math.min(crossings[i + 1], width.toDouble());
          if (to <= from) continue;
          final first = from.floor();
          final last = math.min(to.floor(), width - 1);
          minX = math.min(minX, first);
          maxX = math.max(maxX, last);
          if (first == last) {
            _coverage[first] += (to - from) * share;
            continue;
          }
          _coverage[first] += (first + 1 - from) * share;
          for (var x = first + 1; x < last; x++) {
            _coverage[x] += share;
          }
          _coverage[last] += (to - last) * share;
        }
      }
      if (maxX < minX) continue;
      onRow(y, minX, maxX, _coverage);
      _coverage.fillRange(minX, maxX + 1, 0);
    }
  }
}
