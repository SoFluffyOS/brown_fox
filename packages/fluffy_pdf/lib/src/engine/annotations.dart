import 'dart:math' as math;

import 'package:fluffy_pdf/src/content/interpreter.dart';
import 'package:fluffy_pdf/src/engine/field_appearance.dart';
import 'package:fluffy_pdf/src/engine/field_facts.dart';
import 'package:fluffy_pdf/src/graphics/color_space.dart';
import 'package:fluffy_pdf/src/graphics/path_buffer.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';

const int hiddenFlag = 2;
const int noViewFlag = 32;

/// Draws the annotations of [page] on top of its content. [form] is the
/// `/AcroForm` of the file.
void drawAnnotations(
  PdfDict page,
  ContentInterpreter interpreter,
  List<double> pageMatrix, {
  required FieldFonts fonts,
  PdfDict? form,
  String Function(PdfStream appearance, List<double> rect)? readText,
}) {
  // Some programs change the text of a field and leave its looks to others.
  final isOutdated = form?.boolean('NeedAppearances') ?? false;
  for (final item in page.array('Annots') ?? const <Object?>[]) {
    if (item is! PdfDict) continue;
    final flags = item.integer('F') ?? 0;
    if (flags & (hiddenFlag | noViewFlag) != 0) continue;
    final kind = item.name('Subtype');
    if (kind == 'Popup') continue;
    final rect = item.numbers('Rect');
    if (rect == null || rect.length < 4) continue;
    final group = item.raw('OC');
    if (group != null && (interpreter.isHidden?.call(group) ?? false)) continue;
    var appearance = annotationAppearance(item);
    if (appearance != null && isOutdated && kind == 'Widget') {
      final value = fieldText(item);
      final shown = readText?.call(appearance, rect) ?? '';
      // Without letters there is no telling what it shows.
      final isOther =
          _letters(shown).isNotEmpty && _letters(value) != _letters(shown);
      if (value.isNotEmpty && isOther) appearance = null;
    }
    appearance ??= switch (kind) {
      'Widget' || 'FreeText' => fieldAppearance(
        item,
        form,
        (rect[2] - rect[0]).abs(),
        (rect[3] - rect[1]).abs(),
        fonts: fonts,
      ),
      _ => null,
    };
    if (appearance != null) {
      interpreter.annotation(appearance, rect);
      continue;
    }
    if (kind != null) _drawPlain(kind, item, rect, interpreter, pageMatrix);
  }
}

/// The outline of a note, 20 units wide and high.
const List<double> noteOutline = [
  0.5, 19.5, 19.5, 19.5, 19.5, 5, 8.5, 5, 6.5, 0.5, 4.5, 5, 0.5, 5, //
];

final RegExp _space = RegExp(r'\s+');

/// [text] without what depends on how it is laid out.
String _letters(String text) => text.replaceAll(_space, '');

/// What the file says [annotation] looks like.
PdfStream? annotationAppearance(PdfDict annotation) {
  final normal = annotation.dict('AP')?['N'];
  if (normal is PdfStream) return normal;
  if (normal is! PdfDict) return null;
  final state = annotation.name('AS');
  if (state == null) return null;
  return normal.stream(state);
}

int? annotationColor(List<double>? values) => switch (values?.length) {
  1 => PdfColorSpace.gray.rgbOf(values ?? const []),
  3 => PdfColorSpace.rgb.rgbOf(values ?? const []),
  4 => PdfColorSpace.cmyk.rgbOf(values ?? const []),
  _ => null,
};

