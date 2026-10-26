import 'dart:collection';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Recorded drawing of paragraphs, so a screenful of text that no longer
/// fits the paragraph pool is replayed instead of shaped again on every
/// frame. A picture keeps glyphs, not the shaping state, so it is far
/// smaller than the paragraph it came from. Least recently used goes first.
final class TextPictureCache {
  TextPictureCache({this.capacity = 1024, this.maxBytes = 24 * 1024 * 1024});

  final int capacity;

  /// Most memory the recorded pictures may take together.
  final int maxBytes;
  var _bytes = 0;
  final LinkedHashMap<int, ui.Picture> _pictures = LinkedHashMap();

  /// Where within a pixel each picture was recorded to start, and where
  /// within a pixel its lines' baselines fall, for drawing that depends on
  /// them.
  final Map<int, (double, Float64List?)> _within = {};

  /// Pictures currently held.
  int get length => _pictures.length;

  /// Bytes the held pictures report.
  int get bytes => _bytes;

  ui.Picture? operator [](int key) {
    final picture = _pictures.remove(key);
    if (picture == null) return null;
    _pictures[key] = picture;
    return picture;
  }

  /// The picture under [key] and how far down to draw it, to show what
  /// recording it again for [within] would: the same picture moved by a
  /// whole pixel serves as long as the lines' baselines round alike.
  (ui.Picture, double)? at(int key, double within) {
    final recorded = _within[key];
    if (recorded == null) return null;
    final (recordedWithin, phases) = recorded;
    final shift = switch (recordedWithin == within) {
      true => 0.0,
      false => switch (phases) {
        null => null,
        final known => shiftBetween(
          known,
          recordedWithin,
          within,
        ),
      },
    };
    if (shift == null) return null;
    final picture = this[key];
    if (picture == null) return null;
    return (picture, shift);
  }

  /// Keeps [picture] under [key], disposing what it replaces or evicts;
  /// [within] is where within a pixel it was recorded to start, and
  /// [phases] those of its lines' baselines, or `null` when it serves that
  /// place alone.
  void put(
    int key,
    ui.Picture picture, {
    double within = 0,
    Float64List? phases,
  }) {
    remove(key);
    _pictures[key] = picture;
    _within[key] = (within, phases);
    _bytes += picture.approximateBytesUsed;
    while (_pictures.length > 1 &&
        (_pictures.length > capacity || _bytes > maxBytes)) {
      remove(_pictures.keys.first);
    }
  }

  /// How far down a drawing made at [from] within a pixel moves to show
  /// what drawing at [to] would, or `null` when lines would round
  /// otherwise: by whole pixels while every baseline rounds alike, by the
  /// distance itself for a drawing without rounding ([phases] empty).
  static double? shiftBetween(Float64List phases, double from, double to) {
    if (phases.isEmpty) return to - from;
    final shift =
        (to + phases[0]).roundToDouble() - (from + phases[0]).roundToDouble();
    for (var index = 1; index < phases.length; index++) {
      final phase = phases[index];
      final moved =
          (to + phase).roundToDouble() - (from + phase).roundToDouble();
      if (moved != shift) return null;
    }
    return shift;
  }

  void remove(int key) {
    final picture = _pictures.remove(key);
    _within.remove(key);
    if (picture == null) return;
    _bytes -= picture.approximateBytesUsed;
    picture.dispose();
  }

  void clear() {
    for (final picture in _pictures.values) {
      picture.dispose();
    }
    _pictures.clear();
    _within.clear();
    _bytes = 0;
  }
}
