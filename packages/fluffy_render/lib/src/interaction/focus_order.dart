import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/interaction/editing/content_editor.dart';

/// Which elements can take keyboard focus and in what order Tab visits them,
/// over the flat tree so shadow roots and slots are walked in rendered order.
final class FocusOrder {
  FocusOrder(this._arena, this._styles);

  final DocumentArena _arena;
  final StyleEngine _styles;
  late final int _tabIndex = _arena.atoms.intern('tabindex');
  late final int _contentEditable = _arena.atoms.intern('contenteditable');

  /// Whether [node] can hold focus: a control, a link, or an element with a
  /// `tabindex`. A host that delegates focus never holds it itself.
  bool isFocusable(int node) {
    if (!_canTakeFocus(node)) return false;
    return !_arena.isInert(node);
  }

  bool _canTakeFocus(int node) {
    if (!_arena.isElement(node)) return false;
    if (_delegatesFocus(node)) return false;
    final tag = _arena.tagAtom[node];
    // A modal dialog with nothing in it to focus holds focus itself.
    if (tag == Atoms.dialog && _arena.topLayer.contains(node)) return true;
    final isControl =
        tag == Atoms.input ||
        tag == Atoms.textarea ||
        tag == Atoms.select ||
        tag == Atoms.button;
    if (isControl && _arena.hasAttribute(node, Atoms.disabled)) return false;
    return isControl ||
        (tag == Atoms.a && _arena.hasAttribute(node, Atoms.hrefAttr)) ||
        _arena.hasAttribute(node, _tabIndex) ||
        ContentEditor.editsWith(_arena.attribute(node, _contentEditable));
  }

  /// The element focus lands on when [node] is clicked or `focus()`ed: the
  /// closest focusable one up the flat tree, or where a shadow host that
  /// delegates focus sends it. [DocumentArena.noNode] when there is none.
  int resolve(int node) {
    var cursor = node;
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      if (isFocusable(cursor)) return cursor;
      if (_delegatesFocus(cursor)) {
        final delegate = firstFocusableIn(cursor);
        if (delegate != DocumentArena.noNode) return delegate;
      }
      cursor = _arena.flatParent(cursor);
    }
    return DocumentArena.noNode;
  }

  late final int _autofocus = _arena.atoms.intern('autofocus');

  /// The element inside [root] a dialog or popover that opens focuses: the
  /// first that asks for it with `autofocus`, else, unless [autofocusOnly],
  /// the first that can take focus.
  int focusDelegate(int root, {bool autofocusOnly = false}) {
    var first = DocumentArena.noNode;
    int search(int node) {
      var child = _arena.flatFirstChild(node);
      while (child != DocumentArena.noNode) {
        if (_isRendered(child)) {
          if (isFocusable(child)) {
            if (_arena.hasAttribute(child, _autofocus)) return child;
            if (first == DocumentArena.noNode) first = child;
          }
          final found = search(child);
          if (found != DocumentArena.noNode) return found;
        }
        child = _arena.flatNextSibling(child);
      }
      return DocumentArena.noNode;
    }

    final asked = search(root);
    if (asked != DocumentArena.noNode || autofocusOnly) return asked;
    return first;
  }

  /// The first element below [host] in rendered order that can take focus.
  int firstFocusableIn(int host) {
    int search(int node) {
      var child = _arena.flatFirstChild(node);
      while (child != DocumentArena.noNode) {
        if (_isRendered(child)) {
          if (isFocusable(child)) return child;
          final found = search(child);
          if (found != DocumentArena.noNode) return found;
        }
        child = _arena.flatNextSibling(child);
      }
      return DocumentArena.noNode;
    }

    return search(host);
  }

  /// The element Tab (or Shift+Tab with [backwards]) moves to from [from],
  /// or [DocumentArena.noNode] when focus leaves the page. A negative
  /// `tabindex` can take focus but is skipped here; positive ones come first,
  /// lowest first, then the rest in tree order.
  int next(int from, {bool backwards = false}) {
    final order = _sequence();
    if (order.isEmpty) return DocumentArena.noNode;
    final at = order.indexOf(from);
    if (backwards) {
      return switch (at) {
        -1 => order.last,
        0 => DocumentArena.noNode,
        _ => order[at - 1],
      };
    }
    if (at == -1) return order.first;
    if (at == order.length - 1) return DocumentArena.noNode;
    return order[at + 1];
  }

  List<int> _sequence() {
    final natural = <int>[];
    final positive = <(int, int, int)>[];
    void visit(int node) {
      var child = _arena.flatFirstChild(node);
      while (child != DocumentArena.noNode) {
        if (_isRendered(child)) {
          if (isFocusable(child)) {
            final index = _tabIndexOf(child);
            if (index > 0) {
              positive.add((index, positive.length, child));
            } else if (index == 0) {
              natural.add(child);
            }
          }
          visit(child);
        }
        child = _arena.flatNextSibling(child);
      }
    }

    visit(0);
    positive.sort((a, b) {
      final byIndex = a.$1.compareTo(b.$1);
      if (byIndex != 0) return byIndex;
      return a.$2.compareTo(b.$2);
    });
    return [for (final (_, _, node) in positive) node, ...natural];
  }

  /// The `tabindex` of [node], or `0` for a natively focusable element
  /// without one.
  int _tabIndexOf(int node) {
    final text = _arena.attribute(node, _tabIndex);
    // A dialog is focused by script and by a press, never by Tab.
    if (text == null && _arena.tagAtom[node] == Atoms.dialog) return -1;
    if (text == null) return 0;
    return int.tryParse(text.trim()) ?? 0;
  }

  bool _delegatesFocus(int node) {
    if (_arena.shadow.isEmpty) return false;
    final root = _arena.shadow.rootOf(node);
    return root != DocumentArena.noNode && _arena.shadow.delegatesFocus(root);
  }

  bool _isRendered(int node) {
    if (!_arena.isElement(node)) return false;
    return !_styles.styleOf(node).isDisplayNone;
  }
}
