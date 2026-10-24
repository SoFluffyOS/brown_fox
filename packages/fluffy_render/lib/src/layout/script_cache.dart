import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/text/font_resolver.dart';

/// The numbers a paragraph's layout gave: the width it was laid out at, its
/// height and the baseline of its first line.
final class RunMetrics {
  const RunMetrics(this.layoutWidth, this.height, this.baseline);

  final double layoutWidth;
  final double height;
  final double baseline;
}

/// What shaping a paragraph taught, by script, so a page that says the same
/// thing in the same font many times shapes it once, whatever its colour or
/// decoration (see [ParagraphScript.shapesLike]). Only paragraphs made of
/// text alone are kept (see [ParagraphScript.isRepeatable]). Everything is
/// dropped when the fonts change, and when the cache has grown past its bound.
final class ScriptCache {
  ScriptCache(this._fonts);

  final FontResolver _fonts;
  final Map<int, List<_Entry>> _byHash = {};
  var _fontVersion = 0;
  var _count = 0;

  /// Entries kept before the lot is dropped.
  static const int _limit = 4096;

  /// Lookups that found their numbers, for tests and profiling.
  int hits = 0;

  /// Off, every paragraph is shaped; tests compare the two.
  bool enabled = true;

  /// The metrics of [script] laid out at [width], if known.
  RunMetrics? run(ParagraphScript script, double width) =>
      _find(script, width)?.metrics;

  void storeRun(ParagraphScript script, double width, RunMetrics metrics) =>
      _store(script, width, metrics, 0, 0);

  /// Min-content and max-content widths of [script], if known.
  (double, double)? measure(ParagraphScript script) {
    final entry = _find(script, _measureWidth);
    if (entry == null) return null;
    return (entry.minimum, entry.maximum);
  }

  void storeMeasure(ParagraphScript script, double minimum, double maximum) =>
      _store(script, _measureWidth, null, minimum, maximum);

  /// Marks the measuring entries, which have no width.
  static const double _measureWidth = -1;

  _Entry? _find(ParagraphScript script, double width) {
    if (!enabled) return null;
    if (_fontVersion != _fonts.version) clear();
    final bucket = _byHash[_key(script, width)];
    if (bucket == null) return null;
    for (final entry in bucket) {
      if (entry.width == width && entry.script.shapesLike(script)) {
        hits++;
        return entry;
      }
    }
    return null;
  }

  void _store(
    ParagraphScript script,
    double width,
    RunMetrics? metrics,
    double minimum,
    double maximum,
  ) {
    if (!enabled) return;
    if (_fontVersion != _fonts.version) clear();
    if (_count >= _limit) clear();
    (_byHash[_key(script, width)] ??= []).add(
      _Entry(script, width, metrics, minimum, maximum),
    );
    _count++;
  }

  static int _key(ParagraphScript script, double width) =>
      (script.shapeHash * 0x01000193) ^ width.hashCode;

  void clear() {
    _byHash.clear();
    _count = 0;
    _fontVersion = _fonts.version;
  }
}

final class _Entry {
  _Entry(this.script, this.width, this.metrics, this.minimum, this.maximum);

  final ParagraphScript script;
  final double width;
  final RunMetrics? metrics;
  final double minimum;
  final double maximum;
}
