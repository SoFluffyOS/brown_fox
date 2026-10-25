import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/interaction/selection/page_selection.dart';
import 'package:fluffy_render/src/interaction/selection/text_point.dart';

/// The selected part of the page as an HTML fragment for the clipboard's
/// `text/html`: the elements the selection crosses, cut at its ends, each
/// with an inline style holding only the text styles it changes from the
/// element around it, so a paste keeps bold, colour and size without
/// carrying the page's style sheets.
final class SelectionHtml {
  SelectionHtml._(this._selection, this._start, this._end);

  /// The fragment for [selection], or `''` when nothing is selected.
  static String of(PageSelection selection) {
    final anchor = selection.anchor;
    final focus = selection.focus;
    if (anchor == null || focus == null || selection.isEmpty) return '';
    final (start, end) = _ordered(selection, anchor, focus);
    return SelectionHtml._(selection, start, end)._serialize();
  }

  final PageSelection _selection;
  final ({int node, int offset}) _start;
  final ({int node, int offset}) _end;
  final List<String> _out = [];
  var _inside = false;

  /// Whether the walk has passed the end, so nothing later is written.
  var _done = false;

  DocumentArena get _arena => _selection.document.arena;

  static const Set<String> _keptAttributes = {
    'href',
    'src',
    'alt',
    'title',
    'colspan',
    'rowspan',
  };

  static const Set<String> _skippedTags = {
    'script',
    'style',
    'template',
    'noscript',
    'head',
    'title',
  };

  static (({int node, int offset}), ({int node, int offset})) _ordered(
    PageSelection selection,
    TextPoint anchor,
    TextPoint focus,
  ) {
    final from = (node: anchor.node, offset: selection.dataOffset(anchor));
    final to = (node: focus.node, offset: selection.dataOffset(focus));
    if (anchor.node == focus.node) {
      return switch (from.offset <= to.offset) {
        true => (from, to),
        false => (to, from),
      };
    }
    for (final node in selection.document.arena.descendants(0)) {
      if (node == anchor.node) return (from, to);
      if (node == focus.node) return (to, from);
    }
    return (from, to);
  }

  String _serialize() {
    final arena = _arena;
    final top = _commonElement();
    final isPageRoot =
        top == DocumentArena.noNode ||
        arena.tagAtom[top] == Atoms.body ||
        arena.tagAtom[top] == Atoms.html;
    if (isPageRoot) {
      final root = switch (top == DocumentArena.noNode) {
        true => 0,
        false => top,
      };
      _children(root, parentStyle: null);
      return _out.join();
    }
    _element(top, parentStyle: null);
    return _out.join();
  }

  /// The nearest element holding both ends.
  int _commonElement() {
    final arena = _arena;
    final above = <int>{};
    for (
      var node = arena.parentIdx[_start.node];
      node != DocumentArena.noNode;
      node = arena.parentIdx[node]
    ) {
      above.add(node);
    }
    for (
      var node = arena.parentIdx[_end.node];
      node != DocumentArena.noNode;
      node = arena.parentIdx[node]
    ) {
      if (above.contains(node)) return node;
    }
    return DocumentArena.noNode;
  }

  /// Writes the part of [node] in the selection; returns whether it wrote
  /// anything.
  bool _node(int node, {required ComputedStyle? parentStyle}) {
    if (_done) return false;
    final arena = _arena;
    if (arena.tagAtom[node] == Atoms.text) return _text(node);
    if (!arena.isElement(node)) return false;
    return _element(node, parentStyle: parentStyle);
  }

  bool _text(int node) {
    final text = _arena.textOf(node);
    final isStart = node == _start.node;
    final isEnd = node == _end.node;
    if (!isStart && !isEnd && !_inside) return false;
    final from = switch (isStart) {
      true => _start.offset.clamp(0, text.length),
      false => 0,
    };
    final to = switch (isEnd) {
      true => _end.offset.clamp(from, text.length),
      false => text.length,
    };
    if (isStart) _inside = true;
    if (isEnd) {
      _inside = false;
      _done = true;
    }
    if (to <= from) return false;
    _out.add(_escapeText(text.substring(from, to)));
    return true;
  }

