import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/content/display_list.dart';
import 'package:fluffy_pdf/src/filters/stream_decoder.dart';
import 'package:fluffy_pdf/src/graphics/color_space.dart';
import 'package:fluffy_pdf/src/graphics/function.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';

const int _opaque = 0xFF000000;

/// Reads the shading [value], or returns null if it cannot be drawn.
ShadingData? readShading(Object? value, PdfDict resources) {
  final (dict, stream) = switch (value) {
    final PdfStream stream => (stream.dict, stream),
    final PdfDict dict => (dict, null),
    _ => (null, null),
  };
  if (dict == null) return null;
  final space = PdfColorSpace.parse(dict['ColorSpace'], resources);
  if (space == null || space is PatternSpace) return null;
  final function = PdfFunction.parseAny(dict['Function'], dict.resolver);
  int color(List<double> values) {
    final components = switch (function) {
      null => values,
      final apply => apply(values),
    };
    if (components.length < space.components) return _opaque;
    return (_opaque | space.rgbOf(components)).toSigned(32);
  }

  final box = dict.numbers('BBox');
  final bounds = switch (box) {
    final values? when values.length >= 4 => Float32List.fromList(values),
    _ => null,
  };
  final background = switch (dict.numbers('Background')) {
    final values? when values.length >= space.components =>
      _opaque | space.rgbOf(values),
    _ => null,
  };

  ShadingData mesh(List<double> points, List<int> colors) => (
    kind: 0,
    points: Float32List.fromList(points),
    colors: Int32List.fromList(colors),
    stops: null,
    extendStart: false,
    extendEnd: false,
    bounds: bounds,
    background: background,
  );

  switch (dict.integer('ShadingType')) {
    case 1:
      return _functionMesh(dict, color, mesh);
    case final kind? when kind == 2 || kind == 3:
      final coords = dict.numbers('Coords');
      if (function == null || coords == null) return null;
      if (coords.length < kind * 2) return null;
      // There is one number to give it.
      if (function.domain.length > 2) return null;
      if (kind == 3) {
        // Skia paints everything black for a circle smaller than nothing.
        coords[2] = math.max(0, coords[2]);
        coords[5] = math.max(0, coords[5]);
      }
      final domain = dict.numbers('Domain') ?? const [0.0, 1.0];
      final extend = dict.array('Extend') ?? const [false, false];
      final (stops, colors) = _steps(domain, function.jumps, color);
      return (
        kind: kind,
        points: Float32List.fromList(coords),
        colors: colors,
        stops: stops,
        extendStart: extend.firstOrNull == true,
        extendEnd: extend.elementAtOrNull(1) == true,
        bounds: bounds,
        background: background,
      );
    case final kind? when kind >= 4 && kind <= 7 && stream != null:
      final reader = _MeshReader(
        dict,
        decodeStream(stream).bytes,
        switch (function) {
          null => space.components,
          _ => 1,
        },
      );
      final points = <double>[];
      final colors = <int>[];
      void triangle(_Vertex a, _Vertex b, _Vertex c) {
        for (final vertex in [a, b, c]) {
          points
            ..add(vertex.x)
            ..add(vertex.y);
          colors.add(color(vertex.color));
        }
      }

      if (kind == 4) _freeTriangles(reader, triangle);
      if (kind == 5) {
        _latticeTriangles(
          reader,
          dict.integer('VerticesPerRow') ?? 2,
          triangle,
        );
      }
      if (kind >= 6) _patches(reader, triangle, isTensor: kind == 7);
      if (points.isEmpty) return null;
      return mesh(points, colors);
  }
  return null;
}

/// The colors of a gradient over [domain], and where they are from 0 to 1.
/// At each of [jumps] there are two, so that the edge stays sharp.
(Float32List, Int32List) _steps(
  List<double> domain,
  List<double> jumps,
  int Function(List<double> values) color,
) {
  const steps = 64;
  final span = domain[1] - domain[0];
  final inside = [
    if (span != 0 && jumps.length <= 256)
      for (final jump in jumps)
        if ((jump - domain[0]) / span case final at when at > 0 && at < 1) at,
  ];
  const nearly = 1e-6;
  // Each with where its color is read.
  final all = [
    for (var i = 0; i <= steps; i++) (i / steps, i / steps),
    for (final at in inside) ...[(at, at - nearly), (at, at + nearly)],
  ]..sort((a, b) => a.$2.compareTo(b.$2));
  return (
    Float32List.fromList([for (final (at, _) in all) at]),
    Int32List.fromList([
      for (final (_, from) in all) color([domain[0] + span * from]),
    ]),
  );
}