/// Draws the kinds of annotation whose look follows from their numbers, for
/// files that leave the drawing to the reader.
void _drawPlain(
  String kind,
  PdfDict item,
  List<double> rect,
  ContentInterpreter interpreter,
  List<double> matrix,
) {
  final out = interpreter.out;
  final [a, b, c, d, e, f] = matrix;
  (double, double) at(double x, double y) =>
      (a * x + c * y + e, b * x + d * y + f);
  final opacity = item.number('CA') ?? 1;
  final alpha = (opacity.clamp(0, 1) * 255).round() << 24;
  final color = annotationColor(item.numbers('C'));
  final scale = math.sqrt((a * d - b * c).abs());
  final width =
      (item.dict('BS')?.number('W') ??
          item.numbers('Border')?.elementAtOrNull(2) ??
          1) *
      scale;

  void line(PathBuffer path, int rgb, double thickness) => out.stroke(
    path,
    alpha | rgb,
    width: thickness,
    miter: 10,
    cap: 0,
    join: 0,
  );

  switch (kind) {
    case 'Text':
      // A note, whose size doesn't depend on its place.
      final left = math.min(rect[0], rect[2]);
      final bottom = math.min(rect[1], rect[3]);
      PathBuffer through(List<double> points) {
        final path = PathBuffer();
        for (var i = 0; i < points.length; i += 2) {
          final (x, y) = at(left + points[i], bottom + points[i + 1]);
          if (i == 0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
        }
        return path;
      }

      final bubble = through(noteOutline)..close();
      out.fill(bubble, alpha | (color ?? 0xFFFF00));
      line(bubble, 0, scale);
      for (final height in const [8.0, 12.0, 16.0]) {
        line(through([2.5, height, 17.5, height]), 0, scale);
      }
    case 'Highlight' || 'Underline' || 'StrikeOut' || 'Squiggly':
      final quads = item.numbers('QuadPoints') ?? const <double>[];
      for (var i = 0; i + 7 < quads.length; i += 8) {
        // Top left, top right, bottom left, bottom right.
        final (x0, y0) = at(quads[i], quads[i + 1]);
        final (x1, y1) = at(quads[i + 2], quads[i + 3]);
        final (x2, y2) = at(quads[i + 4], quads[i + 5]);
        final (x3, y3) = at(quads[i + 6], quads[i + 7]);
        final path = PathBuffer();
        if (kind == 'Highlight') {
          path
            ..moveTo(x0, y0)
            ..lineTo(x1, y1)
            ..lineTo(x3, y3)
            ..lineTo(x2, y2)
            ..close();
          out.fill(path, alpha | (color ?? 0xFFFF00), blend: 1);
          continue;
        }
        final height = math.sqrt(
          (x0 - x2) * (x0 - x2) + (y0 - y2) * (y0 - y2),
        );
        final share = switch (kind) {
          'StrikeOut' => 0.5,
          _ => 0.08,
        };
        path
          ..moveTo(x2 + (x0 - x2) * share, y2 + (y0 - y2) * share)
          ..lineTo(x3 + (x1 - x3) * share, y3 + (y1 - y3) * share);
        line(path, color ?? 0, math.max(0.5, height / 16));
      }
    case 'Square' || 'Circle':
      final inset = switch (item.numbers('RD')) {
        final values? when values.length >= 4 => values,
        _ => const [0.0, 0.0, 0.0, 0.0],
      };
      final half = width / scale / 2;
      final left = math.min(rect[0], rect[2]) + inset[0] + half;
      final bottom = math.min(rect[1], rect[3]) + inset[1] + half;
      final right = math.max(rect[0], rect[2]) - inset[2] - half;
      final top = math.max(rect[1], rect[3]) - inset[3] - half;
      final path = PathBuffer();
      if (kind == 'Square') {
        for (final (i, (x, y)) in [
          at(left, bottom),
          at(right, bottom),
          at(right, top),
          at(left, top),
        ].indexed) {
          if (i == 0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
        }
        path.close();
      } else {
        final (cx, cy) = at((left + right) / 2, (bottom + top) / 2);
        final (ex, ey) = at(right, top);
        final rx = (ex - cx).abs();
        final ry = (ey - cy).abs();
        const k = 0.5522847;
        path
          ..moveTo(cx + rx, cy)
          ..cubicTo(cx + rx, cy + k * ry, cx + k * rx, cy + ry, cx, cy + ry)
          ..cubicTo(cx - k * rx, cy + ry, cx - rx, cy + k * ry, cx - rx, cy)
          ..cubicTo(cx - rx, cy - k * ry, cx - k * rx, cy - ry, cx, cy - ry)
          ..cubicTo(cx + k * rx, cy - ry, cx + rx, cy - k * ry, cx + rx, cy)
          ..close();
      }
      final inside = annotationColor(item.numbers('IC'));
      if (inside != null) out.fill(path, alpha | inside);
      if (color != null && width > 0) line(path, color, width);
    case 'Line':
      final ends = item.numbers('L');
      if (ends == null || ends.length < 4) return;
      final (x0, y0) = at(ends[0], ends[1]);
      final (x1, y1) = at(ends[2], ends[3]);
      line(
        PathBuffer()
          ..moveTo(x0, y0)
          ..lineTo(x1, y1),
        color ?? 0,
        width,
      );
    case 'Ink' || 'PolyLine' || 'Polygon':
      final lists = switch (kind) {
        'Ink' => [
          for (final list in item.array('InkList') ?? const <Object?>[])
            if (list is List<Object?>)
              PdfDict.asNumbers([
                    for (final value in list) item.resolver.resolve(value),
                  ]) ??
                  const <double>[],
        ],
        _ => [item.numbers('Vertices') ?? const <double>[]],
      };
      for (final points in lists) {
        final path = PathBuffer();
        for (var i = 0; i + 1 < points.length; i += 2) {
          final (x, y) = at(points[i], points[i + 1]);
          if (i == 0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
        }
        if (kind == 'Polygon' && !path.isEmpty) {
          path.close();
          final inside = annotationColor(item.numbers('IC'));
          if (inside != null) out.fill(path, alpha | inside);
        }
        line(path, color ?? 0, width);
      }
  }
}
