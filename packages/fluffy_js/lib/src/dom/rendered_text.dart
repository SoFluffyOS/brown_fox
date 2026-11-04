import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';

/// The text of a subtree as it is rendered, as `innerText` and a
/// selection's `toString()` read it: a block-level box stands on lines of
/// its own, a paragraph with a blank line around it, table cells are
/// parted by tabs and rows by line breaks, `<br>` breaks the line, and what
/// is not displayed is left out.
final class RenderedText {
  RenderedText(this.ctx);

  final DomContext ctx;

  DocumentArena get _arena => ctx.arena;

  /// The rendered text of [root]'s children; with a range given by
  /// [startNode], [startOffset], [endNode] and [endOffset], of what lies
  /// between those boundary points alone.
  String of(
    int root, {
    int startNode = DocumentArena.noNode,
    int startOffset = 0,
    int endNode = DocumentArena.noNode,
    int endOffset = 0,
  }) {
    // The text follows from the boxes, as in a browser, where reading it
    // brings layout up to date.
    ctx.environment.ensureLayoutFor(root);
    final styles = ctx.styles;
    if (styles != null && _arena.pipelineDirtyMask & DirtyFlags.style != 0) {
      styles.resolveDirty();
    }
    final walk = _Walk(
      startNode: startNode,
      startOffset: startOffset,
      endNode: endNode,
      endOffset: endOffset,
      started: startNode == DocumentArena.noNode,
    );
    switch (_arena.tagAtom[root]) {
      case Atoms.text:
        _node(root, walk);
      default:
        _children(root, walk);
    }
    return walk.text();
  }

  void _children(int node, _Walk walk) {
    var index = 0;
    var child = _arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      walk.at(node, index);
      if (walk.ended) return;
      _node(child, walk);
      if (walk.ended) return;
      child = _arena.nextSiblingIdx[child];
      index++;
    }
    walk.at(node, index);
  }

  void _node(int node, _Walk walk) {
    final tag = _arena.tagAtom[node];
    if (tag == Atoms.text) {
      final data = _arena.textOf(node);
      final from = switch (node == walk.startNode) {
        true => walk.startOffset.clamp(0, data.length),
        false => 0,
      };
      final to = switch (node == walk.endNode) {
        true => walk.endOffset.clamp(from, data.length),
        false => data.length,
      };
      if (node == walk.startNode) walk.started = true;
      if (walk.started) walk.add(data.substring(from, to));
      if (node == walk.endNode) walk.ended = true;
      return;
    }
    if (!_arena.isElement(node)) return;
    if (tag == Atoms.br) {
      walk.add('\n');
      return;
    }
    if (tag == Atoms.script || tag == Atoms.style) return;
    final style = ctx.styles?.styleOf(node);
    if (style != null && style.isDisplayNone) return;
    final display = style?.display ?? Kw.inline;
    final breaks = switch (display) {
      _ when tag == Atoms.p => 2,
      _ when _isFlexOrGridItem(node) => 1,
      Kw.block ||
      Kw.listItem ||
      Kw.flex ||
      Kw.grid ||
      Kw.table ||
      Kw.flowRoot => 1,
      _ => 0,
    };
    walk.breakLine(breaks);
    _children(node, walk);
    if (display == Kw.tableCell && _nextOfDisplay(node, Kw.tableCell)) {
      walk.add('\t');
    }
    if (display == Kw.tableRow && _laterRow(node)) walk.add('\n');
    walk.breakLine(breaks);
  }

  /// A flex or grid item is blockified, so it stands on lines of its own.
  bool _isFlexOrGridItem(int node) {
    final parent = _arena.parentIdx[node];
    if (parent == DocumentArena.noNode || !_arena.isElement(parent)) {
      return false;
    }
    final display = ctx.styles?.styleOf(parent).display;
    return display == Kw.flex ||
        display == Kw.inlineFlex ||
        display == Kw.grid ||
        display == Kw.inlineGrid;
  }

  bool _nextOfDisplay(int node, int display) {
    for (
      var sibling = _arena.nextSiblingIdx[node];
      sibling != DocumentArena.noNode;
      sibling = _arena.nextSiblingIdx[sibling]
    ) {
      if (!_arena.isElement(sibling)) continue;
      if (ctx.styles?.styleOf(sibling).display == display) return true;
    }
    return false;
  }

  /// Whether a table row follows [row] in its table, in its own group or a
  /// later one.
  bool _laterRow(int row) {
    if (_nextOfDisplay(row, Kw.tableRow)) return true;
    final group = _arena.parentIdx[row];
    if (group == DocumentArena.noNode) return false;
    for (
      var sibling = _arena.nextSiblingIdx[group];
      sibling != DocumentArena.noNode;
      sibling = _arena.nextSiblingIdx[sibling]
    ) {
      if (!_arena.isElement(sibling)) continue;
      var child = _arena.firstChildIdx[sibling];
      while (child != DocumentArena.noNode) {
        if (_arena.isElement(child) &&
            ctx.styles?.styleOf(child).display == Kw.tableRow) {
          return true;
        }
        child = _arena.nextSiblingIdx[child];
      }
    }
    return false;
  }
}

/// The items one walk collects: text, and the line breaks a box requires
/// around it, of which a run counts as its largest.
final class _Walk {
  _Walk({
    required this.startNode,
    required this.startOffset,
    required this.endNode,
    required this.endOffset,
    required this.started,
  });

  final int startNode;
  final int startOffset;
  final int endNode;
  final int endOffset;
  bool started;
  var ended = false;

  final List<Object> _items = [];

  /// Passing the point before child [index] of [node].
  void at(int node, int index) {
    if (node == startNode && index == startOffset) started = true;
    if (node == endNode && index == endOffset) ended = true;
  }

  void add(String text) {
    if (started && text.isNotEmpty) _items.add(text);
  }

  void breakLine(int count) {
    if (started && count > 0) _items.add(count);
  }

  String text() {
    final out = StringBuffer();
    var pending = 0;
    var wrote = false;
    for (final item in _items) {
      if (item is int) {
        if (item > pending) pending = item;
        continue;
      }
      if (wrote && pending > 0) out.write('\n' * pending);
      pending = 0;
      out.write(item);
      wrote = true;
    }
    return out.toString().replaceAll(RegExp(r'[ \t]+\n'), '\n').trim();
  }
}
