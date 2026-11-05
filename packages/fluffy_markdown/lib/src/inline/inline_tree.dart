import 'dart:typed_data';

/// The kinds of inline a leaf block's text is made of.
abstract final class InlineKind {
  static const int root = 0;
  static const int text = 1;
  static const int softBreak = 2;
  static const int hardBreak = 3;
  static const int code = 4;
  static const int html = 5;
  static const int emphasis = 6;
  static const int strong = 7;
  static const int strikethrough = 8;
  static const int link = 9;
  static const int image = 10;
  static const int footnoteReference = 11;

  /// A host's mark, `MarkdownMarker`.
  static const int marker = 12;
}

/// Where a link or image points, kept beside the inline tree.
final class InlineTarget {
  InlineTarget({
    required this.url,
    required this.title,
    this.urlStart = -1,
    this.urlEnd = -1,
    this.titleStart = -1,
    this.titleEnd = -1,
  });

  /// The `href` or `src` as it is written out.
  final String url;
  final String? title;

  /// Source ranges of the destination and title when the text there reads
  /// as they do, else `-1`.
  final int urlStart;
  final int urlEnd;
  final int titleStart;
  final int titleEnd;
}

/// The inlines of one leaf block as parallel lanes, reused from block to
/// block: the tree the inline parser builds before it is written into the
/// arena, since emphasis is only settled once the whole text is read.
final class InlineTree {
  InlineTree() {
    _allocate(64);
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

  /// The node's range in the subject's text.
  late Int32List start;
  late Int32List end;

  /// An index into [literals] for text that is not the subject's own, such
  /// as a decoded entity, or into [targets] for a link or image, or `-1`.
  late Int32List extra;

  final List<String> literals = [];
  final List<InlineTarget> targets = [];

  void _allocate(int capacity) {
    _capacity = capacity;
    kind = Int32List(capacity);
    parent = Int32List(capacity);
    firstChild = Int32List(capacity);
    lastChild = Int32List(capacity);
    next = Int32List(capacity);
    previous = Int32List(capacity);
    start = Int32List(capacity);
    end = Int32List(capacity);
    extra = Int32List(capacity);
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
    end = _grown(end, _length, capacity);
    extra = _grown(extra, _length, capacity);
    _capacity = capacity;
  }

  /// Empties the tree and adds its root.
  int reset() {
    _length = 0;
    literals.clear();
    targets.clear();
    return make(InlineKind.root, 0, 0);
  }

  /// A new node, in no tree yet.
  int make(int nodeKind, int from, int to, [int extraIndex = none]) {
    if (_length == _capacity) _grow();
    final node = _length++;
    kind[node] = nodeKind;
    parent[node] = none;
    firstChild[node] = none;
    lastChild[node] = none;
    next[node] = none;
    previous[node] = none;
    start[node] = from;
    end[node] = to;
    extra[node] = extraIndex;
    return node;
  }

  /// A text node whose text is [literal], from `[from, to)`.
  int makeLiteral(String literal, int from, int to) {
    literals.add(literal);
    return make(InlineKind.text, from, to, literals.length - 1);
  }

  /// The literal of [node], or `null` when its text is the subject's own.
  String? literalOf(int node) {
    final index = extra[node];
    if (index < 0 || kind[node] != InlineKind.text) return null;
    return literals[index];
  }

  void append(int parentNode, int child) {
    parent[child] = parentNode;
    next[child] = none;
    final last = lastChild[parentNode];
    previous[child] = last;
    switch (last == none) {
      case true:
        firstChild[parentNode] = child;
      case false:
        next[last] = child;
    }
    lastChild[parentNode] = child;
  }

  void insertAfter(int reference, int node) {
    final parentNode = parent[reference];
    final after = next[reference];
    parent[node] = parentNode;
    previous[node] = reference;
    next[node] = after;
    next[reference] = node;
    switch (after == none) {
      case true:
        if (parentNode != none) lastChild[parentNode] = node;
      case false:
        previous[after] = node;
    }
  }

  void insertBefore(int reference, int node) {
    final parentNode = parent[reference];
    final before = previous[reference];
    parent[node] = parentNode;
    next[node] = reference;
    previous[node] = before;
    previous[reference] = node;
    switch (before == none) {
      case true:
        if (parentNode != none) firstChild[parentNode] = node;
      case false:
        next[before] = node;
    }
  }

  void unlink(int node) {
    final parentNode = parent[node];
    final before = previous[node];
    final after = next[node];
    switch (before == none) {
      case true:
        if (parentNode != none) firstChild[parentNode] = after;
      case false:
        next[before] = after;
    }
    switch (after == none) {
      case true:
        if (parentNode != none) lastChild[parentNode] = before;
      case false:
        previous[after] = before;
    }
    parent[node] = none;
    next[node] = none;
    previous[node] = none;
  }

  /// Moves the siblings after [from] up to [until] (exclusive, or to the
  /// end when [none]) into [container].
  void adopt(int container, int from, int until) {
    var cursor = next[from];
    while (cursor != none && cursor != until) {
      final following = next[cursor];
      unlink(cursor);
      append(container, cursor);
      cursor = following;
    }
  }
}
