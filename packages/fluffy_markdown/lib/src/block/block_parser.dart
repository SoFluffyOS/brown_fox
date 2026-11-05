import 'package:fluffy_markdown/src/block/block.dart';
import 'package:fluffy_markdown/src/inline/inline.dart';
import 'package:fluffy_markdown/src/refs/refs.dart';
import 'package:fluffy_markdown/src/text/text.dart';

/// The block structure of a Markdown document, line by line, as cmark-gfm
/// builds it, into a [BlockTable]: containers by the markers that open and
/// continue them, leaf blocks with the lines of their text. Link reference
/// definitions are read off paragraphs as they close.
final class BlockParser {
  BlockParser(this.blocks, this.definitions);

  final BlockTable blocks;
  final LinkDefinitions definitions;

  /// Whether GitHub's block extensions are read: tables, task list items
  /// and footnote definitions.
  bool gfm = true;

  static const int _tabStop = 4;
  static const int _codeIndent = 4;
  static const int _maxListDepth = 100;

  var _text = '';
  var _lineStart = 0;
  var _lineEnd = 0;
  var _offset = 0;
  var _column = 0;
  var _firstNonspace = 0;
  var _firstNonspaceColumn = 0;
  var _indent = 0;
  var _blank = false;
  var _partiallyConsumedTab = false;
  var _lineNumber = 0;
  var _current = BlockTable.none;
  var _root = BlockTable.none;
  var _lastContentEnd = 0;
  final Subject _subject = Subject();

  /// The line the parse is on.
  int get lineNumber => _lineNumber;

  /// Starts a parse of [text]: the table holds the document block alone.
  void begin(String text) {
    _text = text;
    blocks.clear();
    _root = blocks.add(
      BlockKind.document,
      BlockTable.none,
      at: 0,
      lineAt: 0,
      line: 0,
    );
    _current = _root;
    _lineNumber = 0;
    _lastContentEnd = 0;
  }

  /// Goes on with a parse of [text] from the top-level block [first],
  /// dropping it and the blocks after it: the text before its first line
  /// is what the kept blocks were parsed from.
  void resume(String text, int first) {
    _text = text;
    final keepLines = blocks.firstLine[first];
    final line = blocks.startLine[first];
    _root = 0;
    _cutChildren(_root, first);
    blocks.truncate(first, _lineKeep(first, keepLines));
    blocks.setFlag(_root, BlockTable.open, on: true);
    _current = _root;
    _lineNumber = line - 1;
    _lastContentEnd = 0;
  }

  /// The lines to keep: those of the blocks before [first].
  int _lineKeep(int first, int firstLineGuess) {
    var keep = 0;
    for (var block = 0; block < first; block++) {
      final count = blocks.lineCount[block];
      if (count == 0) continue;
      final end = blocks.firstLine[block] + count;
      if (end > keep) keep = end;
    }
    return keep;
  }

  void _cutChildren(int parent, int first) {
    var child = blocks.firstChild[parent];
    var last = BlockTable.none;
    while (child != BlockTable.none && child < first) {
      last = child;
      child = blocks.next[child];
    }
    blocks.lastChild[parent] = last;
    switch (last == BlockTable.none) {
      case true:
        blocks.firstChild[parent] = BlockTable.none;
      case false:
        blocks.next[last] = BlockTable.none;
    }
  }

  /// Parses the lines from [from] to the end of the text.
  void parseLines(int from) {
    var start = from;
    final length = _text.length;
    while (start < length) {
      var end = start;
      while (end < length) {
        final unit = _text.codeUnitAt(end);
        if (unit == Chars.lineFeed || unit == Chars.carriageReturn) break;
        end++;
      }
      _processLine(start, end);
      start = _afterLineEnd(end);
    }
  }

  int _afterLineEnd(int end) {
    if (end >= _text.length) return end;
    if (_text.codeUnitAt(end) == Chars.carriageReturn &&
        end + 1 < _text.length &&
        _text.codeUnitAt(end + 1) == Chars.lineFeed) {
      return end + 2;
    }
    return end + 1;
  }

