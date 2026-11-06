import 'package:fluffy_core/fluffy_core.dart';

/// One cell of a [TableContent]: what it says as plain text, and as the
/// HTML a paste into a document keeps.
final class TableCellContent {
  const TableCellContent({
    required this.text,
    required this.html,
    required this.header,
    this.columnSpan = 1,
    this.rowSpan = 1,
    this.align,
  });

  /// The text the cell shows, marks left out, on one line.
  final String text;

  /// The cell's inline content as HTML: emphasis, code, links and images
  /// stay, anything else is its text.
  final String html;

  /// Whether the cell is a `th`.
  final bool header;

  final int columnSpan;
  final int rowSpan;

  /// The cell's `align` as written: `left`, `center` or `right`.
  final String? align;
}

/// The rows and cells of a table element, read off the arena for copying:
/// as tab-separated text a spreadsheet splits into cells, and as an HTML
/// table a document keeps the look of.
final class TableContent {
  const TableContent._(this.rows);

  /// The rows in document order; a row holds the cells it starts, a cell
  /// covering more than one column or row once.
  final List<List<TableCellContent>> rows;

  /// The content of the `table` element [table], or `null` when [table] is
  /// not one.
  static TableContent? read(DocumentArena arena, int table) {
    if (table < 0 || table >= arena.length) return null;
    if (arena.tagAtom[table] != Atoms.table) return null;
    final rows = <List<TableCellContent>>[];
    _collectRows(arena, table, rows);
    return TableContent._(rows);
  }

  static void _collectRows(
    DocumentArena arena,
    int parent,
    List<List<TableCellContent>> rows,
  ) {
    var child = arena.firstChildIdx[parent];
    while (child != DocumentArena.noNode) {
      final tag = arena.tagAtom[child];
      switch (tag) {
        case Atoms.thead || Atoms.tbody || Atoms.tfoot:
          _collectRows(arena, child, rows);
        case Atoms.tr:
          rows.add(_readRow(arena, child));
      }
      child = arena.nextSiblingIdx[child];
    }
  }

  static List<TableCellContent> _readRow(DocumentArena arena, int row) {
    final cells = <TableCellContent>[];
    var child = arena.firstChildIdx[row];
    while (child != DocumentArena.noNode) {
      final tag = arena.tagAtom[child];
      if (tag == Atoms.td || tag == Atoms.th) {
        cells.add(_readCell(arena, child, header: tag == Atoms.th));
      }
      child = arena.nextSiblingIdx[child];
    }
    return cells;
  }

  static TableCellContent _readCell(
    DocumentArena arena,
    int cell, {
    required bool header,
  }) {
    final text = StringBuffer();
    final html = StringBuffer();
    _writeText(arena, cell, text);
    _writeHtml(arena, cell, html);
    return TableCellContent(
      text: text.toString().replaceAll(_whitespace, ' ').trim(),
      html: html.toString().trim(),
      header: header,
      columnSpan: _span(arena, cell, 'colspan'),
      rowSpan: _span(arena, cell, 'rowspan'),
      align: _align(arena, cell),
    );
  }

  static final _whitespace = RegExp(r'[\s ]+');

  static int _span(DocumentArena arena, int cell, String name) {
    final value = arena.attribute(cell, arena.atoms.intern(name));
    final span = int.tryParse(value?.trim() ?? '') ?? 1;
    return span.clamp(1, 1000);
  }

  static String? _align(DocumentArena arena, int cell) {
    final value = arena.attribute(cell, arena.atoms.intern('align'));
    return switch (value?.trim().toLowerCase()) {
      'left' => 'left',
      'center' => 'center',
      'right' => 'right',
      _ => null,
    };
  }

  static const _skipped = {'script', 'style', 'template', 'noscript'};

