import 'dart:collection';
import 'dart:ui' as ui;

/// What shaping a run of text gave: each character's advance and the
/// ascent and descent of its line.
typedef SvgShape = ({List<double> advances, double ascent, double descent});

/// What a run of text is drawn with besides its string and style: its
/// decoration lines and their colour, the letter spacing it adds and the
/// paint of its glyphs.
typedef SvgInkKey = (
  int lines,
  int decorationColor,
  double extraSpacing,
  int color,
  ui.PaintingStyle paintingStyle,
  double strokeWidth,
  ui.StrokeJoin strokeJoin,
);

/// Text shaped and laid out once for every picture that sets the same
/// string in the same style, in fonts that do not change: badges set the
/// same few words again and again. Both stores are bounded, least recently
/// used first out; the paragraphs are disposed as they leave.
final class SvgShapeCache {
  SvgShapeCache._();

  static const int maxShapes = 512;
  static const int maxParagraphs = 128;

  static final LinkedHashMap<(String, ui.TextStyle), SvgShape> _shapes =
      LinkedHashMap();
  static final LinkedHashMap<(String, ui.TextStyle, SvgInkKey), ui.Paragraph>
  _paragraphs = LinkedHashMap();

  /// How many paragraphs are kept, for tests.
  static int get keptParagraphs => _paragraphs.length;

  /// The shape of [text] in [style], if kept.
  static SvgShape? shapeOf(String text, ui.TextStyle style) {
    final key = (text, style);
    final known = _shapes.remove(key);
    if (known != null) _shapes[key] = known;
    return known;
  }

  static void keepShape(String text, ui.TextStyle style, SvgShape shape) {
    _shapes[(text, style)] = shape;
    if (_shapes.length > maxShapes) _shapes.remove(_shapes.keys.first);
  }

  /// The paragraph [text] in [style] with [ink] is drawn with, if kept. It
  /// stays the cache's: callers draw it and never dispose it.
  static ui.Paragraph? paragraphOf(
    String text,
    ui.TextStyle style,
    SvgInkKey ink,
  ) {
    final key = (text, style, ink);
    final known = _paragraphs.remove(key);
    if (known != null) _paragraphs[key] = known;
    return known;
  }

  static void keepParagraph(
    String text,
    ui.TextStyle style,
    SvgInkKey ink,
    ui.Paragraph paragraph,
  ) {
    _paragraphs[(text, style, ink)] = paragraph;
    if (_paragraphs.length <= maxParagraphs) return;
    final oldest = _paragraphs.keys.first;
    _paragraphs.remove(oldest)?.dispose();
  }

  /// Forgets every shape and disposes every paragraph, as when the fonts
  /// changed.
  static void clear() {
    _shapes.clear();
    for (final paragraph in _paragraphs.values) {
      paragraph.dispose();
    }
    _paragraphs.clear();
  }
}
