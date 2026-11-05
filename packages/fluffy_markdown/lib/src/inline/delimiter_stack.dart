import 'dart:typed_data';

/// The emphasis delimiter runs and link brackets met while parsing one
/// leaf block's inlines, as parallel lanes reused from block to block.
final class DelimiterStack {
  static const int none = -1;

  // Delimiter runs: `*`, `_` or `~` text nodes that may open or close.
  var _delimiterCapacity = 16;
  var character = Int32List(16);
  var node = Int32List(16);
  var position = Int32List(16);
  var length = Int32List(16);
  var canOpen = Uint8List(16);
  var canClose = Uint8List(16);
  var previous = Int32List(16);
  var next = Int32List(16);
  var _delimiterCount = 0;

  /// The newest delimiter run on the stack.
  var last = none;

  // Brackets: `[` and `![` text nodes that may start link text.
  var _bracketCapacity = 16;
  var bracketNode = Int32List(16);
  var bracketPosition = Int32List(16);
  var bracketImage = Uint8List(16);
  var bracketActive = Uint8List(16);
  var bracketAfter = Uint8List(16);
  var bracketPrevious = Int32List(16);

  /// The delimiter run that was newest when the bracket was pushed.
  var bracketDelimiter = Int32List(16);
  var _bracketCount = 0;

  /// The newest bracket on the stack.
  var lastBracket = none;

  void clear() {
    _delimiterCount = 0;
    last = none;
    _bracketCount = 0;
    lastBracket = none;
  }

  int push(
    int char,
    int textNode,
    int at,
    int runLength,
    bool opens,
    bool closes,
  ) {
    if (_delimiterCount == _delimiterCapacity) _growDelimiters();
    final delimiter = _delimiterCount++;
    character[delimiter] = char;
    node[delimiter] = textNode;
    position[delimiter] = at;
    length[delimiter] = runLength;
    canOpen[delimiter] = switch (opens) {
      true => 1,
      false => 0,
    };
    canClose[delimiter] = switch (closes) {
      true => 1,
      false => 0,
    };
    previous[delimiter] = last;
    next[delimiter] = none;
    if (last != none) next[last] = delimiter;
    last = delimiter;
    return delimiter;
  }

  void remove(int delimiter) {
    final before = previous[delimiter];
    final after = next[delimiter];
    switch (after == none) {
      case true:
        last = before;
      case false:
        previous[after] = before;
    }
    if (before != none) next[before] = after;
  }

  int pushBracket(int textNode, int at, {required bool image}) {
    if (_bracketCount == _bracketCapacity) _growBrackets();
    final bracket = _bracketCount++;
    if (lastBracket != none) bracketAfter[lastBracket] = 1;
    bracketNode[bracket] = textNode;
    bracketPosition[bracket] = at;
    bracketImage[bracket] = switch (image) {
      true => 1,
      false => 0,
    };
    bracketActive[bracket] = 1;
    bracketAfter[bracket] = 0;
    bracketPrevious[bracket] = lastBracket;
    bracketDelimiter[bracket] = last;
    lastBracket = bracket;
    return bracket;
  }

  void popBracket() {
    if (lastBracket == none) return;
    lastBracket = bracketPrevious[lastBracket];
  }

  /// Makes the `[` brackets below the newest unable to start a link, as
  /// links may not hold links.
  void deactivateLinkBrackets() {
    var bracket = lastBracket;
    while (bracket != none) {
      if (bracketImage[bracket] == 0) bracketActive[bracket] = 0;
      bracket = bracketPrevious[bracket];
    }
  }

  void _growDelimiters() {
    final capacity = _delimiterCapacity * 2;
    character = _grown(character, capacity);
    node = _grown(node, capacity);
    position = _grown(position, capacity);
    length = _grown(length, capacity);
    canOpen = Uint8List(capacity)..setRange(0, _delimiterCount, canOpen);
    canClose = Uint8List(capacity)..setRange(0, _delimiterCount, canClose);
    previous = _grown(previous, capacity);
    next = _grown(next, capacity);
    _delimiterCapacity = capacity;
  }

  void _growBrackets() {
    final capacity = _bracketCapacity * 2;
    bracketNode = _grown(bracketNode, capacity);
    bracketPosition = _grown(bracketPosition, capacity);
    bracketImage = Uint8List(capacity)
      ..setRange(0, _bracketCount, bracketImage);
    bracketActive = Uint8List(capacity)
      ..setRange(0, _bracketCount, bracketActive);
    bracketAfter = Uint8List(capacity)
      ..setRange(0, _bracketCount, bracketAfter);
    bracketPrevious = _grown(bracketPrevious, capacity);
    bracketDelimiter = _grown(bracketDelimiter, capacity);
    _bracketCapacity = capacity;
  }

  static Int32List _grown(Int32List lane, int capacity) =>
      Int32List(capacity)..setRange(0, lane.length, lane);
}