ShadingData _functionMesh(
  PdfDict dict,
  int Function(List<double> values) color,
  ShadingData Function(List<double> points, List<int> colors) mesh,
) {
  final [x0, x1, y0, y1] = switch (dict.numbers('Domain')) {
    final values? when values.length >= 4 => values.sublist(0, 4),
    _ => const [0.0, 1.0, 0.0, 1.0],
  };
  final [a, b, c, d, e, f] = switch (dict.numbers('Matrix')) {
    final values? when values.length >= 6 => values.sublist(0, 6),
    _ => const [1.0, 0.0, 0.0, 1.0, 0.0, 0.0],
  };
  // Fine enough to keep edges within a function apart.
  const steps = 96;
  final points = <double>[];
  final colors = <int>[];
  final grid = [
    for (var row = 0; row <= steps; row++)
      [
        for (var column = 0; column <= steps; column++)
          color([
            x0 + (x1 - x0) * column / steps,
            y0 + (y1 - y0) * row / steps,
          ]),
      ],
  ];
  for (var row = 0; row < steps; row++) {
    for (var column = 0; column < steps; column++) {
      for (final (dx, dy) in const [
        (0, 0), (1, 0), (0, 1), (1, 0), (1, 1), (0, 1), //
      ]) {
        final x = x0 + (x1 - x0) * (column + dx) / steps;
        final y = y0 + (y1 - y0) * (row + dy) / steps;
        points
          ..add(a * x + c * y + e)
          ..add(b * x + d * y + f);
        colors.add(grid[row + dy][column + dx]);
      }
    }
  }
  return mesh(points, colors);
}

typedef _Vertex = ({double x, double y, List<double> color});
typedef _Triangle = void Function(_Vertex a, _Vertex b, _Vertex c);

final class _MeshReader {
  _MeshReader(PdfDict dict, this.bytes, this.components)
    : placeBits = dict.integer('BitsPerCoordinate') ?? 8,
      colorBits = dict.integer('BitsPerComponent') ?? 8,
      flagBits = dict.integer('BitsPerFlag') ?? 8,
      decode = dict.numbers('Decode') ?? const [];

  final Uint8List bytes;
  final int components;
  final int placeBits;
  final int colorBits;
  final int flagBits;
  final List<double> decode;
  int _bit = 0;

  /// Without bits there would be no end to the vertices.
  bool get isDone =>
      placeBits <= 0 ||
      colorBits <= 0 ||
      decode.length < 4 + components * 2 ||
      _bit + flagBits + placeBits * 2 > bytes.length * 8;

  double _bits(int count) {
    var value = 0.0;
    for (var n = 0; n < count;) {
      final at = _bit >> 3;
      if (at >= bytes.length) break;
      final left = 8 - (_bit & 7);
      final take = math.min(left, count - n);
      value =
          value * (1 << take) +
          ((bytes[at] >> (left - take)) & ((1 << take) - 1));
      n += take;
      _bit += take;
    }
    return value;
  }

  void align() => _bit = (_bit + 7) & ~7;

  int flag() => _bits(flagBits).toInt() & 3;

  double _scaled(int bits, int index) {
    final low = decode[index * 2];
    final high = decode[index * 2 + 1];
    return low + _bits(bits) * (high - low) / (math.pow(2, bits) - 1);
  }

  (double, double) place() {
    final x = _scaled(placeBits, 0);
    return (x, _scaled(placeBits, 1));
  }

  List<double> color() => [
    for (var i = 0; i < components; i++) _scaled(colorBits, i + 2),
  ];

  _Vertex vertex() {
    final (x, y) = place();
    return (x: x, y: y, color: color());
  }
}

void _freeTriangles(_MeshReader reader, _Triangle triangle) {
  final last = <_Vertex>[];
  while (!reader.isDone) {
    final flag = reader.flag();
    final vertex = reader.vertex();
    reader.align();
    if (flag == 0 || last.length < 3) {
      if (last.length >= 3) last.clear();
      last.add(vertex);
      if (last.length < 3) {
        for (var i = 0; i < 2 && !reader.isDone; i++) {
          reader.flag();
          last.add(reader.vertex());
          reader.align();
        }
      }
      if (last.length < 3) return;
    } else {
      last.removeAt(switch (flag) {
        1 => 0,
        _ => 1,
      });
      last.add(vertex);
    }
    triangle(last[0], last[1], last[2]);
  }
}

