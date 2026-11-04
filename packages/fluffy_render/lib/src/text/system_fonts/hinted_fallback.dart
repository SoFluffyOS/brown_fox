import 'package:fluffy_render/src/text/script_runs/script_runs.dart';

/// The faces Chrome draws the characters of a text with that none of its
/// own fonts has. In each run of one script it shapes the text with its
/// fonts, then asks the platform for a face for one character of what is
/// left, the hint, and shapes all that is left with that face, until
/// nothing is left or no new face comes. The hint is the first character,
/// unless what is left starts with characters of no script: then the first
/// after it that has one, or its block suggests one, up to the first of a
/// script of its own. So a lone 「 takes the face of 「 in the text's
/// language, and 「次 the face of 次.
abstract final class HintedFallback {
  /// The face of each code point of [text] none of its fonts has, by offset,
  /// for the code points one of the faces [faceFor] gives covers. [owned]
  /// tells the code points the text's own fonts draw and [covers] whether a
  /// face draws one.
  static Map<int, F> facesOf<F extends Object>(
    String text, {
    required bool Function(int codePoint) owned,
    required F? Function(int codePoint) faceFor,
    required bool Function(F face, int codePoint) covers,
  }) {
    final faces = <int, F>{};
    var from = 0;
    for (final (end, _) in ScriptRuns.of(text)) {
      _inRun(text, from, end, faces, owned, faceFor, covers);
      from = end;
    }
    return faces;
  }

  static void _inRun<F extends Object>(
    String text,
    int from,
    int to,
    Map<int, F> faces,
    bool Function(int codePoint) owned,
    F? Function(int codePoint) faceFor,
    bool Function(F face, int codePoint) covers,
  ) {
    var left = <(int, int)>[];
    for (var at = from; at < to;) {
      final (codePoint, units) = _codePointAt(text, at);
      if (!owned(codePoint)) left.add((at, codePoint));
      at += units;
    }
    final asked = <int>{};
    final tried = <F>{};
    while (left.isNotEmpty) {
      final hint = _hint(left);
      if (!asked.add(hint)) return;
      final face = faceFor(hint);
      if (face == null || !tried.add(face)) return;
      final still = <(int, int)>[];
      for (final (at, codePoint) in left) {
        if (covers(face, codePoint)) {
          faces[at] = face;
          continue;
        }
        still.add((at, codePoint));
      }
      left = still;
    }
  }

  /// The character Chrome asks a face for, of the code points [left] to
  /// draw, in order.
  static int _hint(List<(int, int)> left) {
    final hints = <int>[];
    for (final (_, codePoint) in left) {
      hints.add(codePoint);
      if (!UnicodeScripts.isCommonOrInherited(codePoint)) break;
    }
    for (var index = 1; index < hints.length; index++) {
      if (UnicodeScripts.hasLikelyScript(hints[index])) return hints[index];
    }
    return hints.first;
  }

  static (int, int) _codePointAt(String text, int index) {
    final unit = text.codeUnitAt(index);
    if (unit & 0xFC00 != 0xD800 || index + 1 >= text.length) return (unit, 1);
    final low = text.codeUnitAt(index + 1);
    if (low & 0xFC00 != 0xDC00) return (unit, 1);
    return (0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00), 2);
  }
}
