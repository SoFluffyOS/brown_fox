import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_svg/src/geometry/geometry.dart';

/// What markers need from the renderer drawing them.
abstract interface class SvgMarkerHost {
  DocumentArena get arena;

  /// [raw], a length, in user units against [basis] for percentages.
  double parseLength(String raw, double basis);

  double get viewportWidth;
  double get viewportHeight;

  /// Draws the children of [node] as the document draws them.
  void drawChildren(ui.Canvas canvas, int node);

  Affine fitViewBox(
    int node,
    (double, double, double, double) box,
    double width,
    double height,
  );

  (double, double, double, double)? viewBoxOf(int node);
}

/// A vertex of a shape: where it is and the directions the path comes in
/// and goes out, in radians (`null` where there is none).
typedef SvgVertex = ({double x, double y, double? inAngle, double? outAngle});

/// Collects the vertices of path data, a command at a time, for markers.
final class SvgVertexSink implements SvgPathSink {
  final List<SvgVertex> vertices = [];

  double _x = 0;
  double _y = 0;
  double _startX = 0;
  double _startY = 0;

  /// The vertex the current subpath starts at, and the direction its first
  /// segment leaves in, for a close.
  int _subpathStart = -1;
  double? _firstOut;

  /// Whether the current command has drawn a segment yet: an arc's later
  /// curves continue its one segment.
  bool _inCommand = false;

  @override
  void command() => _inCommand = false;

  @override
  void moveTo(double x, double y) {
    _x = _startX = x;
    _y = _startY = y;
    vertices.add((x: x, y: y, inAngle: null, outAngle: null));
    _subpathStart = vertices.length - 1;
    _firstOut = null;
  }

  void _segment(double endX, double endY, double? outAngle, double? inAngle) {
    if (vertices.isEmpty) moveTo(_x, _y);
    if (_inCommand) {
      // A later curve of the same arc: the segment ends further on.
      vertices
        ..removeLast()
        ..add((x: endX, y: endY, inAngle: inAngle, outAngle: null));
    } else {
      final last = vertices.removeLast();
      vertices
        ..add((x: last.x, y: last.y, inAngle: last.inAngle, outAngle: outAngle))
        ..add((x: endX, y: endY, inAngle: inAngle, outAngle: null));
      if (vertices.length - 2 == _subpathStart) _firstOut = outAngle;
    }
    _inCommand = true;
    _x = endX;
    _y = endY;
  }

  static double? _angle(double dx, double dy) {
    if (dx == 0 && dy == 0) return null;
    return math.atan2(dy, dx);
  }

  @override
  void lineTo(double x, double y) {
    final angle = _angle(x - _x, y - _y);
    _segment(x, y, angle, angle);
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
    final out =
        _angle(x1 - _x, y1 - _y) ??
        _angle(x2 - _x, y2 - _y) ??
        _angle(x3 - _x, y3 - _y);
    final into =
        _angle(x3 - x2, y3 - y2) ??
        _angle(x3 - x1, y3 - y1) ??
        _angle(x3 - _x, y3 - _y);
    _segment(x3, y3, out, into);
  }

  @override
  void quadraticBezierTo(double x1, double y1, double x2, double y2) {
    final out = _angle(x1 - _x, y1 - _y) ?? _angle(x2 - _x, y2 - _y);
    final into = _angle(x2 - x1, y2 - y1) ?? _angle(x2 - _x, y2 - _y);
    _segment(x2, y2, out, into);
  }

  @override
  void close() {
    if (_subpathStart < 0) return;
    final closing = _angle(_startX - _x, _startY - _y);
    if (closing != null) {
      _inCommand = false;
      _segment(_startX, _startY, closing, closing);
    }
    // The closing vertex leaves along the subpath's first segment, and the
    // start vertex is entered by the closing segment.
    final end = vertices.removeLast();
    vertices.add((
      x: end.x,
      y: end.y,
      inAngle: end.inAngle,
      outAngle: _firstOut,
    ));
    final start = vertices[_subpathStart];
    vertices[_subpathStart] = (
      x: start.x,
      y: start.y,
      inAngle: end.inAngle,
      outAngle: start.outAngle,
    );
    _x = _startX;
    _y = _startY;
  }
}

/// Draws the markers of a shape as Chrome does: `marker-start`,
/// `marker-mid` and `marker-end` at its vertices, turned by `orient`
/// (`auto`, `auto-start-reverse` or an angle), scaled by the stroke width
/// in `markerUnits="strokeWidth"`, fitted by `viewBox` into `markerWidth`
/// by `markerHeight` around `refX`, `refY`, clipped there unless overflow
/// is visible.
final class SvgMarkers {
  SvgMarkers(this.host);

  final SvgMarkerHost host;

  DocumentArena get _arena => host.arena;
  late final AtomTable _atoms = _arena.atoms;
  late final int _refX = _atoms.intern('refx');
  late final int _refY = _atoms.intern('refy');
  late final int _markerWidth = _atoms.intern('markerwidth');
  late final int _markerHeight = _atoms.intern('markerheight');
  late final int _markerUnits = _atoms.intern('markerunits');
  late final int _orient = _atoms.intern('orient');

  int _depth = 0;

