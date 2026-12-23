import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';

/// Apps show HTML with `FluffyHtml` of fluffy_html_view; this is the widget
/// under it.
void main() => runApp(
  const Directionality(
    textDirection: TextDirection.ltr,
    child: HtmlDocumentView(
      html: '<h1>Hello</h1><p>Some <b>bold</b> text.</p>',
      styleSheet: 'h1 { color: teal }',
    ),
  ),
);
