import 'package:fluffy_render/fluffy_render.dart';

/// Loads [html] with [css] appended as an author sheet, lays it out for a
/// viewport and returns the document. Ahem-friendly defaults: no body margin
/// and a 10px root font, so one character is 10px wide.
FluffyDocument layoutHtml(
  String html, {
  String css = '',
  double width = 400,
  double height = 600,
  bool resetBody = true,
}) {
  final document = FluffyDocument(
    fonts: FontResolver(
      sansSerif: 'Ahem',
      monospace: 'Ahem',
      serif: 'Ahem',
    ),
  );
  if (resetBody) {
    document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
  }
  if (css.isNotEmpty) document.extraSheets.add(css);
  document.loadString(html);
  document.pump(width, height);
  return document;
}
