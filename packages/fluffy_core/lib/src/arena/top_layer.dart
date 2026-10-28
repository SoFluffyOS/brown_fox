/// Why an element is in the top layer, which decides how it answers
/// `:modal`, `:popover-open` and `:fullscreen` and what it shuts out.
abstract final class TopLayerKind {
  static const int none = 0;

  /// A dialog opened with `showModal()`: the rest of the page is inert.
  static const int modal = 1;

  /// A popover that is showing.
  static const int popover = 2;
}

/// The elements drawn above the rest of the page, in the order they were
/// added: the last one is on top. Empty for a page that uses none, so the
/// style, layout and paint passes ask [isEmpty] first and pay nothing.
final class TopLayer {
  final List<int> _nodes = [];
  final List<int> _kinds = [];
  final List<int> _invokers = [];

  /// Raised on every change, for readers that keep what they worked out.
  int version = 0;

  bool get isEmpty => _nodes.isEmpty;
  bool get isNotEmpty => _nodes.isNotEmpty;
  int get length => _nodes.length;

  int nodeAt(int index) => _nodes[index];
  int kindAt(int index) => _kinds[index];

  /// Where [node] stands, or `-1`: the later, the higher.
  int indexOf(int node) => _nodes.indexOf(node);

  /// The [TopLayerKind] of [node], or [TopLayerKind.none].
  int kindOf(int node) {
    final index = _nodes.indexOf(node);
    if (index < 0) return TopLayerKind.none;
    return _kinds[index];
  }

  bool contains(int node) => _nodes.contains(node);

  /// The element that opened [node], which a popover is placed against when
  /// it has no anchor of its own; `-1` when none did.
  int invokerOf(int node) {
    final index = _nodes.indexOf(node);
    if (index < 0) return -1;
    return _invokers[index];
  }

  /// Puts [node] on top; one already in the layer moves to the top.
  void add(int node, int kind, {int invoker = -1}) {
    remove(node);
    _nodes.add(node);
    _kinds.add(kind);
    _invokers.add(invoker);
    version++;
  }

  /// Takes [node] out; returns whether it was in.
  bool remove(int node) {
    final index = _nodes.indexOf(node);
    if (index < 0) return false;
    _nodes.removeAt(index);
    _kinds.removeAt(index);
    _invokers.removeAt(index);
    version++;
    return true;
  }

  /// The topmost modal dialog, or `-1` when none is open.
  int get topModal {
    for (var index = _nodes.length - 1; index >= 0; index--) {
      if (_kinds[index] == TopLayerKind.modal) return _nodes[index];
    }
    return -1;
  }

  /// Takes out every element [leaves] says has left the document, and
  /// returns them.
  List<int> removeWhere(bool Function(int node) leaves) {
    final gone = <int>[];
    for (var index = _nodes.length - 1; index >= 0; index--) {
      if (!leaves(_nodes[index])) continue;
      gone.add(_nodes[index]);
      _nodes.removeAt(index);
      _kinds.removeAt(index);
      _invokers.removeAt(index);
    }
    if (gone.isNotEmpty) version++;
    return gone;
  }

  void clear() {
    if (_nodes.isEmpty) return;
    _nodes.clear();
    _kinds.clear();
    _invokers.clear();
    version++;
  }
}
