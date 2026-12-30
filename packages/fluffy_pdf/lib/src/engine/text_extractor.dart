import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/engine/messages.dart';

/// Puts the glyphs of a page together into text, adding the spaces and line
/// breaks that files leave out.
final class TextExtractor {
  final StringBuffer _text = StringBuffer();
  final List<double> _boxes = [];
  double _endX = 0;
  double _endY = 0;
  double _size = 0;
  double _dirX = 1;
  double _dirY = 0;
  bool _endsWithSpace = true;

  void add(
    String text,
    double x,
    double y,
    double dx,
    double dy,
    double ux,
    double uy,
  ) {
    if (text.isEmpty) return;
    final size = math.sqrt(ux * ux + uy * uy);
    if (size == 0) return;
    final length = math.sqrt(dx * dx + dy * dy);
    if (_boxes.isNotEmpty) {
      // How far the pen moved along and across the last line.
      final along = (x - _endX) * _dirX + (y - _endY) * _dirY;
      final across = ((x - _endX) * _dirY - (y - _endY) * _dirX).abs();
      final line = math.max(size, _size);
      if (across > line * 0.5 || along < -line * 2) {
        _addGap('\n');
      } else if (along > line * 0.18 && !_endsWithSpace && text != ' ') {
        _addGap(' ');
      }
    }
    // The box reaches from the descent to the ascent of a typical font.
    final corners = [
      (x - ux * 0.22, y - uy * 0.22),
      (x + ux * 0.8, y + uy * 0.8),
      (x + dx - ux * 0.22, y + dy - uy * 0.22),
      (x + dx + ux * 0.8, y + dy + uy * 0.8),
    ];
    var left = double.infinity;
    var top = double.infinity;
    var right = double.negativeInfinity;
    var bottom = double.negativeInfinity;
    for (final (cx, cy) in corners) {
      left = math.min(left, cx);
      right = math.max(right, cx);
      top = math.min(top, cy);
      bottom = math.max(bottom, cy);
    }
    _text.write(text);
    for (var i = 0; i < text.length; i++) {
      final from = left + (right - left) * i / text.length;
      final to = left + (right - left) * (i + 1) / text.length;
      _boxes.addAll([from, top, to, bottom]);
    }
    _endsWithSpace = text.endsWith(' ') || text.endsWith('\n');
    _endX = x + dx;
    _endY = y + dy;
    _size = size;
    if (length > 0) {
      _dirX = dx / length;
      _dirY = dy / length;
    }
  }

  void _addGap(String gap) {
    _text.write(gap);
    final [top, right, bottom] = _boxes.sublist(_boxes.length - 3);
    _boxes.addAll([right, top, right, bottom]);
    _endsWithSpace = true;
  }

  PageText finish() =>
      (text: _text.toString(), boxes: Float32List.fromList(_boxes));
}
