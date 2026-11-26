import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_svg/src/geometry/svg_path.dart';

/// Path data read into numbers, as any isolate can: a picture parsed on
/// another isolate brings its paths along this way, and the root isolate,
/// the only one that can make a `ui.Path`, only replays them.
///
/// It also keeps the box `ui.Path.getBounds` gives (every point of the
/// path, control points too, kept as 32-bit floats as the path keeps
/// them), so drawing does not ask the engine for it.
final class SvgPathData implements SvgPathSink {
  SvgPathData();

  /// The path data [data] holds from [start] to [end], or `null` when it
  /// holds an `&` there (see [SvgPathParser.parseRange]).
  static SvgPathData? parseSpan(String data, int start, int end) {
    final path = SvgPathData();
    if (!SvgPathParser.parseRange(data, start, end, path)) return null;
    return path._finish();
  }

  /// The path data [data] holds.
  static SvgPathData parse(String data) {
    final path = SvgPathData();
    SvgPathParser.parseInto(data, path);
    return path._finish();
  }

  static const int _move = 0;
  static const int _line = 1;
  static const int _cubic = 2;
  static const int _quadratic = 3;
  static const int _close = 4;

  var _verbs = Uint8List(16);
  var _verbCount = 0;
  var _points = Float32List(64);
  var _pointCount = 0;

  /// The box as 32-bit floats; inverted (left above right) while empty.
  final Float32List _box = Float32List(4)
    ..[0] = double.infinity
    ..[1] = double.infinity
    ..[2] = double.negativeInfinity
    ..[3] = double.negativeInfinity;

  /// A move nothing was drawn from yet: the engine leaves out of the box
  /// a move another move replaces or that ends the path.
  var _pendingMove = false;

  /// Whether the box is the one the engine gives: not when the path holds
  /// a move nothing is drawn from, whose place in the box differs between
  /// engines.
  var _boxKnown = true;

  /// The number of path verbs, for tests.
  int get verbCount => _verbCount;

  /// The box `ui.Path.getBounds` gives for this path, or `null` when that
  /// is not known without asking the engine.
  ui.Rect? get bounds {
    if (!_boxKnown) return null;
    if (_verbCount == 0) return ui.Rect.zero;
    if (_box[0] > _box[2]) return null;
    return ui.Rect.fromLTRB(_box[0], _box[1], _box[2], _box[3]);
  }

  SvgPathData _finish() {
    // A path of one move and nothing else is boxed at that point by some
    // engines and dropped by others.
    if (_pendingMove) _boxKnown = false;
    _verbs = Uint8List.sublistView(_verbs, 0, _verbCount);
    _points = Float32List.sublistView(_points, 0, _pointCount);
    return this;
  }

  void _verb(int verb) {
    if (_verbCount == _verbs.length) {
      _verbs = Uint8List(_verbs.length * 2)..setRange(0, _verbCount, _verbs);
    }
    _verbs[_verbCount++] = verb;
  }

  void _point(double x, double y) {
    if (_pointCount + 2 > _points.length) {
      _points = Float32List(_points.length * 2)
        ..setRange(0, _pointCount, _points);
    }
    _points[_pointCount++] = x;
    _points[_pointCount++] = y;
  }

  /// Adds the last [count] points to the box, as the floats they are kept
  /// as.
  void _boxLast(int count) {
    for (var index = _pointCount - count * 2; index < _pointCount; index += 2) {
      final x = _points[index];
      final y = _points[index + 1];
      if (x < _box[0]) _box[0] = x;
      if (y < _box[1]) _box[1] = y;
      if (x > _box[2]) _box[2] = x;
      if (y > _box[3]) _box[3] = y;
    }
  }

  void _drawn(int count) {
    if (_pendingMove) {
      _pendingMove = false;
      _boxLast(count + 1);
      return;
    }
    _boxLast(count);
  }

  @override
  void command() {}

  @override
  void moveTo(double x, double y) {
    if (_pendingMove) _boxKnown = false;
    _verb(_move);
    _point(x, y);
    _pendingMove = true;
  }

  @override
  void lineTo(double x, double y) {
    _verb(_line);
    _point(x, y);
    _drawn(1);
  }

  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {
    _verb(_cubic);
    _point(x1, y1);
    _point(x2, y2);
    _point(x3, y3);
    _drawn(3);
  }

  @override
  void quadraticBezierTo(double x1, double y1, double x2, double y2) {
    _verb(_quadratic);
    _point(x1, y1);
    _point(x2, y2);
    _drawn(2);
  }

  @override
  void close() {
    // Closing right after a move draws nothing from it.
    if (_pendingMove) _boxKnown = false;
    _verb(_close);
  }

  /// The path, made on the root isolate.
  ui.Path toPath() {
    final path = ui.Path();
    final points = _points;
    var at = 0;
    for (var index = 0; index < _verbCount; index++) {
      switch (_verbs[index]) {
        case _move:
          path.moveTo(points[at], points[at + 1]);
          at += 2;
        case _line:
          path.lineTo(points[at], points[at + 1]);
          at += 2;
        case _cubic:
          path.cubicTo(
            points[at],
            points[at + 1],
            points[at + 2],
            points[at + 3],
            points[at + 4],
            points[at + 5],
          );
          at += 6;
        case _quadratic:
          path.quadraticBezierTo(
            points[at],
            points[at + 1],
            points[at + 2],
            points[at + 3],
          );
          at += 4;
        default:
          path.close();
      }
    }
    return path;
  }
}

/// The path data of the element [node]'s attribute [d] (an atom), read
/// where it lies in the document's source when it can be: a flag's paths
/// are most of its text. `null` when it has none.
SvgPathData? svgPathDataOf(DocumentArena arena, int node, int d) {
  final slot = arena.findAttribute(node, d);
  if (slot == DocumentArena.noNode) return null;
  final source = arena.sourceOf(arena.attrBuffer[slot]);
  if (source is StringSourceText && !arena.attrOverrides.containsKey(slot)) {
    final start = arena.attrStart[slot];
    final end = start + arena.attrLength[slot];
    if (SvgPathData.parseSpan(source.text, start, end) case final data?) {
      return data;
    }
  }
  return SvgPathData.parse(arena.attributeAt(slot));
}