  /// Closes every open block at the end of the text.
  void finish() {
    while (_current != BlockTable.none) {
      _current = _finalize(_current);
    }
  }

  int _peek(int position) {
    if (position < _lineEnd) return _text.codeUnitAt(position);
    if (position == _lineEnd) return Chars.lineFeed;
    return 0;
  }

  void _processLine(int start, int end) {
    _lineStart = start;
    _lineEnd = end;
    _offset = start;
    _column = 0;
    _firstNonspace = start;
    _firstNonspaceColumn = 0;
    _indent = 0;
    _blank = false;
    _partiallyConsumedTab = false;
    _tableRow = false;
    if (start == 0 && end > 0 && _text.codeUnitAt(0) == 0xFEFF) _offset = 1;
    _lineNumber++;
    final (lastMatched, allMatched) = _checkOpenBlocks();
    if (lastMatched != BlockTable.none) {
      final current = _current;
      final container = _openNewBlocks(lastMatched, allMatched: allMatched);
      if (current == _current) _addText(container, lastMatched);
    }
    if (!_isBlankLine(start, end)) _lastContentEnd = end;
  }

  bool _isBlankLine(int start, int end) {
    for (var index = start; index < end; index++) {
      if (!Chars.isSpaceOrTab(_text.codeUnitAt(index))) return false;
    }
    return true;
  }

  void _findFirstNonspace() {
    var charsToTab = _tabStop - (_column % _tabStop);
    if (_firstNonspace <= _offset) {
      _firstNonspace = _offset;
      _firstNonspaceColumn = _column;
      while (true) {
        final unit = _peek(_firstNonspace);
        if (unit == Chars.space) {
          _firstNonspace++;
          _firstNonspaceColumn++;
          charsToTab--;
          if (charsToTab == 0) charsToTab = _tabStop;
          continue;
        }
        if (unit == Chars.tab) {
          _firstNonspace++;
          _firstNonspaceColumn += charsToTab;
          charsToTab = _tabStop;
          continue;
        }
        break;
      }
    }
    _indent = _firstNonspaceColumn - _column;
    _blank = Chars.isLineEnd(_peek(_firstNonspace));
  }

  void _advanceOffset(int count, {required bool columns}) {
    var left = count;
    while (left > 0) {
      final unit = _peek(_offset);
      if (unit == 0) break;
      if (unit == Chars.tab) {
        final charsToTab = _tabStop - (_column % _tabStop);
        if (columns) {
          _partiallyConsumedTab = charsToTab > left;
          final advance = switch (charsToTab < left) {
            true => charsToTab,
            false => left,
          };
          _column += advance;
          if (!_partiallyConsumedTab) _offset++;
          left -= advance;
        } else {
          _partiallyConsumedTab = false;
          _column += charsToTab;
          _offset++;
          left--;
        }
        continue;
      }
      _partiallyConsumedTab = false;
      _offset++;
      _column++;
      left--;
    }
  }

  void _advanceToFirstNonspace() {
    _advanceOffset(_firstNonspace - _offset, columns: false);
  }

  /// Matches the line against the open blocks; returns the last that
  /// matched (or none when a closing fence used the line) and whether all
  /// did.
  (int, bool) _checkOpenBlocks() {
    var container = _root;
    var allMatched = false;
    _lineDone = false;
    var matched = true;
    while (true) {
      final last = blocks.lastChild[container];
      if (last == BlockTable.none || !blocks.isOpen(last)) break;
      container = last;
      _findFirstNonspace();
      matched = switch (blocks.kind[container]) {
        BlockKind.blockQuote => _blockQuotePrefix(),
        BlockKind.item => _itemPrefix(container),
        BlockKind.codeBlock => _codeBlockPrefix(container),
        BlockKind.heading => false,
        BlockKind.htmlBlock => _htmlBlockPrefix(container),
        BlockKind.paragraph => !_blank,
        BlockKind.table => _tableRowMatches(),
        BlockKind.footnoteDefinition => _footnotePrefix(),
        _ => true,
      };
      if (!matched) break;
    }
    if (matched) allMatched = true;
    if (!allMatched) container = blocks.parent[container];
    if (_lineDone) return (BlockTable.none, allMatched);
    return (container, allMatched);
  }

