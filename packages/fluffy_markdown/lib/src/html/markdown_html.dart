import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_markdown/src/emit/emit.dart';

/// Markdown written as HTML laid out as GitHub's cmark-gfm writes it: the
/// tree [MarkdownBuilder] builds, which is cmark-gfm's, a line feed after
/// each block, `<br />`, `<hr />` and `<img ... />` closed in place, for
/// copying a document as HTML.
abstract final class MarkdownHtml {
  /// [markdown] as HTML, with GitHub's extensions when [gfm] and raw HTML
  /// as elements when [rawHtml], else as text.
  static String of(String markdown, {bool gfm = true, bool rawHtml = true}) {
    final arena = DocumentArena(AtomTable(), capacity: 64);
    final result = MarkdownBuilder(
      arena,
      gfm: gfm,
      rawHtml: rawHtml,
    ).build(markdown);
    final out = StringBuffer();
    _writeChildren(arena, result.root, out);
    return out.toString();
  }

  /// The elements a parse wraps the document in, written as their content:
  /// a comment the Markdown starts with stands before them.
  static const Set<int> _wrappers = {Atoms.html, Atoms.head, Atoms.body};

  /// Elements cmark-gfm ends with a line feed.
  static const Set<int> _blocks = {
    Atoms.p,
    Atoms.h1,
    Atoms.h2,
    Atoms.h3,
    Atoms.h4,
    Atoms.h5,
    Atoms.h6,
    Atoms.ul,
    Atoms.ol,
    Atoms.li,
    Atoms.blockquote,
    Atoms.pre,
    Atoms.table,
    Atoms.thead,
    Atoms.tbody,
    Atoms.tr,
    Atoms.th,
    Atoms.td,
    Atoms.hr,
    Atoms.section,
  };

  /// Elements cmark-gfm opens on a line of their own.
  static const Set<int> _containers = {
    Atoms.ul,
    Atoms.ol,
    Atoms.blockquote,
    Atoms.table,
    Atoms.thead,
    Atoms.tbody,
    Atoms.tr,
    Atoms.section,
  };

  static const Set<int> _void = {
    Atoms.br,
    Atoms.hr,
    Atoms.img,
    Atoms.input,
    Atoms.wbr,
    Atoms.area,
    Atoms.col,
    Atoms.embed,
    Atoms.source,
    Atoms.track,
    Atoms.meta,
    Atoms.link,
    Atoms.base,
    Atoms.param,
  };

  static void _writeChildren(
    DocumentArena arena,
    int parent,
    StringBuffer out,
  ) {
    var child = arena.firstChildIdx[parent];
    while (child != DocumentArena.noNode) {
      _write(arena, child, out);
      child = arena.nextSiblingIdx[child];
    }
  }

  static void _write(DocumentArena arena, int node, StringBuffer out) {
    final tag = arena.tagAtom[node];
    if (tag == Atoms.text) {
      out.write(_escape(arena.textOf(node), attribute: false));
      return;
    }
    if (tag == Atoms.comment) {
      out.write('<!--${arena.textOf(node)}-->');
      return;
    }
    if (!arena.isElement(node)) return;
    if (_wrappers.contains(tag)) {
      _writeChildren(arena, node, out);
      return;
    }

    final name = arena.atoms.resolve(tag);
    out.write('<$name');
    for (
      var slot = arena.firstAttr[node];
      slot != DocumentArena.noNode;
      slot = arena.attrNext[slot]
    ) {
      final value = _escape(arena.attributeAt(slot), attribute: true);
      out.write(' ${arena.atoms.resolve(arena.attrName[slot])}="$value"');
    }
    if (_void.contains(tag)) {
      out.write(' />');
      if (_blocks.contains(tag)) out.write('\n');
      return;
    }
    out.write('>');
    if (_dropsLeadingLineFeed(arena, node)) out.write('\n');
    final opensLine =
        _containers.contains(tag) ||
        (tag == Atoms.li && _startsWithBlock(arena, node));
    if (opensLine) out.write('\n');
    _writeChildren(arena, node, out);
    out.write('</$name>');
    if (_blocks.contains(tag)) out.write('\n');
  }

  /// Whether [node] is a `<pre>` whose text starts with a line feed, which
  /// a parse drops once right after the tag.
  static bool _dropsLeadingLineFeed(DocumentArena arena, int node) {
    if (arena.tagAtom[node] != Atoms.pre) return false;
    final first = arena.firstChildIdx[node];
    return first != DocumentArena.noNode &&
        arena.tagAtom[first] == Atoms.text &&
        arena.textOf(first).startsWith('\n');
  }

  static bool _startsWithBlock(DocumentArena arena, int item) {
    final first = arena.firstChildIdx[item];
    return first != DocumentArena.noNode &&
        _blocks.contains(arena.tagAtom[first]);
  }

  static String _escape(String text, {required bool attribute}) {
    final out = StringBuffer();
    for (var index = 0; index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      final escaped = switch (unit) {
        0x26 => '&amp;',
        0x3C => '&lt;',
        0x3E => '&gt;',
        0x22 when attribute => '&quot;',
        _ => null,
      };
      switch (escaped) {
        case final entity?:
          out.write(entity);
        case null:
          out.writeCharCode(unit);
      }
    }
    return out.toString();
  }
}