  bool _element(int node, {required ComputedStyle? parentStyle}) {
    final arena = _arena;
    final tag = arena.atoms.resolve(arena.tagAtom[node]);
    final style = _selection.document.layout.style(node);
    if (_skippedTags.contains(tag) || style.isDisplayNone) return false;
    final wasInside = _inside;
    final before = _out.length;
    _out.add(_openTag(node, tag, style, parentStyle));
    final wrote = _children(node, parentStyle: style);
    final keep = wrote || (wasInside && _inside);
    if (!keep) {
      _out.length = before;
      return false;
    }
    if (!_isVoid(arena.tagAtom[node])) _out.add('</$tag>');
    return true;
  }

  bool _children(int node, {required ComputedStyle? parentStyle}) {
    final arena = _arena;
    var wrote = false;
    for (
      var child = arena.firstChildIdx[node];
      child != DocumentArena.noNode;
      child = arena.nextSiblingIdx[child]
    ) {
      if (_node(child, parentStyle: parentStyle)) wrote = true;
    }
    return wrote;
  }

  String _openTag(
    int node,
    String tag,
    ComputedStyle style,
    ComputedStyle? parentStyle,
  ) {
    final arena = _arena;
    final out = StringBuffer('<$tag');
    for (final name in _keptAttributes) {
      final atom = arena.atoms.lookup(name);
      if (atom < 0) continue;
      final value = arena.attribute(node, atom);
      if (value == null) continue;
      out.write(' $name="${_escapeAttribute(value)}"');
    }
    final declarations = _declarations(style, parentStyle);
    if (declarations.isNotEmpty) {
      out.write(' style="${_escapeAttribute(declarations.join('; '))}"');
    }
    out.write('>');
    return out.toString();
  }

  /// The text styles of [style] that differ from [parent], or from the
  /// initial values for the outermost element.
  List<String> _declarations(ComputedStyle style, ComputedStyle? parent) {
    final atoms = _arena.atoms;
    final parentColor = parent?.color ?? 0xFF000000;
    final parentSize = parent?.fontSize ?? 16;
    final parentWeight = parent?.fontWeight ?? 400;
    final parentItalic = parent?.isItalic ?? false;
    final parentFamily = parent?.fontFamilyAtom ?? -1;
    final parentDecoration = parent?.decorationLine ?? 0;
    final family = style.fontFamilyAtom;
    final decoration = style.decorationLine;
    final background = style.backgroundColor;
    return [
      if (style.color != parentColor) 'color: ${_color(style.color)}',
      if (background >>> 24 != 0) 'background-color: ${_color(background)}',
      if (family >= 0 && family != parentFamily)
        'font-family: ${atoms.resolve(family)}',
      if (style.fontSize != parentSize)
        'font-size: ${_number(style.fontSize)}px',
      if (style.fontWeight != parentWeight)
        'font-weight: ${_number(style.fontWeight)}',
      if (style.isItalic != parentItalic)
        'font-style: ${_italic(style.isItalic)}',
      if (decoration != 0 && decoration != parentDecoration)
        'text-decoration: ${_decoration(decoration)}',
    ];
  }

  static String _italic(bool italic) => switch (italic) {
    true => 'italic',
    false => 'normal',
  };

  static String _decoration(int lines) => [
    if (lines & DecorationLine.underline != 0) 'underline',
    if (lines & DecorationLine.overline != 0) 'overline',
    if (lines & DecorationLine.lineThrough != 0) 'line-through',
  ].join(' ');

  static String _color(int argb) {
    final alpha = (argb >>> 24) & 0xFF;
    final red = (argb >> 16) & 0xFF;
    final green = (argb >> 8) & 0xFF;
    final blue = argb & 0xFF;
    if (alpha == 0xFF) return 'rgb($red, $green, $blue)';
    return 'rgba($red, $green, $blue, ${_number(alpha / 255)})';
  }

  static String _number(double value) {
    if (value == value.roundToDouble()) return value.toInt().toString();
    return value.toStringAsFixed(2);
  }

  static bool _isVoid(int tag) => switch (tag) {
    Atoms.br || Atoms.img || Atoms.hr || Atoms.input || Atoms.wbr => true,
    _ => false,
  };

  static String _escapeText(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll(' ', '&nbsp;');

  static String _escapeAttribute(String text) =>
      text.replaceAll('&', '&amp;').replaceAll('"', '&quot;');
}
