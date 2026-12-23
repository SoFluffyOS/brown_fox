// ignore_for_file: avoid_print
import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';

void main() {
  // Markdown as HTML, as GitHub writes it.
  print(MarkdownHtml.of('# Hello\n\n- [x] **done**\n- [ ] ~~later~~'));

  // A document that grows, as a streamed reply does: each update parses
  // only what changed.
  final arena = DocumentArena(AtomTable());
  final document = MarkdownDocument()..build(arena, 'One\n\nTw');
  document.update(arena, 'One\n\nTwo *three*');
  print(arena.textContent(0));

  // In Flutter, fluffy_html_view shows it as a widget:
  //   FluffyHtml(text, format: const MarkdownFormat(), css: markdownCss)
}
