import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';

/// The body of [markdown] built as a Markdown document, written as
/// normalized HTML ([normalizedHtml]).
String markdownBody(
  String markdown, {
  bool gfm = true,
  bool rawHtml = true,
  MarkdownMarker? marker,
}) {
  final arena = DocumentArena(AtomTable(), capacity: 64);
  final result = MarkdownBuilder(
    arena,
    gfm: gfm,
    rawHtml: rawHtml,
    marker: marker,
  ).build(markdown);
  return _withoutEmptyBody(normalizedHtml(arena, result.root));
}

/// The body of [html] parsed as a page, written as normalized HTML: the
/// tree a browser makes of it, as [markdownBody] writes the tree the
/// Markdown makes.
String htmlBody(String html) {
  final arena = DocumentArena(AtomTable(), capacity: 64);
  final result = HtmlParser(arena).parse(StringSourceText(html));
  return _withoutEmptyBody(normalizedHtml(arena, result.root));
}

/// A page written without the `<html>` and `<head>` a parse adds, and
/// without a `<body>` that holds nothing.
String _withoutEmptyBody(String html) {
  final body = RegExp(r'^<html><head></head><body>([\s\S]*)</body></html>$');
  if (body.firstMatch(html) case final match?) return match.group(1) ?? '';
  return html.replaceAll('<body></body>', '');
}

/// The `<body>` under [root], or [root] when there is none.
int bodyOf(DocumentArena arena, int root) {
  for (final node in arena.descendants(root)) {
    if (arena.tagAtom[node] == Atoms.body) return node;
  }
  return root;
}

const Set<String> _blockTags = {
  'article', 'aside', 'blockquote', 'body', 'caption', 'center', 'col', //
  'colgroup', 'dd', 'details', 'dialog', 'dir', 'div', 'dl', 'dt',
  'fieldset', 'figcaption', 'figure', 'footer', 'form', 'h1', 'h2', 'h3',
  'h4', 'h5', 'h6', 'head', 'header', 'hr', 'html', 'legend', 'li', 'link',
  'main', 'menu', 'nav', 'ol', 'p', 'pre', 'section', 'summary', 'table',
  'tbody', 'td', 'tfoot', 'th', 'thead', 'title', 'tr', 'ul', 'meta',
};

const Set<String> _voidTags = {
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', //
  'meta', 'param', 'source', 'track', 'wbr',
};

/// The children of [node] written as HTML, normalized as the CommonMark
/// spec tests compare HTML: attributes sorted, runs of whitespace one space
/// outside `<pre>`, and none next to block-level tags.
String normalizedHtml(DocumentArena arena, int node) {
  final out = StringBuffer();
  var child = arena.firstChildIdx[node];
  while (child != DocumentArena.noNode) {
    _write(arena, child, out, inPre: false);
    child = arena.nextSiblingIdx[child];
  }
  return _tidy(out.toString());
}

void _write(
  DocumentArena arena,
  int node,
  StringBuffer out, {
  required bool inPre,
}) {
  final tag = arena.tagAtom[node];
  if (tag == Atoms.text) {
    final text = _escape(arena.textOf(node), attribute: false);
    out.write(switch (inPre) {
      true => text,
      false => text.replaceAll(RegExp(r'[ \t\n\r\f]+'), ' '),
    });
    return;
  }
  if (tag == Atoms.comment) {
    out.write('<!--${arena.rawText(node)}-->');
    return;
  }
  if (tag == Atoms.doctype) return;
  final name = arena.atoms.resolve(tag);
  out.write('<$name');
  final attributes = <(String, String)>[];
  var slot = arena.firstAttr[node];
  while (slot != DocumentArena.noNode) {
    attributes.add((
      arena.atoms.resolve(arena.attrName[slot]),
      arena.attributeAt(slot),
    ));
    slot = arena.attrNext[slot];
  }
  attributes.sort((a, b) => a.$1.compareTo(b.$1));
  for (final (attribute, value) in attributes) {
    out.write(' $attribute="${_escape(value, attribute: true)}"');
  }
  out.write('>');
  if (_voidTags.contains(name)) return;
  var child = arena.firstChildIdx[node];
  while (child != DocumentArena.noNode) {
    _write(arena, child, out, inPre: inPre || name == 'pre');
    child = arena.nextSiblingIdx[child];
  }
  out.write('</$name>');
}

String _escape(String text, {required bool attribute}) {
  final escaped = text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
  return switch (attribute) {
    true => escaped.replaceAll('"', '&quot;'),
    false => escaped,
  };
}

final RegExp _aroundBlockTag = RegExp(
  r'\s*(</?(?:' + _blockTags.join('|') + r')(?:\s[^>]*)?>)\s*',
);

const String _formattingTags =
    'a|b|big|code|em|font|i|nobr|s|small|strike|strong|tt|u';

/// Formatting elements holding no more than a space between two blocks,
/// or after the last: the line breaks the spec's HTML writes between
/// blocks make them, a browser setting that white space in the formatting
/// an unclosed tag of raw HTML left open, and the Markdown makes no text
/// there.
final RegExp _formattingBetweenBlocks = RegExp(
  r'(?<=</(?:' +
      _blockTags.join('|') +
      r')>)(?:<(?:' +
      _formattingTags +
      r')(?:\s[^>]*)?>)+ ?(?:</(?:' +
      _formattingTags +
      r')>)+(?=</?(?:' +
      _blockTags.join('|') +
      r')[\s>]|$)',
);

String _tidy(String html) {
  final pieces = <String>[];
  // Leave the text of <pre> as it is.
  final pre = RegExp(r'<pre[^>]*>[\s\S]*?</pre>');
  var cursor = 0;
  for (final match in pre.allMatches(html)) {
    pieces.add(_tidyOutside(html.substring(cursor, match.start)));
    pieces.add(match.group(0) ?? '');
    cursor = match.end;
  }
  pieces.add(_tidyOutside(html.substring(cursor)));
  return pieces
      .join()
      .replaceAllMapped(_aroundBlockTag, (match) => match.group(1) ?? '')
      .replaceAll(_formattingBetweenBlocks, '')
      .replaceAll(RegExp(r'<br>\s+'), '<br>')
      .trim();
}

String _tidyOutside(String html) => html.replaceAll(RegExp(r' +'), ' ');