  bool _blockQuotePrefix() {
    if (_indent > 3 || _peek(_firstNonspace) != Chars.greaterThan) return false;
    _advanceOffset(_indent + 1, columns: true);
    if (Chars.isSpaceOrTab(_peek(_offset))) _advanceOffset(1, columns: true);
    return true;
  }

  bool _itemPrefix(int item) {
    final reach = blocks.data2[item] + blocks.data3[item];
    if (_indent >= reach) {
      _advanceOffset(reach, columns: true);
      return true;
    }
    if (_blank && blocks.firstChild[item] != BlockTable.none) {
      _advanceToFirstNonspace();
      return true;
    }
    return false;
  }

  /// Whether a closing fence used the whole line.
  var _lineDone = false;

  /// Whether the line was a table row, which leaves the table's last line
  /// not blank.
  var _tableRow = false;

  bool _codeBlockPrefix(int block) {
    final fenceChar = blocks.data0[block];
    if (fenceChar == 0) {
      if (_indent >= _codeIndent) {
        _advanceOffset(_codeIndent, columns: true);
        return true;
      }
      if (_blank) {
        _advanceToFirstNonspace();
        return true;
      }
      return false;
    }
    var matched = 0;
    if (_indent <= 3 && _peek(_firstNonspace) == fenceChar) {
      matched = BlockScanners.closingFence(_text, _firstNonspace, _lineEnd);
    }
    if (matched >= blocks.data1[block]) {
      _lineDone = true;
      _advanceOffset(matched, columns: false);
      blocks.end[block] = _lineEnd;
      _current = _finalize(block, consumedLine: true);
      return false;
    }
    var skip = blocks.data2[block];
    while (skip > 0 && Chars.isSpaceOrTab(_peek(_offset))) {
      _advanceOffset(1, columns: true);
      skip--;
    }
    return true;
  }

  bool _htmlBlockPrefix(int block) {
    final type = blocks.data0[block];
    if (type >= 1 && type <= 5) return true;
    return !_blank;
  }

  bool _footnotePrefix() {
    if (_indent >= 4) {
      _advanceOffset(4, columns: true);
      return true;
    }
    return _blank;
  }

  bool _tableRowMatches() {
    if (_blank) return false;
    return BlockScanners.tableRowCells(_text, _firstNonspace, _lineEnd) > 0;
  }

