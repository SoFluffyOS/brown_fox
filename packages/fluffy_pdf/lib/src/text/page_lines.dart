import 'dart:math' as math;

import 'package:fluffy_pdf/src/engine/messages.dart';

/// Finds places in the text of a page, and the boxes of a part of it.
extension PageLines on PageText {
  static const int _lineBreak = 10;

  /// The place between two letters that is closest to ([x], [y]) in points.
  int placeAt(double x, double y) {
    var best = 0;
    var least = double.infinity;
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == _lineBreak) continue;
      final at = i * 4;
      final left = boxes[at];
      final top = boxes[at + 1];
      final right = boxes[at + 2];
      final bottom = boxes[at + 3];
      final dx = math.max(0, math.max(left - x, x - right));
      final dy = math.max(0, math.max(top - y, y - bottom));
      // A line reaches further to its sides than up and down.
      final distance = dx + dy * 4;
      if (distance >= least) continue;
      least = distance.toDouble();
      best = switch (x > (left + right) / 2) {
        true => i + 1,
        false => i,
      };
    }
    return best;
  }

  /// The letter at ([x], [y]) in points, or the closest one within [slack], or
  /// -1.
  int letterAt(double x, double y, {double slack = 0}) {
    var best = -1;
    var least = double.infinity;
    var leastOff = double.infinity;
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == _lineBreak) continue;
      final at = i * 4;
      final top = boxes[at + 1];
      final bottom = boxes[at + 3];
      final dx = math.max(boxes[at] - x, x - boxes[at + 2]);
      final dy = math.max(top - y, y - bottom);
      if (dx > slack || dy > slack) continue;
      final distance = math.max(0.0, dx) + math.max(0.0, dy);
      if (distance > least) continue;
      // Lines that are set tight overlap. The one whose middle is closer wins.
      final off = (y - (top + bottom) / 2).abs();
      if (distance == least && off >= leastOff) continue;
      best = i;
      least = distance;
      leastOff = off;
    }
    return best;
  }

  static final RegExp _wordPart = RegExp(
    r"[\p{L}\p{M}\p{N}_'\u2019]",
    unicode: true,
  );

  /// Letters of languages that are written without spaces.
  static bool _isWord(int unit) =>
      unit >= 0x2E80 && unit < 0xA000 || unit >= 0xF900 && unit < 0xFB00;

  bool _isWordPart(int index) =>
      _wordPart.hasMatch(text[index]) && !_isWord(text.codeUnitAt(index));

  /// Where the word around the letter [index] starts and ends.
  (int, int) wordAt(int index) {
    if (text.isEmpty) return (0, 0);
    final at = index.clamp(0, text.length - 1);
    if (!_isWordPart(at)) return (at, at + 1);
    var start = at;
    var end = at + 1;
    while (start > 0 && _isWordPart(start - 1)) {
      start--;
    }
    while (end < text.length && _isWordPart(end)) {
      end++;
    }
    return (start, end);
  }

  /// The boxes of the text from [start] up to [end], one for each line: left,
  /// top, right and bottom in points.
  List<double> boxesOf(int start, int end) {
    final lines = <double>[];
    var isOpen = false;
    for (var i = math.max(0, start); i < end && i < text.length; i++) {
      if (text.codeUnitAt(i) == _lineBreak) {
        isOpen = false;
        continue;
      }
      final from = i * 4;
      final left = boxes[from];
      final top = boxes[from + 1];
      final right = boxes[from + 2];
      final bottom = boxes[from + 3];
      if (!isOpen) {
        lines.addAll([left, top, right, bottom]);
        isOpen = true;
        continue;
      }
      final at = lines.length - 4;
      lines[at] = math.min(lines[at], left);
      lines[at + 1] = math.min(lines[at + 1], top);
      lines[at + 2] = math.max(lines[at + 2], right);
      lines[at + 3] = math.max(lines[at + 3], bottom);
    }
    return lines;
  }
}
