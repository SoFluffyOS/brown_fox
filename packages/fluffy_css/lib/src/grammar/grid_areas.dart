import 'package:fluffy_css/src/grammar/css_token.dart';

/// Whether the strings of a `grid-template-areas` value make a grid: every
/// row as many cells long, each named area a rectangle, and no cell that is
/// neither a name nor dots. A value that does not is invalid, and the
/// declaration is dropped, as Chrome drops it.
abstract final class GridAreas {
  static bool wellFormed(List<CssToken> tokens) {
    final rows = <List<String>>[];
    for (final token in tokens) {
      if (token.kind != TokenKind.string) continue;
      final cells = cellsOf(token.text);
      if (cells == null || cells.isEmpty) return false;
      rows.add(cells);
    }
    if (rows.isEmpty) return true;
    final columns = rows.first.length;
    if (rows.any((row) => row.length != columns)) return false;
    return _rectangular(rows, columns);
  }

  /// The cells of the quoted [text], dots standing for an empty cell as
  /// `.`, or `null` when one is neither a name nor dots. A name and a run
  /// of dots are cells of their own with or without white space between
  /// them, as minified styles write them (`"a a.b b"`).
  static List<String>? cellsOf(String text) {
    final body = switch (text.length >= 2) {
      true => text.substring(1, text.length - 1),
      false => '',
    };
    final cells = <String>[];
    var index = 0;
    while (index < body.length) {
      final unit = body.codeUnitAt(index);
      if (_isSpace(unit)) {
        index++;
        continue;
      }
      final start = index;
      if (unit == _dot) {
        while (index < body.length && body.codeUnitAt(index) == _dot) {
          index++;
        }
        cells.add('.');
        continue;
      }
      while (index < body.length && _isNameUnit(body.codeUnitAt(index))) {
        index++;
      }
      if (index == start) return null;
      cells.add(body.substring(start, index));
    }
    return cells;
  }

  /// Whether each name of [rows] covers the whole box from its first row
  /// and leftmost column to its last row and rightmost column.
  static bool _rectangular(List<List<String>> rows, int columns) {
    final bounds = <String, List<int>>{};
    for (var row = 0; row < rows.length; row++) {
      for (var column = 0; column < columns; column++) {
        final name = rows[row][column];
        if (name == '.') continue;
        final box = bounds[name];
        if (box == null) {
          bounds[name] = [row, column, row, column];
          continue;
        }
        if (row > box[2]) box[2] = row;
        if (column < box[1]) box[1] = column;
        if (column > box[3]) box[3] = column;
      }
    }
    for (final MapEntry(key: name, value: box) in bounds.entries) {
      for (var row = box[0]; row <= box[2]; row++) {
        for (var column = box[1]; column <= box[3]; column++) {
          if (rows[row][column] != name) return false;
        }
      }
    }
    return true;
  }

  static const int _dot = 0x2E;

  static bool _isSpace(int unit) =>
      unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0C;

  static bool _isNameUnit(int unit) =>
      (unit >= 0x61 && unit <= 0x7A) ||
      (unit >= 0x41 && unit <= 0x5A) ||
      (unit >= 0x30 && unit <= 0x39) ||
      unit == 0x2D ||
      unit == 0x5F ||
      unit >= 0x80;
}