  int _openNewBlocks(int start, {required bool allMatched}) {
    var container = start;
    var containerKind = blocks.kind[container];
    var maybeLazy = blocks.kind[_current] == BlockKind.paragraph;
    var depth = 0;
    while (containerKind != BlockKind.codeBlock &&
        containerKind != BlockKind.htmlBlock) {
      depth++;
      _findFirstNonspace();
      final indented = _indent >= _codeIndent;
      final first = _peek(_firstNonspace);
      if (!indented && first == Chars.greaterThan) {
        final at = _firstNonspace;
        _advanceOffset(_firstNonspace + 1 - _offset, columns: false);
        if (Chars.isSpaceOrTab(_peek(_offset))) {
          _advanceOffset(1, columns: true);
        }
        container = _addChild(container, BlockKind.blockQuote, at);
      } else if (!indented &&
          first == Chars.hash &&
          BlockScanners.atxHeading(_text, _firstNonspace, _lineEnd) > 0) {
        final matched = BlockScanners.atxHeading(
          _text,
          _firstNonspace,
          _lineEnd,
        );
        final at = _firstNonspace;
        var level = 0;
        while (_peek(at + level) == Chars.hash) {
          level++;
        }
        _advanceOffset(_firstNonspace + matched - _offset, columns: false);
        container = _addChild(container, BlockKind.heading, at);
        blocks.data0[container] = level;
      } else if (!indented &&
          (first == Chars.backtick || first == Chars.tilde) &&
          BlockScanners.openingFence(_text, _firstNonspace, _lineEnd) > 0) {
        final matched = BlockScanners.openingFence(
          _text,
          _firstNonspace,
          _lineEnd,
        );
        final at = _firstNonspace;
        container = _addChild(container, BlockKind.codeBlock, at);
        blocks.data0[container] = first;
        blocks.data1[container] = matched;
        blocks.data2[container] = _firstNonspace - _offset;
        _advanceOffset(_firstNonspace + matched - _offset, columns: false);
      } else if (!indented &&
          first == Chars.lessThan &&
          _htmlBlockType(containerKind) > 0) {
        final type = _htmlBlockType(containerKind);
        container = _addChild(container, BlockKind.htmlBlock, _firstNonspace);
        blocks.data0[container] = type;
      } else if (!indented &&
          containerKind == BlockKind.paragraph &&
          BlockScanners.setextUnderline(_text, _firstNonspace, _lineEnd) > 0) {
        final level = BlockScanners.setextUnderline(
          _text,
          _firstNonspace,
          _lineEnd,
        );
        final hasContent = _resolveDefinitions(container);
        if (hasContent) {
          blocks.kind[container] = BlockKind.heading;
          blocks.data0[container] = level;
          blocks.data1[container] = 1;
          _advanceOffset(_lineEnd - _offset, columns: false);
        }
      } else if (!indented &&
          !(containerKind == BlockKind.paragraph && !allMatched) &&
          BlockScanners.thematicBreak(_text, _firstNonspace, _lineEnd) > 0) {
        container = _addChild(
          container,
          BlockKind.thematicBreak,
          _firstNonspace,
        );
        _advanceOffset(_lineEnd - _offset, columns: false);
      } else if (!indented &&
          gfm &&
          first == Chars.openBracket &&
          depth < _maxListDepth &&
          BlockScanners.footnoteDefinition(_text, _firstNonspace, _lineEnd) >
              0) {
        final matched = BlockScanners.footnoteDefinition(
          _text,
          _firstNonspace,
          _lineEnd,
        );
        var labelEnd = _firstNonspace + matched - 1;
        while (_text.codeUnitAt(labelEnd) != Chars.closeBracket) {
          labelEnd--;
        }
        final at = _firstNonspace;
        _advanceOffset(_firstNonspace + matched - _offset, columns: false);
        container = _addChild(container, BlockKind.footnoteDefinition, at);
        blocks.data0[container] = at + 2;
        blocks.data1[container] = labelEnd;
      } else if ((!indented || containerKind == BlockKind.list) &&
          _indent < 4 &&
          depth < _maxListDepth &&
          _listMarker(container) > 0) {
        container = _openItem(container);
      } else if (indented && !maybeLazy && !_blank) {
        _advanceOffset(_codeIndent, columns: true);
        container = _addChild(container, BlockKind.codeBlock, _offset);
      } else {
        final opened = _tryExtensions(container, indented: indented);
        if (opened == BlockTable.none) break;
        container = opened;
        if (blocks.kind[container] == BlockKind.item) break;
      }
      containerKind = blocks.kind[container];
      if (BlockKind.acceptsLines(containerKind)) break;
      maybeLazy = false;
    }
    return container;
  }

  /// The table and task list item extensions, for a line no core block
  /// starts. Returns the container, or none when nothing opened.
  int _tryExtensions(int container, {required bool indented}) {
    if (!gfm || indented) return BlockTable.none;
    final kind = blocks.kind[container];
    if (kind == BlockKind.paragraph) return _tryTableHeader(container);
    if (kind == BlockKind.table) return _tryTableRow(container);
    if (kind == BlockKind.item) return _tryTask(container);
    return BlockTable.none;
  }

