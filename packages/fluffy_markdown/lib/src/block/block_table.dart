import 'dart:typed_data';

/// The kinds of block a Markdown document is made of.
abstract final class BlockKind {
  static const int document = 0;
  static const int blockQuote = 1;
  static const int list = 2;
  static const int item = 3;
  static const int paragraph = 4;
  static const int heading = 5;
  static const int thematicBreak = 6;
  static const int codeBlock = 7;
  static const int htmlBlock = 8;
  static const int table = 9;
  static const int footnoteDefinition = 10;

  /// Whether lines go into a block of [kind] as its text.
  static bool acceptsLines(int kind) =>
      kind == paragraph ||
      kind == heading ||
      kind == codeBlock ||
      kind == htmlBlock ||
      kind == table;

  /// Whether a block of [kind] holds other blocks.
  static bool isContainer(int kind) =>
      kind == document ||
      kind == blockQuote ||
      kind == list ||
      kind == item ||
      kind == footnoteDefinition;
}

/// The blocks of a Markdown document as parallel typed lanes, one slot per
/// block, in the order they started: a block's descendants follow it, so
/// the blocks of a document's tail are the last slots. The lines of a leaf
/// block's text are a run in the line lanes.
final class BlockTable {
  BlockTable([int capacity = 64]) {
    _allocate(capacity);
  }

  static const int none = -1;

  var _length = 0;
  var _capacity = 0;

  int get length => _length;

  late Int32List kind;
  late Int32List parent;
  late Int32List firstChild;
  late Int32List lastChild;
  late Int32List next;
  late Int32List previous;

  /// Where the block starts in the source, and where its first line starts.
  late Int32List start;
  late Int32List lineStart;

  /// Where the block's last line ends in the source.
  late Int32List end;

  /// The line the block starts on.
  late Int32List startLine;

  /// Whether the block is open, its last line was blank, and that answer
  /// is settled for the tight list check, as bits.
  late Uint8List flags;

  /// The block's text lines: the first in the line lanes and how many.
  late Int32List firstLine;
  late Int32List lineCount;

  /// Kind-specific values: a heading's level and whether it is setext; a
  /// code block's fence character, fence length, fence indent and info
  /// string range; a list's or item's marker character, start number,
  /// marker offset, padding and task state; an HTML block's type; a
  /// footnote label's range; a table's column count.
  late Int32List data0;
  late Int32List data1;
  late Int32List data2;
  late Int32List data3;
  late Int32List data4;

  static const int open = 1;
  static const int lastLineBlank = 2;
  static const int lastLineChecked = 4;
  static const int tight = 8;

  var _lineLength = 0;
  var _lineCapacity = 0;

  int get lineLength => _lineLength;

  /// Where each text line's content starts in the source, where it ends
  /// (before its line ending) and how many spaces of a tab its start stands
  /// for, which the source does not hold as spaces.
  late Int32List lineContentStart;
  late Int32List lineContentEnd;
  late Int32List lineSpaces;

  void _allocate(int capacity) {
    _capacity = capacity;
    kind = Int32List(capacity);
    parent = Int32List(capacity);
    firstChild = Int32List(capacity);
    lastChild = Int32List(capacity);
    next = Int32List(capacity);
    previous = Int32List(capacity);
    start = Int32List(capacity);
    lineStart = Int32List(capacity);
    end = Int32List(capacity);
    startLine = Int32List(capacity);
    flags = Uint8List(capacity);
    firstLine = Int32List(capacity);
    lineCount = Int32List(capacity);
    data0 = Int32List(capacity);
    data1 = Int32List(capacity);
    data2 = Int32List(capacity);
    data3 = Int32List(capacity);
    data4 = Int32List(capacity);
    _lineCapacity = capacity * 2;
    lineContentStart = Int32List(_lineCapacity);
    lineContentEnd = Int32List(_lineCapacity);
    lineSpaces = Int32List(_lineCapacity);
  }

  static Int32List _grown(Int32List lane, int length, int capacity) =>
      Int32List(capacity)..setRange(0, length, lane);

