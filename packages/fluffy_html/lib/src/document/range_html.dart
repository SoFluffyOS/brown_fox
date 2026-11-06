import 'package:fluffy_core/fluffy_core.dart';

/// A place in a document: an offset into the data of a text node, or an
/// element, which stands for the whole element.
typedef ArenaPoint = ({int node, int offset});

/// The part of a document between two places as an HTML fragment, for the
/// clipboard's `text/html`: the elements the range crosses, cut at its
/// ends, with the attributes a paste needs and none of the styling, so the
/// app pasted into sets it in its own style.
abstract final class RangeHtml {
  /// The fragment for the range from [start] to [end], start first, or
  /// `''` when it holds nothing.
  ///
  /// An element as [start] begins the range before it and as [end] ends it
  /// after it. A range inside one paragraph, heading, list item or cell is
  /// its content without the block, as a browser copies it; a range across
  /// items, rows, quoted blocks or lines of code keeps the list, table,
  /// quote or code block that holds them.
  static String of(
    DocumentArena arena, {
    required ArenaPoint start,
    required ArenaPoint end,
  }) {
    final top = _commonAncestor(arena, start.node, end.node);
    if (top == DocumentArena.noNode) return '';
    final writer = _Writer(arena, start, end);
    final body = writer.children(top);
    if (body.isEmpty) return '';
    return _wrap(arena, top, body);
  }

  /// The nearest element above both ends, which an end that is an element
  /// itself is not.
  static int _commonAncestor(DocumentArena arena, int a, int b) {
    final above = <int>{};
    for (
      var node = arena.parentIdx[a];
      node != DocumentArena.noNode;
      node = arena.parentIdx[node]
    ) {
      above.add(node);
    }
    for (
      var node = arena.parentIdx[b];
      node != DocumentArena.noNode;
      node = arena.parentIdx[node]
    ) {
      if (above.contains(node)) return node;
    }
    return DocumentArena.noNode;
  }

  /// [body], inside the elements of [top] and above it a paste needs: the
  /// element itself unless it holds text a block holds, a table around
  /// rows and a code block around code.
  static String _wrap(DocumentArena arena, int top, String body) {
    var html = body;
    for (
      var node = top;
      node != DocumentArena.noNode;
      node = arena.parentIdx[node]
    ) {
      final tag = arena.tagAtom[node];
      final isTop = node == top;
      if (isTop && !_blockContents.contains(tag)) {
        html = _Writer.open(arena, node) + html + _Writer.close(arena, node);
      }
      if (tag == Atoms.pre && !isTop) {
        html = '<pre>$html</pre>';
      }
      if (isTop && _rows.contains(tag)) {
        html = '<table>$html</table>';
      }
    }
    return html;
  }

  /// Elements whose own tag a range inside them leaves out.
  static const Set<int> _blockContents = {
    Atoms.html,
    Atoms.body,
    Atoms.p,
    Atoms.h1,
    Atoms.h2,
    Atoms.h3,
    Atoms.h4,
    Atoms.h5,
    Atoms.h6,
    Atoms.li,
    Atoms.td,
    Atoms.th,
    Atoms.dt,
    Atoms.dd,
    Atoms.div,
    Atoms.section,
    Atoms.article,
    Atoms.aside,
    Atoms.nav,
    Atoms.header,
    Atoms.footer,
    Atoms.main,
    Atoms.figcaption,
    Atoms.summary,
  };

  static const Set<int> _rows = {
    Atoms.thead,
    Atoms.tbody,
    Atoms.tfoot,
    Atoms.tr,
  };
}

final class _Writer {
  _Writer(this._arena, this._start, this._end);

  final DocumentArena _arena;
  final ArenaPoint _start;
  final ArenaPoint _end;
  final List<String> _out = [];
  var _inside = false;
  var _done = false;

  static const Set<String> _skipped = {
    'script',
    'style',
    'template',
    'noscript',
    'head',
    'title',
  };

  static const Set<String> _kept = {
    'href',
    'src',
    'alt',
    'title',
    'colspan',
    'rowspan',
    'start',
    'align',
    'width',
    'height',
    'type',
    'checked',
    'disabled',
  };

  /// The range's HTML inside [parent].
  String children(int parent) {
    _inside = false;
    _done = false;
    _out.clear();
    _walk(parent);
    return _out.join();
  }

  /// Whether anything was written.
  bool _walk(int parent) {
    var wrote = false;
    for (
      var child = _arena.firstChildIdx[parent];
      child != DocumentArena.noNode && !_done;
      child = _arena.nextSiblingIdx[child]
    ) {
      if (_visit(child)) wrote = true;
    }
    return wrote;
  }

  bool _visit(int node) {
    if (_arena.tagAtom[node] == Atoms.text) return _text(node);
    if (!_arena.isElement(node)) return false;
    return _element(node);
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

  bool _element(int node) {
    final tag = _arena.tagAtom[node];
    if (_skipped.contains(_arena.atoms.resolve(tag))) return false;
    if (node == _start.node) _inside = true;
    final wasInside = _inside;
    final before = _out.length;
    _out.add(open(_arena, node));
    final wrote = _walk(node);
    if (node == _end.node) {
      _inside = false;
      _done = true;
    }
    final keep = wrote || wasInside || node == _end.node;
    if (!keep) {
      _out.length = before;
      return false;
    }
    _out.add(close(_arena, node));
    return true;
  }

  /// The opening tag of [node], with the attributes a paste keeps.
  static String open(DocumentArena arena, int node) {
    final name = arena.atoms.resolve(arena.tagAtom[node]);
    final out = StringBuffer('<$name');
    for (final attribute in _kept) {
      final atom = arena.atoms.lookup(attribute);
      if (atom < 0) continue;
      final value = arena.attribute(node, atom);
      if (value == null) continue;
      out.write(switch (value.isEmpty) {
        true => ' $attribute',
        false => ' $attribute="${_escapeAttribute(value)}"',
      });
    }
    if (arena.tagAtom[node] == Atoms.code) {
      final language = _language(arena, node);
      if (language != null) {
        out.write(' class="${_escapeAttribute(language)}"');
      }
    }
    out.write('>');
    return out.toString();
  }

  /// The `language-` class of a code element, which tells a paste what
  /// the code is written in.
  static String? _language(DocumentArena arena, int node) {
    final classes = arena.attribute(node, Atoms.classAttr);
    if (classes == null) return null;
    for (final name in classes.split(' ')) {
      if (name.startsWith('language-')) return name;
    }
    return null;
  }

  static String close(DocumentArena arena, int node) {
    final tag = arena.tagAtom[node];
    if (_isVoid(tag)) return '';
    return '</${arena.atoms.resolve(tag)}>';
  }

  static bool _isVoid(int tag) => switch (tag) {
    Atoms.br || Atoms.img || Atoms.hr || Atoms.input || Atoms.wbr => true,
    _ => false,
  };

  static String _escapeText(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  static String _escapeAttribute(String text) =>
      text.replaceAll('&', '&amp;').replaceAll('"', '&quot;');
}