  int _tryTask(int item) {
    if (blocks.data4[item] != 0) return BlockTable.none;
    final matched = BlockScanners.taskMarker(_text, _lineStart, _lineEnd);
    if (matched == 0) return BlockTable.none;
    final line = _text.substring(_lineStart, _lineEnd);
    final checked = line.contains('[x]') || line.contains('[X]');
    blocks.data4[item] = switch (checked) {
      true => 2,
      false => 1,
    };
    _advanceOffset(3, columns: false);
    return item;
  }

  int _tryTableHeader(int paragraph) {
    if (blocks.data4[paragraph] != 0) return BlockTable.none;
    final delimiterCells = BlockScanners.tableDelimiterRow(
      _text,
      _firstNonspace,
      _lineEnd,
    );
    if (delimiterCells == 0) return BlockTable.none;
    final count = blocks.lineCount[paragraph];
    final lastLine = blocks.firstLine[paragraph] + count - 1;
    final headerCells = BlockScanners.tableRowCells(
      _text,
      blocks.lineContentStart[lastLine],
      blocks.lineContentEnd[lastLine],
    );
    if (headerCells != delimiterCells) {
      // A paragraph is tried as a table header once, as cmark-gfm marks it.
      blocks.data4[paragraph] = 1;
      return BlockTable.none;
    }
    if (count > 1) _splitParagraphBeforeTable(paragraph);
    final table = paragraph;
    final headerLine = blocks.firstLine[table] + blocks.lineCount[table] - 1;
    blocks.kind[table] = BlockKind.table;
    blocks.data0[table] = headerCells;
    blocks.start[table] = blocks.lineContentStart[headerLine];
    blocks.firstLine[table] = headerLine;
    blocks.lineCount[table] = 1;
    blocks.addLine(table, _firstNonspace, _lineEnd, 0);
    _advanceOffset(_lineEnd - _offset, columns: false);
    return table;
  }

  /// Keeps the lines of [paragraph] before its last as a paragraph of their
  /// own, before it, as cmark-gfm does when the last line becomes the
  /// header of a table.
  void _splitParagraphBeforeTable(int paragraph) {
    final count = blocks.lineCount[paragraph];
    final firstLine = blocks.firstLine[paragraph];
    final parent = blocks.parent[paragraph];
    final before = blocks.add(
      BlockKind.paragraph,
      parent,
      at: blocks.start[paragraph],
      lineAt: blocks.lineStart[paragraph],
      line: blocks.startLine[paragraph],
    );
    blocks.unlink(before);
    _linkBefore(before, paragraph);
    blocks.firstLine[before] = firstLine;
    blocks.lineCount[before] = count - 1;
    blocks.setFlag(before, BlockTable.open, on: false);
    blocks.end[before] = blocks.lineContentEnd[firstLine + count - 2];
    blocks.firstLine[paragraph] = firstLine + count - 1;
    blocks.lineCount[paragraph] = 1;
    blocks.startLine[paragraph] = blocks.startLine[paragraph] + count - 1;
  }

  void _linkBefore(int block, int reference) {
    final parent = blocks.parent[reference];
    final previous = blocks.previous[reference];
    blocks.parent[block] = parent;
    blocks.previous[block] = previous;
    blocks.next[block] = reference;
    blocks.previous[reference] = block;
    switch (previous == BlockTable.none) {
      case true:
        blocks.firstChild[parent] = block;
      case false:
        blocks.next[previous] = block;
    }
  }

  int _tryTableRow(int table) {
    if (_blank) return BlockTable.none;
    blocks.addLine(table, _firstNonspace, _lineEnd, 0);
    blocks.end[table] = _lineEnd;
    _tableRow = true;
    _advanceOffset(_lineEnd - _offset, columns: false);
    return table;
  }

