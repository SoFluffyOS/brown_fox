import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/src/document_view/document_images.dart';
import 'package:fluffy_render/src/document_view/document_preparer.dart';
import 'package:fluffy_render/src/document_view/document_source.dart';
import 'package:fluffy_render/src/document_view/html_document_view.dart';
import 'package:fluffy_render/src/document_view/text_style_sheet.dart';
import 'package:fluffy_render/src/text/text.dart';
import 'package:flutter/painting.dart';

/// A document a host builds once and keeps, to show it in
/// [HtmlDocumentView.prepared] now and again later, as a chat keeps each
/// reply while its row scrolls out of view and back.
///
/// It owns its text, its style sheets, what the reader did in it (opened
/// `<details>`, scrolled boxes) and its document while one is made: built
/// by [prepare] or the first view, kept while a view shows it or the text
/// grows, and let go of at rest, as a small page shown by a view of its
/// own is. When a view lets it go at rest, the document keeps what that
/// view drew ([DocumentSource.rest]): the next view at the same width
/// draws it again without building or laying it out. A change of text,
/// style or fonts drops it. What documents have in common, their atoms, computed styles,
/// parsed sheets, fonts and measured words, is shared by every document of
/// the process. Each view makes its own render object, selection and
/// semantics, and the widgets of its slots.
///
/// One view shows it at a time. The views never dispose it: call
/// [dispose] when the host lets it go.
final class PreparedDocument {
  /// The document of [text], in [format] when it is not HTML (fluffy_markdown's
  /// `MarkdownFormat`), styled by [textStyle] and then [styleSheet]. Nothing
  /// is built until [prepare] or a view asks.
  PreparedDocument({
    required String text,
    DocumentFormat? format,
    String styleSheet = '',
    TextStyle textStyle = const TextStyle(),
    FontResolver? fonts,
    DocumentImages? images,
  }) : _styleSheet = styleSheet,
       _textStyle = textStyle,
       source = _sourceOf(
         text,
         format,
         [TextStyleSheet.of(textStyle), styleSheet],
         fonts ?? HtmlDocumentView.sharedFonts,
         images,
       );

  static DocumentSource _sourceOf(
    String text,
    DocumentFormat? format,
    List<String> sheets,
    FontResolver fonts,
    DocumentImages? images,
  ) => DocumentSource(
    html: text,
    sheets: sheets,
    fonts: fonts,
    atoms: HtmlDocumentView.sharedAtoms,
    stylePool: HtmlDocumentView.sharedStyles,
    textStyles: HtmlDocumentView.textStylesFor(fonts),
    format: format,
    keepsRest: true,
    images: images,
  );

  /// What the views show; the document and what it keeps between them.
  final DocumentSource source;

  String _styleSheet;
  TextStyle _textStyle;

  /// The text shown, in [format].
  String get text => source.html;

  DocumentFormat? get format => source.format;

  /// Whether the document is built and styled.
  bool get isPrepared => source.isLoaded;

  /// Builds and styles the document now, unless it is, and with [width]
  /// lays it out that wide in a viewport [viewportHeight] tall, as a view
  /// that wide does, so the view's first frame only draws it. Nothing is
  /// done when what a view drew is kept at that width. Call it while no
  /// view shows the document, or let a [DocumentPreparer] call it while
  /// the app is idle.
  void prepare({double? width, double viewportHeight = 600}) {
    if (_disposed) return;
    if (width == null) {
      source.document;
      return;
    }
    if (source.rest case final rest? when rest.width == width) return;
    source.document.pump(width, viewportHeight);
  }

  /// Shows [text] in place of the text. When it starts as the text did, as
  /// a streamed reply grows, only the blocks from the first that changed
  /// are built, styled and laid out again. Build the view again after it.
  void update(String text) => source.update(text);

  /// Styles the document with [styleSheet] and [textStyle] in place of
  /// those it has, without building it again.
  void setStyle({String? styleSheet, TextStyle? textStyle}) {
    _styleSheet = styleSheet ?? _styleSheet;
    _textStyle = textStyle ?? _textStyle;
    source.setSheets([TextStyleSheet.of(_textStyle), _styleSheet]);
  }

  /// Lets the document go, keeping the text: the next view or [prepare]
  /// builds it again.
  void release() => source.release();

  var _disposed = false;

  /// Whether [dispose] was called.
  bool get isDisposed => _disposed;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    source.dispose();
  }
}
