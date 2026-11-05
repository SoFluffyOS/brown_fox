import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_markdown/src/document/markdown_document.dart';

/// Markdown as a format documents are built from, for hosts that show a
/// document from its text, such as fluffy_render's document views.
final class MarkdownFormat implements DocumentFormat {
  const MarkdownFormat({this.gfm = true});

  /// Whether GitHub's extensions are read.
  final bool gfm;

  @override
  DocumentBuilder newBuilder() => MarkdownDocument(gfm: gfm);

  @override
  bool operator ==(Object other) => other is MarkdownFormat && other.gfm == gfm;

  @override
  int get hashCode => gfm.hashCode;
}
