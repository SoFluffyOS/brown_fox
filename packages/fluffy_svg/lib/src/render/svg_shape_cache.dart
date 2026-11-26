import 'dart:collection';
import 'dart:ui' as ui;

/// What shaping a run of text gave: each character's advance and the
/// ascent and descent of its line.
typedef SvgShape = ({List<double> advances, double ascent, double descent});

/// What a run of text is drawn with besides its string and style: the
/// letter spacing it adds and the paint of its glyphs.
typedef SvgInkKey = (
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

  static final LinkedHashMap<(String, int), SvgShape> _shapes = LinkedHashMap();

  /// The paragraphs by their text, each with the style and ink it was laid
  /// out in: a look-up hashes the string alone, whose hash the string
  /// keeps, and compares the rest, where a key of all three would be
  /// hashed whole at every look-up.
  static final Map<String, List<_KeptParagraph>> _paragraphs = {};

  /// The kept paragraphs, least recently used first, each hashed by its
  /// identity.
  static final LinkedHashSet<_KeptParagraph> _byUse = LinkedHashSet();

  /// A number for each text style, alike styles alike: kept on the style
  /// object, so a style a styler keeps is hashed once, not at every look-up.
  static final Expando<int> _ids = Expando();
  static final Map<ui.TextStyle, int> _idsByStyle = {};

  /// The number of [style] (see [_ids]).
  static int idOf(ui.TextStyle style) => _idOf(style);

  static int _idOf(ui.TextStyle style) =>
      _ids[style] ??= _idsByStyle.putIfAbsent(style, () => _idsByStyle.length);

  /// How many paragraphs are kept, for tests.
  static int get keptParagraphs => _byUse.length;

  /// The shape of [text] in [style], if kept.
  static SvgShape? shapeOf(String text, ui.TextStyle style) {
    final key = (text, _idOf(style));
    final known = _shapes.remove(key);
    if (known != null) _shapes[key] = known;
    return known;
  }

  static void keepShape(String text, ui.TextStyle style, SvgShape shape) {
    _shapes[(text, _idOf(style))] = shape;
    if (_shapes.length > maxShapes) _shapes.remove(_shapes.keys.first);
  }

  /// The paragraph [text] in [style] with [ink] is drawn with, if kept. It
  /// stays the cache's: callers draw it and never dispose it.
  static ui.Paragraph? paragraphOf(
    String text,
    ui.TextStyle style,
    SvgInkKey ink,
  ) {
    final kept = _paragraphs[text];
    if (kept == null) return null;
    final id = _idOf(style);
    for (final entry in kept) {
      if (!entry.matches(id, ink)) continue;
      _byUse
        ..remove(entry)
        ..add(entry);
      return entry.paragraph;
    }
    return null;
  }

  static void keepParagraph(
    String text,
    ui.TextStyle style,
    SvgInkKey ink,
    ui.Paragraph paragraph,
  ) {
    final entry = _KeptParagraph(text, _idOf(style), ink, paragraph);
    (_paragraphs[text] ??= []).add(entry);
    _byUse.add(entry);
    if (_byUse.length <= maxParagraphs) return;
    final oldest = _byUse.first;
    _byUse.remove(oldest);
    final kept = _paragraphs[oldest.text];
    kept?.remove(oldest);
    if (kept != null && kept.isEmpty) _paragraphs.remove(oldest.text);
    oldest.paragraph.dispose();
  }

  /// Forgets every shape and disposes every paragraph, as when the fonts
  /// changed.
  static void clear() {
    _shapes.clear();
    for (final entry in _byUse) {
      entry.paragraph.dispose();
    }
    _paragraphs.clear();
    _byUse.clear();
  }
}

/// A paragraph [SvgShapeCache] keeps: its text's style, by number, and the
/// ink it is drawn in.
final class _KeptParagraph {
  _KeptParagraph(this.text, this.styleId, this.ink, this.paragraph);

  final String text;
  final int styleId;
  final SvgInkKey ink;
  final ui.Paragraph paragraph;

  bool matches(int styleId, SvgInkKey ink) =>
      styleId == this.styleId &&
      ink.$1 == this.ink.$1 &&
      ink.$2 == this.ink.$2 &&
      ink.$3 == this.ink.$3 &&
      ink.$4 == this.ink.$4 &&
      ink.$5 == this.ink.$5;
}
