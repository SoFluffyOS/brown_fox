import 'package:fluffy_markdown/src/emit/emit.dart';

/// cmark-gfm's [html] as GitHub shows it, which turns quotes into alerts
/// after cmark-gfm wrote them: a quote outside lists and other quotes whose
/// paragraph starts with a line that is only `[!NOTE]` or another alert's
/// marker, with more after that line, becomes the alert's box.
String withGitHubAlerts(String html) {
  final out = StringBuffer();
  final quotes = <bool>[];
  var lists = 0;
  var cursor = 0;
  final tags = RegExp(r'<(/?)(blockquote|ul|ol)>');
  for (final tag in tags.allMatches(html)) {
    out.write(html.substring(cursor, tag.start));
    cursor = tag.end;
    final isEnd = tag[1] == '/';
    final name = tag[2];
    if (name != 'blockquote') {
      lists += switch (isEnd) {
        true => -1,
        false => 1,
      };
      out.write(tag[0]);
      continue;
    }
    if (isEnd) {
      final wasAlert = quotes.isNotEmpty && quotes.removeLast();
      out.write(switch (wasAlert) {
        true => '</div>',
        false => tag[0],
      });
      continue;
    }
    final isTopLevel = lists == 0 && quotes.isEmpty;
    final marked = switch (isTopLevel) {
      true => _markerAt(html, tag.end),
      false => null,
    };
    if (marked == null) {
      quotes.add(false);
      out.write(tag[0]);
      continue;
    }
    final (alert, after, rest) = marked;
    quotes.add(true);
    out
      ..write('<div class="markdown-alert ${alert.className}">')
      ..write(alert.titleMarkup)
      ..write('\n')
      ..write(rest);
    cursor = after;
  }
  out.write(html.substring(cursor));
  return out.toString();
}

/// The alert whose marker starts the quote's first paragraph at [at], where
/// what follows the marker begins, and what to write for the paragraph's
/// start; `null` when the quote holds only the marker or none.
(MarkdownAlert, int, String)? _markerAt(String html, int at) {
  final marker = RegExp(
    r'\s*<p>\[!([A-Za-z]+)\](\n|</p>\s*)',
  ).matchAsPrefix(html, at);
  final name = marker?[1];
  if (marker == null || name == null) return null;
  final written = '[!$name]';
  final alert = MarkdownAlert.markedBy(written, 0, written.length);
  if (alert == null) return null;
  final continuesParagraph = marker[2] == '\n';
  if (continuesParagraph) return (alert, marker.end, '<p>');
  final holdsMore = !html.startsWith('</blockquote>', marker.end);
  if (!holdsMore) return null;
  return (alert, marker.end, '');
}
