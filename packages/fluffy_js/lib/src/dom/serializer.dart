import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_js/src/dom/svg_names.dart';

/// Writes arena nodes back out as HTML.
abstract final class HtmlSerializer {
  static String escapeText(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll(' ', '&nbsp;');

  static String escapeAttribute(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('"', '&quot;')
      .replaceAll(' ', '&nbsp;');

  /// The markup of the children of [node].
  static String inner(DocumentArena arena, int node) {
    final buffer = StringBuffer();
    var child = arena.firstChildIdx[_contentHolder(arena, node)];
    while (child != DocumentArena.noNode) {
      _write(arena, child, buffer, rawText: _isRawText(arena, node));
      child = arena.nextSiblingIdx[child];
    }
    return buffer.toString();
  }

  /// The markup of [node] itself.
  static String outer(DocumentArena arena, int node) {
    final buffer = StringBuffer();
    _write(arena, node, buffer, rawText: false);
    return buffer.toString();
  }

  /// A template's markup is its content fragment's children.
  static int _contentHolder(DocumentArena arena, int node) =>
      arena.templateContents[node] ?? node;

  /// Scripts run, so `noscript` is raw text as well.
  static bool _isRawText(DocumentArena arena, int node) {
    final tag = arena.tagAtom[node];
    return tag == Atoms.script || tag == Atoms.style || tag == Atoms.noscript;
  }

  static void _write(
    DocumentArena arena,
    int node,
    StringBuffer buffer, {
    required bool rawText,
  }) {
    final tag = arena.tagAtom[node];
    switch (tag) {
      case Atoms.text:
        final text = arena.textOf(node);
        buffer.write(switch (rawText) {
          true => text,
          false => escapeText(text),
        });
        return;
      case Atoms.comment:
        buffer
          ..write('<!--')
          ..write(arena.textOverrides[node] ?? arena.rawText(node))
          ..write('-->');
        return;
      case Atoms.doctype || Atoms.document:
        return;
    }
    final svg = SvgNames.inSvg(arena, node);
    final name = switch (svg) {
      true => SvgNames.element(arena.atoms.resolve(tag)),
      false => arena.atoms.resolve(tag),
    };
    buffer
      ..write('<')
      ..write(name);
    var slot = arena.firstAttr[node];
    while (slot != DocumentArena.noNode) {
      final written = arena.atoms.resolve(arena.attrName[slot]);
      final attribute = switch (svg) {
        true => SvgNames.attribute(written),
        false => written,
      };
      final value = arena.attributeAt(slot);
      buffer.write(' $attribute');
      if (value.isNotEmpty) {
        buffer
          ..write('="')
          ..write(escapeAttribute(value))
          ..write('"');
      }
      slot = arena.attrNext[slot];
    }
    buffer.write('>');
    if (TagRules.isVoid(tag)) return;
    var child = arena.firstChildIdx[_contentHolder(arena, node)];
    final raw = _isRawText(arena, node);
    while (child != DocumentArena.noNode) {
      _write(arena, child, buffer, rawText: raw);
      child = arena.nextSiblingIdx[child];
    }
    buffer
      ..write('</')
      ..write(name)
      ..write('>');
  }
}
