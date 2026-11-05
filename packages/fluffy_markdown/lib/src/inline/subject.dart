import 'dart:typed_data';

import 'package:fluffy_markdown/src/block/block.dart';
import 'package:fluffy_markdown/src/text/text.dart';

/// The text of a leaf block as inline parsing reads it: its lines one after
/// another, each ended by its line ending. Where the lines follow each
/// other in the source with nothing between them, as a paragraph at the
/// top of a document does, the text is the source and positions are source
/// offsets; otherwise the lines are joined into a text of their own and
/// [toSource] maps a position back.
final class Subject {
  Subject();

  /// The text positions index into.
  String text = '';

  /// The subject's range in [text].
  int start = 0;
  int end = 0;

  /// Whether [text] is the source, so positions are source offsets.
  bool isSource = true;

  var _segmentCount = 0;
  var _textStart = Int32List(8);
  var _sourceStart = Int32List(8);
  var _length = Int32List(8);

  /// The source text.
  String source = '';

  /// Reads the lines `[first, first + count)` of [blocks] over [sourceText].
  void readLines(String sourceText, BlockTable blocks, int first, int count) {
    source = sourceText;
    _segmentCount = 0;
    if (count == 0) {
      text = sourceText;
      isSource = true;
      start = 0;
      end = 0;
      return;
    }
    final last = first + count - 1;
    var adjacent = true;
    for (var line = first; line < last; line++) {
      final after = _afterLineEnd(sourceText, blocks.lineContentEnd[line]);
      if (after != blocks.lineContentStart[line + 1]) {
        adjacent = false;
        break;
      }
    }
    if (adjacent) {
      text = sourceText;
      isSource = true;
      start = blocks.lineContentStart[first];
      end = _trimEnd(sourceText, start, blocks.lineContentEnd[last]);
      return;
    }
    isSource = false;
    final buffer = StringBuffer();
    _ensure(count);
    for (var line = first; line <= last; line++) {
      final segment = _segmentCount++;
      final from = blocks.lineContentStart[line];
      final to = blocks.lineContentEnd[line];
      _textStart[segment] = buffer.length;
      _sourceStart[segment] = from;
      _length[segment] = to - from;
      buffer.write(sourceText.substring(from, to));
      if (line < last) buffer.writeCharCode(Chars.lineFeed);
    }
    text = buffer.toString();
    start = 0;
    end = _trimEnd(text, 0, text.length);
  }

  /// Reads `[from, to)` of [sourceText], one line of its own.
  void readRange(String sourceText, int from, int to) {
    source = sourceText;
    text = sourceText;
    isSource = true;
    _segmentCount = 0;
    start = from;
    end = to;
  }

  void _ensure(int count) {
    if (_textStart.length >= count) return;
    _textStart = Int32List(count * 2);
    _sourceStart = Int32List(count * 2);
    _length = Int32List(count * 2);
  }

  static int _afterLineEnd(String text, int lineEnd) {
    if (lineEnd >= text.length) return lineEnd;
    final unit = text.codeUnitAt(lineEnd);
    if (unit == Chars.carriageReturn) {
      final crlf =
          lineEnd + 1 < text.length &&
          text.codeUnitAt(lineEnd + 1) == Chars.lineFeed;
      return switch (crlf) {
        true => lineEnd + 2,
        false => lineEnd + 1,
      };
    }
    return lineEnd + 1;
  }

  static int _trimEnd(String text, int start, int end) {
    var cursor = end;
    while (cursor > start && Chars.isAsciiSpace(text.codeUnitAt(cursor - 1))) {
      cursor--;
    }
    return cursor;
  }

  var _lastSegment = 0;

  /// The segment holding the text position [position]: the line it is on,
  /// its line ending counting as the line's.
  int segmentOf(int position) {
    var segment = _lastSegment;
    if (segment >= _segmentCount) segment = 0;
    while (segment > 0 && position < _textStart[segment]) {
      segment--;
    }
    while (segment + 1 < _segmentCount && position >= _textStart[segment + 1]) {
      segment++;
    }
    _lastSegment = segment;
    return segment;
  }

  /// The source offset of the text position [position].
  int toSource(int position) {
    if (isSource) return position;
    final segment = segmentOf(position);
    final offset = position - _textStart[segment];
    if (offset <= _length[segment]) return _sourceStart[segment] + offset;
    return _sourceStart[segment] + _length[segment];
  }

  /// Calls [piece] with the source ranges `[from, to)` that the text
  /// `[start, end)` comes from, joining pieces only whitespace keeps apart
  /// in the source: one piece for text a line ending runs through when
  /// only spaces and tabs stand between the lines.
  void sourcePieces(int from, int to, void Function(int from, int to) piece) {
    if (from >= to) return;
    if (isSource) {
      piece(from, to);
      return;
    }
    var pieceStart = -1;
    var pieceEnd = -1;
    var cursor = from;
    while (cursor < to) {
      final segment = segmentOf(cursor);
      final segmentEnd = _textStart[segment] + _length[segment];
      final hasLineEnd = segment + 1 < _segmentCount;
      final stop = switch (hasLineEnd) {
        true => _min(to, segmentEnd + 1),
        false => _min(to, segmentEnd),
      };
      final sourceFrom = _sourceStart[segment] + (cursor - _textStart[segment]);
      final sourceTo = _sourceStart[segment] + (stop - _textStart[segment]);
      final joins = pieceEnd >= 0 && _blankBetween(pieceEnd, sourceFrom);
      if (joins) {
        pieceEnd = sourceTo;
      } else {
        if (pieceStart >= 0) piece(pieceStart, pieceEnd);
        pieceStart = sourceFrom;
        pieceEnd = sourceTo;
      }
      if (stop <= cursor) break;
      cursor = stop;
    }
    if (pieceStart >= 0) piece(pieceStart, pieceEnd);
  }

  static int _min(int a, int b) => switch (a < b) {
    true => a,
    false => b,
  };

  bool _blankBetween(int from, int to) {
    if (to < from) return false;
    for (var index = from; index < to; index++) {
      final unit = source.codeUnitAt(index);
      if (!Chars.isAsciiSpace(unit)) return false;
    }
    return true;
  }
}