  void _grow() {
    final capacity = _capacity * 2;
    kind = _grown(kind, _length, capacity);
    parent = _grown(parent, _length, capacity);
    firstChild = _grown(firstChild, _length, capacity);
    lastChild = _grown(lastChild, _length, capacity);
    next = _grown(next, _length, capacity);
    previous = _grown(previous, _length, capacity);
    start = _grown(start, _length, capacity);
    lineStart = _grown(lineStart, _length, capacity);
    end = _grown(end, _length, capacity);
    startLine = _grown(startLine, _length, capacity);
    flags = Uint8List(capacity)..setRange(0, _length, flags);
    firstLine = _grown(firstLine, _length, capacity);
    lineCount = _grown(lineCount, _length, capacity);
    data0 = _grown(data0, _length, capacity);
    data1 = _grown(data1, _length, capacity);
    data2 = _grown(data2, _length, capacity);
    data3 = _grown(data3, _length, capacity);
    data4 = _grown(data4, _length, capacity);
    _capacity = capacity;
  }

  /// Adds an open block of [blockKind] as the last child of [parentBlock]
  /// (or as the root when it is [none]) and returns it.
  int add(
    int blockKind,
    int parentBlock, {
    required int at,
    required int lineAt,
    required int line,
  }) {
    if (_length == _capacity) _grow();
    final block = _length++;
    kind[block] = blockKind;
    parent[block] = parentBlock;
    firstChild[block] = none;
    lastChild[block] = none;
    next[block] = none;
    start[block] = at;
    lineStart[block] = lineAt;
    end[block] = at;
    startLine[block] = line;
    flags[block] = open;
    firstLine[block] = _lineLength;
    lineCount[block] = 0;
    data0[block] = 0;
    data1[block] = 0;
    data2[block] = 0;
    data3[block] = 0;
    data4[block] = 0;
    if (parentBlock == none) {
      previous[block] = none;
      return block;
    }
    final last = lastChild[parentBlock];
    previous[block] = last;
    switch (last == none) {
      case true:
        firstChild[parentBlock] = block;
      case false:
        next[last] = block;
    }
    lastChild[parentBlock] = block;
    return block;
  }

  /// Unlinks [block] from its parent; its slot stays.
  void unlink(int block) {
    final parentBlock = parent[block];
    final before = previous[block];
    final after = next[block];
    switch (before == none) {
      case true:
        if (parentBlock != none) firstChild[parentBlock] = after;
      case false:
        next[before] = after;
    }
    switch (after == none) {
      case true:
        if (parentBlock != none) lastChild[parentBlock] = before;
      case false:
        previous[after] = before;
    }
    next[block] = none;
    previous[block] = none;
  }

  /// Adds a text line to [block], the open leaf the parser fills.
  void addLine(int block, int contentStart, int contentEnd, int spaces) {
    if (_lineLength == _lineCapacity) {
      final capacity = _lineCapacity * 2;
      lineContentStart = _grown(lineContentStart, _lineLength, capacity);
      lineContentEnd = _grown(lineContentEnd, _lineLength, capacity);
      lineSpaces = _grown(lineSpaces, _lineLength, capacity);
      _lineCapacity = capacity;
    }
    if (lineCount[block] == 0) firstLine[block] = _lineLength;
    final line = _lineLength++;
    lineContentStart[line] = contentStart;
    lineContentEnd[line] = contentEnd;
    lineSpaces[line] = spaces;
    lineCount[block]++;
  }

  bool isOpen(int block) => flags[block] & open != 0;

  void setFlag(int block, int flag, {required bool on}) {
    switch (on) {
      case true:
        flags[block] |= flag;
      case false:
        flags[block] &= ~flag;
    }
  }

  bool hasFlag(int block, int flag) => flags[block] & flag != 0;

  /// Drops the blocks from [first] on and the lines from [firstLineKept]
  /// on, for a parse that goes on from where the first of them started.
  void truncate(int first, int lineKeep) {
    _length = first;
    _lineLength = lineKeep;
  }

  /// Forgets every block.
  void clear() {
    _length = 0;
    _lineLength = 0;
  }
}
