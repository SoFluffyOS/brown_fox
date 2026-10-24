import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// Writes arena nodes as XML, the way `XMLSerializer` does: every element is
/// closed, text and attribute values are escaped, and the outermost element
/// names its namespace.
abstract final class XmlSerializer {
  static const _html = 'http://www.w3.org/1999/xhtml';
  static const _svg = 'http://www.w3.org/2000/svg';

  static String _text(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  static String _attribute(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  /// The HTML elements that end in ` />` when empty; other empty HTML
  /// elements are written with an explicit end tag.
  static const _void = {
    'area',
    'base',
    'basefont',
    'bgsound',
    'br',
    'col',
    'embed',
    'frame',
    'hr',
    'img',
    'input',
    'keygen',
    'link',
    'menuitem',
    'meta',
    'param',
    'source',
    'track',
    'wbr',
  };

  static String serialize(DocumentArena arena, int node) {
    final buffer = StringBuffer();
    _write(arena, node, buffer, root: true, foreign: false);
    return buffer.toString();
  }

  static void _children(
    DocumentArena arena,
    int node,
    StringBuffer buffer, {
    required bool foreign,
  }) {
    var child = arena.firstChildIdx[arena.templateContents[node] ?? node];
    while (child != DocumentArena.noNode) {
      _write(arena, child, buffer, root: false, foreign: foreign);
      child = arena.nextSiblingIdx[child];
    }
  }

  static void _write(
    DocumentArena arena,
    int node,
    StringBuffer buffer, {
    required bool root,
    required bool foreign,
  }) {
    final tag = arena.tagAtom[node];
    switch (tag) {
      case Atoms.text:
        buffer.write(_text(arena.textOf(node)));
        return;
      case Atoms.comment:
        buffer
          ..write('<!--')
          ..write(arena.textOverrides[node] ?? arena.rawText(node))
          ..write('-->');
        return;
      case Atoms.doctype:
        buffer.write('<!DOCTYPE html>');
        return;
      case Atoms.document:
        _children(arena, node, buffer, foreign: foreign);
        return;
    }
    final name = arena.atoms.resolve(tag);
    buffer
      ..write('<')
      ..write(name);
    var declared = false;
    for (
      var slot = arena.firstAttr[node];
      slot != DocumentArena.noNode;
      slot = arena.attrNext[slot]
    ) {
      if (arena.atoms.resolve(arena.attrName[slot]) == 'xmlns') declared = true;
    }
    final entersSvg = !foreign && name == 'svg';
    if ((root || entersSvg) && !declared) {
      final namespace = switch (name) {
        'svg' => _svg,
        _ => _html,
      };
      buffer.write(' xmlns="$namespace"');
    }
    var slot = arena.firstAttr[node];
    while (slot != DocumentArena.noNode) {
      final attribute = arena.atoms.resolve(arena.attrName[slot]);
      buffer
        ..write(' $attribute="')
        ..write(_attribute(arena.attributeAt(slot)))
        ..write('"');
      slot = arena.attrNext[slot];
    }
    final inForeign = foreign || name == 'svg' || name == 'math';
    final first = arena.firstChildIdx[arena.templateContents[node] ?? node];
    if (first == DocumentArena.noNode) {
      if (inForeign) {
        buffer.write('/>');
        return;
      }
      buffer.write(switch (_void.contains(name)) {
        true => ' />',
        false => '></$name>',
      });
      return;
    }
    buffer.write('>');
    _children(arena, node, buffer, foreign: inForeign);
    buffer
      ..write('</')
      ..write(name)
      ..write('>');
  }
}

/// `new XMLSerializer().serializeToString(node)`.
final class XmlSerializerApi {
  XmlSerializerApi(this.ctx);

  final DomContext ctx;

  void install() {
    final vm = ctx.vm;
    final proto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'XMLSerializer',
      proto,
      (_, _) => vm.throwError('TypeError', "Please use the 'new' operator."),
      (_, target) => JsObject(vm.prototypeFor(target, proto)),
    );
    vm.method(proto, 'serializeToString', (_, args) {
      final node = ctx.unwrap(argAt(args, 0));
      if (node == DocumentArena.noNode) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'serializeToString' on 'XMLSerializer': parameter 1 is not of type 'Node'.",
        );
      }
      return XmlSerializer.serialize(ctx.arena, node);
    }, arity: 1);
  }
}
