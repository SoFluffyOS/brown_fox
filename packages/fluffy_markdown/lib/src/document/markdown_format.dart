import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_markdown/src/document/markdown_document.dart';

/// Markdown as a format documents are built from, for hosts that show a
/// document from its text, such as fluffy_render's document views.
final class MarkdownFormat implements DocumentFormat {
  const MarkdownFormat({this.gfm = true, this.rawHtml = true});

  /// Whether GitHub's extensions are read.
  final bool gfm;

  /// Whether raw HTML makes elements; without, it shows as text.
  final bool rawHtml;

  @override
  DocumentBuilder newBuilder() => MarkdownDocument(gfm: gfm, rawHtml: rawHtml);

  @override
  bool operator ==(Object other) =>
      other is MarkdownFormat && other.gfm == gfm && other.rawHtml == rawHtml;

  @override
  int get hashCode => Object.hash(gfm, rawHtml);
}