  /// The type of the HTML block the line starts, or `0`. Type 7 may start
  /// where a paragraph goes on lazily, as cmark-gfm lets it.
  int _htmlBlockType(int containerKind) {
    final type = BlockScanners.htmlBlockStart(_text, _firstNonspace, _lineEnd);
    if (type > 0) return type;
    final allowsSeventh =
        containerKind != BlockKind.paragraph &&
        BlockScanners.htmlBlockStart7(_text, _firstNonspace, _lineEnd);
    return switch (allowsSeventh) {
      true => 7,
      false => 0,
    };
  }

  // The list marker found by [_listMarker], for [_openItem].
  var _markerLength = 0;
  var _markerChar = 0;
  var _markerStart = 0;

  /// The length of the list item marker at the first nonspace, or `0`.
  int _listMarker(int container) {
    final interruptsParagraph = blocks.kind[container] == BlockKind.paragraph;
    final at = _firstNonspace;
    final unit = _peek(at);
    var cursor = at;
    var start = 0;
    var markerChar = 0;
    if (unit == Chars.star || unit == Chars.dash || unit == Chars.plus) {
      cursor++;
      markerChar = unit;
    } else if (Chars.isDigit(unit)) {
      var digits = 0;
      while (digits < 9 && Chars.isDigit(_peek(cursor))) {
        start = start * 10 + _peek(cursor) - 0x30;
        cursor++;
        digits++;
      }
      final delimiter = _peek(cursor);
      if (delimiter != Chars.dot && delimiter != Chars.closeParen) return 0;
      if (interruptsParagraph && start != 1) return 0;
      cursor++;
      markerChar = delimiter | 0x100;
    } else {
      return 0;
    }
    final after = _peek(cursor);
    if (!Chars.isSpaceOrTab(after) && !Chars.isLineEnd(after)) return 0;
    if (interruptsParagraph) {
      var probe = cursor;
      while (Chars.isSpaceOrTab(_peek(probe))) {
        probe++;
      }
      if (Chars.isLineEnd(_peek(probe))) return 0;
    }
    _markerLength = cursor - at;
    _markerChar = markerChar;
    _markerStart = start;
    return _markerLength;
  }

  int _openItem(int start) {
    var container = start;
    final matched = _markerLength;
    final markerAt = _firstNonspace;
    _advanceOffset(_firstNonspace + matched - _offset, columns: false);
    final savedTab = _partiallyConsumedTab;
    final savedOffset = _offset;
    final savedColumn = _column;
    while (_column - savedColumn <= 5 && Chars.isSpaceOrTab(_peek(_offset))) {
      _advanceOffset(1, columns: true);
    }
    final spaces = _column - savedColumn;
    var padding = matched + spaces;
    if (spaces >= 5 || spaces < 1 || Chars.isLineEnd(_peek(_offset))) {
      padding = matched + 1;
      _offset = savedOffset;
      _column = savedColumn;
      _partiallyConsumedTab = savedTab;
      if (spaces > 0) _advanceOffset(1, columns: true);
    }
    final markerOffset = _indent;
    final sameList =
        blocks.kind[container] == BlockKind.list &&
        blocks.data0[container] == _markerChar;
    if (!sameList) {
      container = _addChild(container, BlockKind.list, markerAt);
      blocks.data0[container] = _markerChar;
      blocks.data1[container] = _markerStart;
    }
    container = _addChild(container, BlockKind.item, markerAt);
    blocks.data0[container] = _markerChar;
    blocks.data1[container] = _markerStart;
    blocks.data2[container] = markerOffset;
    blocks.data3[container] = padding;
    return container;
  }

  int _addChild(int start, int kind, int at) {
    var parent = start;
    while (!_canContain(blocks.kind[parent], kind)) {
      parent = _finalize(parent);
    }
    return blocks.add(
      kind,
      parent,
      at: at,
      lineAt: _lineStart,
      line: _lineNumber,
    );
  }