void _latticeTriangles(_MeshReader reader, int columns, _Triangle triangle) {
  if (columns < 2) return;
  var before = <_Vertex>[];
  while (!reader.isDone) {
    final row = <_Vertex>[];
    while (row.length < columns && !reader.isDone) {
      row.add(reader.vertex());
      reader.align();
    }
    if (row.length < columns) return;
    for (var i = 0; i + 1 < columns && before.isNotEmpty; i++) {
      triangle(before[i], before[i + 1], row[i]);
      triangle(before[i + 1], row[i + 1], row[i]);
    }
    before = row;
  }
}

/// Coons and tensor patches, whose twelve border points come in this order
/// around a 4 by 4 grid. The other four are inside.
const List<int> _ring = [0, 1, 2, 3, 7, 11, 15, 14, 13, 12, 8, 4, 5, 6, 10, 9];

void _patches(
  _MeshReader reader,
  _Triangle triangle, {
  required bool isTensor,
}) {
  final total = switch (isTensor) {
    true => 16,
    false => 12,
  };
  var places = <(double, double)>[];
  var colors = <List<double>>[];
  while (!reader.isDone) {
    final flag = reader.flag();
    var kept = 0;
    if (flag != 0 && places.length >= 12) {
      final start = flag * 3;
      places = [for (var i = 0; i < 4; i++) places[(start + i) % 12]];
      colors = [colors[flag], colors[(flag + 1) % 4]];
      kept = 4;
    } else {
      places = [];
      colors = [];
    }
    for (var i = kept; i < total; i++) {
      places.add(reader.place());
    }
    while (colors.length < 4) {
      colors.add(reader.color());
    }
    reader.align();
    _patch(places, colors, triangle);
  }
}

void _patch(
  List<(double, double)> places,
  List<List<double>> colors,
  _Triangle triangle,
) {
  final xs = Float64List(16);
  final ys = Float64List(16);
  for (final (i, (x, y)) in places.indexed) {
    xs[_ring[i]] = x;
    ys[_ring[i]] = y;
  }
  if (places.length < 16) {
    // A Coons patch is a tensor patch whose inner points follow the border.
    for (final p in [xs, ys]) {
      double inner(int a, int b, int c, int d, int e, int f, int g, int h) =>
          (-4 * p[a] +
              6 * (p[b] + p[c]) -
              2 * (p[d] + p[e]) +
              3 * (p[f] + p[g]) -
              p[h]) /
          9;
      p[5] = inner(0, 1, 4, 3, 12, 13, 7, 15);
      p[6] = inner(3, 2, 7, 0, 15, 14, 4, 12);
      p[9] = inner(12, 13, 8, 15, 0, 1, 11, 3);
      p[10] = inner(15, 14, 11, 12, 3, 2, 8, 0);
    }
  }
  const steps = 10;
  List<double> weights(double t) {
    final u = 1 - t;
    return [u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t];
  }

  final [c0, c1, c2, c3] = colors;
  final grid = <List<_Vertex>>[];
  for (var i = 0; i <= steps; i++) {
    final u = i / steps;
    final wu = weights(u);
    grid.add([
      for (var j = 0; j <= steps; j++)
        () {
          final v = j / steps;
          final wv = weights(v);
          var x = 0.0;
          var y = 0.0;
          for (var row = 0; row < 4; row++) {
            for (var column = 0; column < 4; column++) {
              final weight = wu[row] * wv[column];
              x += weight * xs[row * 4 + column];
              y += weight * ys[row * 4 + column];
            }
          }
          return (
            x: x,
            y: y,
            color: [
              for (var n = 0; n < c0.length; n++)
                (1 - u) * ((1 - v) * c0[n] + v * c1[n]) +
                    u * ((1 - v) * c3[n] + v * c2[n]),
            ],
          );
        }(),
    ]);
  }
  for (var i = 0; i < steps; i++) {
    for (var j = 0; j < steps; j++) {
      triangle(grid[i][j], grid[i][j + 1], grid[i + 1][j]);
      triangle(grid[i][j + 1], grid[i + 1][j + 1], grid[i + 1][j]);
    }
  }
}
