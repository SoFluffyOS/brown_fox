import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';

(DocumentArena, HtmlParseResult) parseHtml(String html, {int capacity = 64}) {
  final arena = DocumentArena(AtomTable(), capacity: capacity);
  final result = HtmlParser(arena).parse(StringSourceText(html));
  return (arena, result);
}

/// Renders the tree as `html(head()body(div#a.b("text")))` for assertions.
String dump(DocumentArena arena, int node, {bool text = true}) {
  final tag = arena.tagAtom[node];
  switch (tag) {
    case Atoms.text:
      return switch (text) {
        true => '"${arena.textOf(node)}"',
        false => '',
      };
    case Atoms.comment:
      return '<!--${arena.rawText(node)}-->';
    case Atoms.doctype:
      return '<!doctype>';
  }
  final name = arena.atoms.resolve(tag);
  final buffer = StringBuffer(name);
  final id = arena.attribute(node, Atoms.idAttr);
  if (id != null) buffer.write('#$id');
  final cls = arena.attribute(node, Atoms.classAttr);
  if (cls != null) buffer.write('.${cls.split(' ').join('.')}');
  buffer.write('(');
  var child = arena.firstChildIdx[node];
  while (child != DocumentArena.noNode) {
    buffer.write(dump(arena, child, text: text));
    child = arena.nextSiblingIdx[child];
  }
  buffer.write(')');
  return buffer.toString();
}

String dumpBody(String html) {
  final (arena, result) = parseHtml(html);
  final root = result.root;
  for (final child in arena.descendants(root)) {
    if (arena.tagAtom[child] == Atoms.body) return dump(arena, child);
  }
  return 'no body';
}