  static bool _canContain(int parent, int child) {
    if (parent == BlockKind.list) return child == BlockKind.item;
    if (!BlockKind.isContainer(parent)) return false;
    return child != BlockKind.item;
  }

  void _addText(int start, int lastMatched) {
    var container = start;
    _findFirstNonspace();
    if (_blank) {
      final last = blocks.lastChild[container];
      if (last != BlockTable.none) {
        blocks.setFlag(last, BlockTable.lastLineBlank, on: true);
      }
    }
    final kind = blocks.kind[container];
    final lastLineBlank =
        _blank &&
        !_tableRow &&
        kind != BlockKind.blockQuote &&
        kind != BlockKind.heading &&
        kind != BlockKind.thematicBreak &&
        !(kind == BlockKind.codeBlock && blocks.data0[container] != 0) &&
        !(kind == BlockKind.item &&
            blocks.firstChild[container] == BlockTable.none &&
            blocks.startLine[container] == _lineNumber);
    blocks.setFlag(container, BlockTable.lastLineBlank, on: lastLineBlank);
    var above = blocks.parent[container];
    while (above != BlockTable.none) {
      blocks.setFlag(above, BlockTable.lastLineBlank, on: false);
      above = blocks.parent[above];
    }
    final isLazy =
        _current != lastMatched &&
        container == lastMatched &&
        !_blank &&
        blocks.kind[_current] == BlockKind.paragraph;
    if (isLazy) {
      _addLine(_current);
      return;
    }
    while (_current != lastMatched) {
      _current = _finalize(_current);
    }
    switch (blocks.kind[container]) {
      case BlockKind.codeBlock:
        _addLine(container);
      case BlockKind.htmlBlock:
        _addLine(container);
        final type = blocks.data0[container];
        final ends =
            type >= 1 &&
            type <= 5 &&
            BlockScanners.htmlBlockEnd(type, _text, _firstNonspace, _lineEnd);
        if (ends) {
          blocks.end[container] = _lineEnd;
          container = _finalize(container, consumedLine: true);
        }
      case BlockKind.table:
        break;
      case final kind when _blank:
        if (kind == BlockKind.heading) blocks.end[container] = _lineEnd;
      case final kind when BlockKind.acceptsLines(kind):
        _advanceToFirstNonspace();
        _addHeadingOrLine(container);
      default:
        container = _addChild(container, BlockKind.paragraph, _firstNonspace);
        _advanceToFirstNonspace();
        _addLine(container);
    }
    _current = container;
  }

  void _addHeadingOrLine(int container) {
    final isAtx =
        blocks.kind[container] == BlockKind.heading &&
        blocks.data1[container] == 0;
    if (!isAtx) {
      _addLine(container);
      return;
    }
    final contentEnd = BlockScanners.atxContentEnd(
      _text,
      _lineStart,
      _offset,
      _lineEnd,
    );
    blocks.addLine(container, _offset, contentEnd, 0);
    blocks.end[container] = _lineEnd;
  }

  void _addLine(int block) {
    var spaces = 0;
    if (_partiallyConsumedTab) {
      _offset++;
      spaces = _tabStop - (_column % _tabStop);
    }
    final from = switch (_offset < _lineEnd) {
      true => _offset,
      false => _lineEnd,
    };
    blocks.addLine(block, from, _lineEnd, spaces);
  }

  /// Closes [block] and returns its parent. The block ends with the line
  /// being read when [consumedLine], else with the last line before it
  /// that held anything.
  int _finalize(int block, {bool consumedLine = false}) {
    final parent = blocks.parent[block];
    blocks.setFlag(block, BlockTable.open, on: false);
    final end = switch (consumedLine) {
      true => _lineEnd,
      false => _lastContentEnd,
    };
    if (end > blocks.end[block]) blocks.end[block] = end;
    switch (blocks.kind[block]) {
      case BlockKind.paragraph:
        if (!_resolveDefinitions(block)) blocks.unlink(block);
      case BlockKind.codeBlock:
        _finalizeCode(block);
      case BlockKind.list:
        _finalizeList(block);
    }
    return parent;
  }

