import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';

/// The `alt` text a browser shows in the line for a picture that did not
/// load: an icon and the text after it, kept together as one box that moves
/// to the next line whole.
abstract final class BrokenAlt {
  /// Side of the icon before the text.
  static const double iconSize = 16;

  static final RegExp _asciiSpaces = RegExp('[ \t\n\r\f]+');
  static final RegExp _edgeSpaces = RegExp(r'^ | $');
  static final Map<(String, int), double> _widths = {};

  /// The text of the `alt` of [node]: only ASCII white space collapses, so
  /// a no-break space stays.
  static String textOf(LayoutEngine engine, int node) {
    final arena = engine.arena;
    return (arena.attribute(node, arena.atoms.intern('alt')) ?? '')
        .replaceAll(_asciiSpaces, ' ')
        .replaceAll(_edgeSpaces, '');
  }

  /// The style the text takes: that of the inline box around the picture,
  /// so it is tinted and underlined like the link it sits in.
  static ComputedStyle shownStyle(LayoutEngine engine, int node) {
    final parent = engine.arena.flatParent(node);
    return switch (parent == DocumentArena.noNode) {
      true => engine.style(node),
      false => engine.style(parent),
    };
  }

  /// The paragraph of [text] in [style], for measuring and drawing.
  static ui.Paragraph paragraph(
    LayoutEngine engine,
    String text,
    ComputedStyle style,
  ) =>
      (ui.ParagraphBuilder(
              ui.ParagraphStyle(textDirection: ui.TextDirection.ltr),
            )
            ..pushStyle(engine.text.textStyle(style))
            ..addText(text))
          .build()
        ..layout(const ui.ParagraphConstraints(width: double.infinity));

  /// How wide [text] is in [style], measured once per text and style.
  static double widthOf(
    LayoutEngine engine,
    String text,
    ComputedStyle style,
    int styleId,
  ) {
    final key = (text, styleId);
    if (_widths[key] case final known?) return known;
    final built = paragraph(engine, text, style);
    final width = built.maxIntrinsicWidth;
    built.dispose();
    if (_widths.length > 256) _widths.clear();
    return _widths[key] = width;
  }
}