  static final RegExp _url = RegExp(r'''url\(\s*["']?#([^"')\s]+)["']?\s*\)''');

  int _markerOf(ComputedStyle style, int prop) {
    final atom = style.rawAtom(prop);
    if (atom < 0) return DocumentArena.noNode;
    final match = _url.firstMatch(_atoms.resolve(atom));
    if (match == null) return DocumentArena.noNode;
    final target = _arena.elementById(_atoms.intern(match.group(1) ?? ''));
    if (target == DocumentArena.noNode) return target;
    if (_atoms.resolve(_arena.tagAtom[target]) != 'marker') {
      return DocumentArena.noNode;
    }
    return target;
  }

  /// Whether [style] asks for any marker.
  bool hasMarkers(ComputedStyle style) =>
      style.rawAtom(Prop.markerStart) >= 0 ||
      style.rawAtom(Prop.markerMid) >= 0 ||
      style.rawAtom(Prop.markerEnd) >= 0;

  /// Draws the markers [style] asks for at [vertices].
  void draw(
    ui.Canvas canvas,
    ComputedStyle style,
    List<SvgVertex> vertices,
    double strokeWidth,
  ) {
    if (vertices.isEmpty || _depth > 2) return;
    final start = _markerOf(style, Prop.markerStart);
    final mid = _markerOf(style, Prop.markerMid);
    final end = _markerOf(style, Prop.markerEnd);
    _depth++;
    try {
      for (var index = 0; index < vertices.length; index++) {
        final first = index == 0;
        final last = index == vertices.length - 1;
        final marker = switch ((first, last)) {
          (true, _) => start,
          (_, true) => end,
          _ => mid,
        };
        if (marker != DocumentArena.noNode) {
          _place(canvas, marker, vertices[index], strokeWidth, isStart: first);
        }
        // A single vertex is both the start and the end.
        if (first && last && end != DocumentArena.noNode) {
          _place(canvas, end, vertices[index], strokeWidth, isStart: false);
        }
      }
    } finally {
      _depth--;
    }
  }

  double _number(int node, int attribute, double fallback, double basis) {
    final raw = _arena.attribute(node, attribute);
    if (raw == null) return fallback;
    return host.parseLength(raw, basis);
  }

  void _place(
    ui.Canvas canvas,
    int marker,
    SvgVertex vertex,
    double strokeWidth, {
    required bool isStart,
  }) {
    final width = _number(marker, _markerWidth, 3, host.viewportWidth);
    final height = _number(marker, _markerHeight, 3, host.viewportHeight);
    if (width <= 0 || height <= 0) return;
    final orient = (_arena.attribute(marker, _orient) ?? '0').trim();
    final angle = switch (orient) {
      'auto' => _bisector(vertex),
      'auto-start-reverse' => switch (isStart) {
        true => _bisector(vertex) + math.pi,
        false => _bisector(vertex),
      },
      _ =>
        Affine.angleOrNumber(
              double.tryParse(orient.replaceAll(RegExp(r'[a-z]+$'), '')) ?? 0,
              RegExp(r'[a-z]+$').firstMatch(orient)?.group(0) ?? 'deg',
            ) *
            math.pi /
            180,
    };
    final scale = switch ((_arena.attribute(marker, _markerUnits) ?? '')
        .trim()) {
      'userSpaceOnUse' => 1.0,
      _ => strokeWidth,
    };
    final box = host.viewBoxOf(marker);
    final fit = switch (box) {
      final viewBox? => host.fitViewBox(marker, viewBox, width, height),
      null => Affine.identity,
    };
    final refX = _number(marker, _refX, 0, box?.$3 ?? width);
    final refY = _number(marker, _refY, 0, box?.$4 ?? height);
    final (anchorX, anchorY) = fit.apply(refX, refY);
    canvas.save();
    canvas
      ..translate(vertex.x, vertex.y)
      ..rotate(angle)
      ..scale(scale, scale)
      ..translate(-anchorX, -anchorY);
    final overflow = _overflowVisible(marker);
    if (!overflow) canvas.clipRect(ui.Rect.fromLTWH(0, 0, width, height));
    if (!fit.isIdentity) canvas.transform(fit.toMatrix4());
    host.drawChildren(canvas, marker);
    canvas.restore();
  }

  bool _overflowVisible(int marker) {
    final raw = (_arena.attribute(marker, _atoms.intern('overflow')) ?? '')
        .trim();
    if (raw == 'visible' || raw == 'auto') return true;
    final style = _arena.attribute(marker, _atoms.intern('style')) ?? '';
    return RegExp(r'overflow\s*:\s*(visible|auto)').hasMatch(style);
  }

  /// The direction a marker at [vertex] points: the bisector of the
  /// directions the path comes in and goes out.
  static double _bisector(SvgVertex vertex) {
    final into = vertex.inAngle;
    final out = vertex.outAngle;
    if (into == null && out == null) return 0;
    if (into == null) return out ?? 0;
    if (out == null) return into;
    var difference = out - into;
    while (difference > math.pi) {
      difference -= 2 * math.pi;
    }
    while (difference < -math.pi) {
      difference += 2 * math.pi;
    }
    return into + difference / 2;
  }
}