  static void _writeText(DocumentArena arena, int node, StringBuffer out) {
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      final tag = arena.tagAtom[child];
      if (tag == Atoms.text) {
        out.write(arena.textOf(child));
      } else if (arena.isElement(child)) {
        final name = arena.atoms.resolve(tag);
        if (tag == Atoms.br) {
          out.write(' ');
        } else if (tag == Atoms.img) {
          out.write(arena.attribute(child, arena.atoms.intern('alt')) ?? '');
        } else if (!_skipped.contains(name) && tag != Atoms.input) {
          _writeText(arena, child, out);
        }
      }
      child = arena.nextSiblingIdx[child];
    }
  }

  static const _inline = {
    'strong',
    'b',
    'em',
    'i',
    'u',
    'del',
    's',
    'strike',
    'code',
    'kbd',
    'mark',
    'sub',
    'sup',
    'small',
  };

  static void _writeHtml(DocumentArena arena, int node, StringBuffer out) {
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      final tag = arena.tagAtom[child];
      if (tag == Atoms.text) {
        out.write(_escape(arena.textOf(child)));
      } else if (arena.isElement(child)) {
        _writeElement(arena, child, tag, out);
      }
      child = arena.nextSiblingIdx[child];
    }
  }

  static void _writeElement(
    DocumentArena arena,
    int element,
    int tag,
    StringBuffer out,
  ) {
    final name = arena.atoms.resolve(tag);
    if (_skipped.contains(name) || tag == Atoms.input) return;
    if (tag == Atoms.br) {
      out.write('<br>');
      return;
    }
    if (tag == Atoms.img) {
      final source = arena.attribute(element, Atoms.srcAttr);
      if (source == null) return;
      final alt = arena.attribute(element, arena.atoms.intern('alt')) ?? '';
      out.write('<img src="${_escape(source)}" alt="${_escape(alt)}">');
      return;
    }
    if (tag == Atoms.a) {
      final href = arena.attribute(element, Atoms.hrefAttr);
      if (href == null) {
        _writeHtml(arena, element, out);
        return;
      }
      out.write('<a href="${_escape(href)}">');
      _writeHtml(arena, element, out);
      out.write('</a>');
      return;
    }
    if (!_inline.contains(name)) {
      _writeHtml(arena, element, out);
      return;
    }
    out.write('<$name>');
    _writeHtml(arena, element, out);
    out.write('</$name>');
  }

  static String _escape(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  /// The table as text a spreadsheet pastes into cells: tabs between a
  /// row's cells, a newline between rows. A cell a span covers is empty.
  String toTabSeparated() {
    final grid = <List<String>>[];
    for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
      while (grid.length <= rowIndex) {
        grid.add([]);
      }
      var column = 0;
      for (final cell in rows[rowIndex]) {
        while (column < grid[rowIndex].length &&
            grid[rowIndex][column] == _covered) {
          column++;
        }
        for (var down = 0; down < cell.rowSpan; down++) {
          final rowAt = rowIndex + down;
          while (grid.length <= rowAt) {
            grid.add([]);
          }
          for (var across = 0; across < cell.columnSpan; across++) {
            _put(grid[rowAt], column + across, switch ((down, across)) {
              (0, 0) => cell.text,
              _ => _covered,
            });
          }
        }
        column += cell.columnSpan;
      }
    }
    return [
      for (final row in grid)
        [
          for (final cell in row)
            switch (cell == _covered) {
              true => '',
              false => cell,
            },
        ].join('\t'),
    ].join('\n');
  }

  /// Marks a grid slot a span covers; no cell's text is this.
  static const _covered = '\u0000';

  static void _put(List<String> row, int column, String value) {
    while (row.length <= column) {
      row.add('');
    }
    row[column] = value;
  }

  static const _border = 'border:1px solid #bbb;padding:4px 8px';

  /// The table as an HTML fragment, with the borders and alignment it was
  /// shown with written inline, so a document that pastes it keeps them.
  String toHtml() {
    final out = StringBuffer(
      '<table style="border-collapse:collapse;border:1px solid #bbb">',
    );
    for (final row in rows) {
      out.write('<tr>');
      for (final cell in row) {
        final tag = switch (cell.header) {
          true => 'th',
          false => 'td',
        };
        final align = switch (cell.align) {
          final value? => ';text-align:$value',
          null => '',
        };
        final spans = StringBuffer();
        if (cell.columnSpan > 1) spans.write(' colspan="${cell.columnSpan}"');
        if (cell.rowSpan > 1) spans.write(' rowspan="${cell.rowSpan}"');
        out.write(
          '<$tag$spans style="$_border$align">${cell.html}</$tag>',
        );
      }
      out.write('</tr>');
    }
    out.write('</table>');
    return out.toString();
  }
}
