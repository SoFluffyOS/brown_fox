import 'dart:ui' as ui;

import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/src/document_view/document_source.dart';
import 'package:fluffy_render/src/document_view/html_document_view.dart';
import 'package:fluffy_render/src/document_view/text_style_sheet.dart';
import 'package:fluffy_render/src/paint/paint.dart';
import 'package:fluffy_render/src/text/text.dart';
import 'package:flutter/painting.dart';

/// Builds a page off screen once, as a [HtmlDocumentView] of the same
/// style builds it, so the first view that shows the same kinds of elements
/// finds their styles, fonts and code ready instead of making them in the
/// frame it first shows: a chat's first reply starting with a heading, a
/// table or a quote.
///
/// The page is made from the first half of [html], then updated to all of
/// it as a streamed reply is, laid out [width] wide, drawn into a picture
/// that is thrown away, and let go of.
abstract final class DocumentWarmUp {
  /// Warms the views that share [fonts] (the shared resolver when unset)
  /// and show text in [textStyle], the style the view's
  /// [DefaultTextStyle] merged with its own, with [styleSheet] over it.
  static void run({
    required String html,
    DocumentFormat? format,
    String styleSheet = '',
    TextStyle textStyle = const TextStyle(),
    FontResolver? fonts,
    double width = 600,
  }) {
    final resolver = fonts ?? HtmlDocumentView.sharedFonts;
    final half = html.lastIndexOf('\n', html.length ~/ 2);
    final source = DocumentSource(
      html: switch (half > 0) {
        true => html.substring(0, half + 1),
        false => html,
      },
      sheets: [TextStyleSheet.of(textStyle), styleSheet],
      fonts: resolver,
      atoms: HtmlDocumentView.sharedAtoms,
      stylePool: HtmlDocumentView.sharedStyles,
      textStyles: HtmlDocumentView.textStylesFor(resolver),
      format: format,
    );
    _draw(source, width);
    source.update(html);
    _draw(source, width);
    source.dispose();
  }

  static void _draw(DocumentSource source, double width) {
    final document = source.document..pump(width, 600);
    final painter = HtmlPainter(document, showScrollbars: false);
    final recorder = ui.PictureRecorder();
    painter.paint(
      ui.Canvas(recorder),
      ui.Rect.fromLTWH(0, 0, width, document.layout.documentHeight),
      scrollY: 0,
    );
    recorder.endRecording().dispose();
    painter.dispose();
  }
}
