import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/content/display_list.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/filters/scratch.dart';
import 'package:fluffy_pdf/src/graphics/path_buffer.dart';

/// The operations of a page that touch the rows from [top] on.
typedef PageStrip = ({PageOps page, int top, int height});

final class _Part {
  Int32List ops = Int32List(1024);
  int opCount = 0;
  Float32List numbers = Float32List(256);
  int numberCount = 0;
  Uint8List verbs = Uint8List(1024);
  int verbCount = 0;
  Float32List points = Float32List(4096);
  int pointCount = 0;

  /// The operation of the page that the last operation here came from.
  int source = -1;

  void clear() {
    opCount = 0;
    numberCount = 0;
    verbCount = 0;
    pointCount = 0;
    source = -1;
  }

  void op(int a, int b, int c, int d, int count) {
    if (opCount + 4 > ops.length) {
      ops = Int32List(ops.length * 2)..setRange(0, opCount, ops);
    }
    ops[opCount] = a;
    ops[opCount + 1] = b;
    ops[opCount + 2] = c;
    ops[opCount + 3] = d;
    opCount += count;
    source = -1;
  }

  void number(double value) {
    if (numberCount == numbers.length) {
      numbers = Float32List(numberCount * 2)..setRange(0, numberCount, numbers);
    }
    numbers[numberCount++] = value;
  }

  void path(
    Uint8List fromVerbs,
    int verb,
    int verbEnd,
    Float32List fromPoints,
    int point,
    int pointEnd,
  ) {
    final newVerbs = verbCount + verbEnd - verb;
    if (newVerbs > verbs.length) {
      verbs = Uint8List(newVerbs * 2)..setRange(0, verbCount, verbs);
    }
    // Most paths are so short that a call to copy them takes longer.
    final toVerbs = verbs;
    for (var i = verb, to = verbCount; i < verbEnd; i++, to++) {
      toVerbs[to] = fromVerbs[i];
    }
    verbCount = newVerbs;
    final newPoints = pointCount + pointEnd - point;
    if (newPoints > points.length) {
      points = Float32List(newPoints * 2)..setRange(0, pointCount, points);
    }
    final toPoints = points;
    for (var i = point, to = pointCount; i < pointEnd; i++, to++) {
      toPoints[to] = fromPoints[i];
    }
    pointCount = newPoints;
  }
}

final Scratch<List<_Part>> _scratch = Scratch();

/// Cuts the part of a page from [left] to [right] and [top] to [bottom], in
/// pixels at [scale], into strips of about [stripHeight] rows.
///
/// Every strip gets only the paths that touch it, so that it takes no longer
/// to find what to draw than to draw it. Each has arrays of its
/// own: sending a part of an array to another isolate would send all of it.
List<PageStrip> splitPage(
  PageOps page,
  double scale, {
  required int left,
  required int top,
  required int right,
  required int bottom,
  required int stripHeight,
}) {
  final count = math.max(1, ((bottom - top) / stripHeight).round());
  final height = ((bottom - top) / count).ceil();
  final known = _scratch.take() ?? [];
  while (known.length < count) {
    known.add(_Part());
  }
  _scratch.put(known);
  final parts = known.sublist(0, count);
  for (final part in parts) {
    part.clear();
  }
  final ops = page.ops;
  final numbers = page.numbers;
  final verbs = page.verbs;
  final points = page.points;
  var number = 0;
  var verb = 0;
  var point = 0;
  var at = 0;
  while (at < ops.length) {
    final op = ops[at];
    switch (op) {
      case DrawOp.fill || DrawOp.stroke:
        final end = verb + ops[at + 3];
        final isStroke = op == DrawOp.stroke;
        var reach = 1.0;
        if (isStroke) {
          final width = math.max(1, numbers[number] * scale);
          reach += width / 2 * math.max(1.5, numbers[number + 1]);
        }
        // Opaque lines were joined into one operation, but each stands for
        // itself. The outlines of a fill belong together.
        final canPart = isStroke && ops[at + 1] >>> 24 & 255 == 255;
        while (verb < end) {
          var last = verb;
          var next = point;
          var low = double.infinity;
          var high = double.negativeInfinity;
          var near = double.infinity;
          var far = double.negativeInfinity;
          do {
            final size = switch (verbs[last]) {
              PathVerb.move || PathVerb.line => 2,
              PathVerb.cubic => 6,
              _ => 0,
            };
            for (var i = next; i < next + size; i += 2) {
              final x = points[i];
              final y = points[i + 1];
              if (x < near) near = x;
              if (x > far) far = x;
              if (y < low) low = y;
              if (y > high) high = y;
            }
            next += size;
            last++;
          } while (last < end && !(canPart && verbs[last] == PathVerb.move));
          final isInView =
              far * scale + reach > left &&
              near * scale - reach < right &&
              high * scale + reach > top &&
              low * scale - reach < bottom;
          if (isInView) {
            final from = (low * scale - reach - top) ~/ height;
            final to = (high * scale + reach - top) ~/ height;
            for (var i = math.max(0, from); i <= to && i < count; i++) {
              final part = parts[i];
              if (part.source == at) {
                part.ops[part.opCount - 1] += last - verb;
              } else {
                part.op(op, ops[at + 1], ops[at + 2], last - verb, 4);
                part.source = at;
                if (isStroke) {
                  part
                    ..number(numbers[number])
                    ..number(numbers[number + 1]);
                }
              }
              part.path(verbs, verb, last, points, point, next);
            }
          }
          verb = last;
          point = next;
        }
        if (isStroke) number += 2;
        at += 4;
      case DrawOp.glyphs:
        for (final part in parts) {
          part.op(op, ops[at + 1], ops[at + 2], ops[at + 3], 4);
        }
        at += 4;
      case DrawOp.clip:
        final end = verb + ops[at + 2];
        var next = point;
        for (var i = verb; i < end; i++) {
          next += switch (verbs[i]) {
            PathVerb.move || PathVerb.line => 2,
            PathVerb.cubic => 6,
            _ => 0,
          };
        }
        for (final part in parts) {
          part
            ..op(op, ops[at + 1], ops[at + 2], 0, 3)
            ..path(verbs, verb, end, points, point, next);
        }
        verb = end;
        point = next;
        at += 3;
      default:
        for (final part in parts) {
          part.op(op, 0, 0, 0, 1);
        }
        at++;
    }
  }
  return [
    for (final (i, part) in parts.indexed)
      if (math.min(bottom, top + (i + 1) * height) > top + i * height)
        (
          page: PageOps(
            ops: part.ops.sublist(0, part.opCount),
            numbers: part.numbers.sublist(0, part.numberCount),
            verbs: part.verbs.sublist(0, part.verbCount),
            points: part.points.sublist(0, part.pointCount),
            glyphColors: page.glyphColors,
            shadings: const [],
            patterns: const [],
            texts: const [],
          ),
          top: top + i * height,
          height: math.min(bottom, top + (i + 1) * height) - top - i * height,
        ),
  ];
}