  /// Reads the link reference definitions at the start of [paragraph] and
  /// drops their lines; returns whether text is left.
  bool _resolveDefinitions(int paragraph) {
    final count = blocks.lineCount[paragraph];
    if (count == 0) return false;
    final firstLine = blocks.firstLine[paragraph];
    if (_text.codeUnitAt(blocks.lineContentStart[firstLine]) !=
        Chars.openBracket) {
      return true;
    }
    final subject = _subject..readLines(_text, blocks, firstLine, count);
    var position = subject.start;
    while (position < subject.end &&
        subject.text.codeUnitAt(position) == Chars.openBracket) {
      final next = DefinitionParser.parse(subject, position, definitions);
      if (next < 0) break;
      position = next;
    }
    if (position == subject.start) return true;
    if (position >= subject.end) {
      blocks.lineCount[paragraph] = 0;
      return false;
    }
    // Definitions end with their line, so the text goes on at a line start.
    final sourceAt = subject.toSource(position);
    var line = firstLine;
    while (line < firstLine + count - 1 &&
        blocks.lineContentStart[line + 1] <= sourceAt) {
      line++;
    }
    blocks.firstLine[paragraph] = line;
    blocks.lineCount[paragraph] = firstLine + count - line;
    blocks.start[paragraph] = blocks.lineContentStart[line];
    return true;
  }

  void _finalizeCode(int block) {
    final fenced = blocks.data0[block] != 0;
    final count = blocks.lineCount[block];
    if (!fenced) {
      var kept = count;
      final first = blocks.firstLine[block];
      while (kept > 0 &&
          _isBlankLine(
            blocks.lineContentStart[first + kept - 1],
            blocks.lineContentEnd[first + kept - 1],
          )) {
        kept--;
      }
      blocks.lineCount[block] = kept;
      return;
    }
    if (count == 0) return;
    final first = blocks.firstLine[block];
    var infoStart = blocks.lineContentStart[first];
    var infoEnd = blocks.lineContentEnd[first];
    while (infoStart < infoEnd &&
        Chars.isAsciiSpace(_text.codeUnitAt(infoStart))) {
      infoStart++;
    }
    while (infoEnd > infoStart &&
        Chars.isAsciiSpace(_text.codeUnitAt(infoEnd - 1))) {
      infoEnd--;
    }
    blocks.data3[block] = infoStart;
    blocks.data4[block] = infoEnd;
    blocks.firstLine[block] = first + 1;
    blocks.lineCount[block] = count - 1;
  }

  void _finalizeList(int list) {
    var tight = true;
    var item = blocks.firstChild[list];
    while (item != BlockTable.none && tight) {
      final hasNext = blocks.next[item] != BlockTable.none;
      if (blocks.hasFlag(item, BlockTable.lastLineBlank) && hasNext) {
        tight = false;
        break;
      }
      var sub = blocks.firstChild[item];
      while (sub != BlockTable.none) {
        final subHasNext = blocks.next[sub] != BlockTable.none;
        if ((hasNext || subHasNext) && _endsWithBlankLine(sub)) {
          tight = false;
          break;
        }
        sub = blocks.next[sub];
      }
      item = blocks.next[item];
    }
    blocks.setFlag(list, BlockTable.tight, on: tight);
  }

  bool _endsWithBlankLine(int block) {
    if (blocks.hasFlag(block, BlockTable.lastLineChecked)) {
      return blocks.hasFlag(block, BlockTable.lastLineBlank);
    }
    final kind = blocks.kind[block];
    final last = blocks.lastChild[block];
    blocks.setFlag(block, BlockTable.lastLineChecked, on: true);
    if ((kind == BlockKind.list || kind == BlockKind.item) &&
        last != BlockTable.none) {
      return _endsWithBlankLine(last);
    }
    return blocks.hasFlag(block, BlockTable.lastLineBlank);
  }
}
