import 'dart:ui' as ui;

import 'package:fluffy_render/src/text/script_runs/script_runs.dart';

/// The middle dots Chrome shapes in a script run of their own. A middle dot
/// belongs to Latin, Greek, Han and a few other scripts, not to Hangul, so
/// between Hangul syllables, or beside Hangul with no letter of its scripts
/// after it, it takes the first script it names, which a CJK font has no
/// rules for: the font's language forms, as the narrow dot Korean asks of
/// Noto Sans CJK, are left out and the dot is drawn at its common width.
/// The text engine shapes it with the text around it, in that text's
/// script, and takes the language's form; these dots are set without it.
abstract final class MiddleDots {
  /// The style a dot is set in: no language forms.
  static final ui.TextStyle unlocalized = ui.TextStyle(
    fontFeatures: const [ui.FontFeature.disable('locl')],
  );

  /// Whether [text] holds a middle dot, to skip text with none.
  static bool holdsDot(String text) => text.contains('·');

  /// The offsets of the middle dots of [text] that Chrome shapes in a run
  /// of their own, beside runs of other scripts, with the spaces and marks
  /// of that run; a text of no script but the dot's is shaped in the
  /// language's own script, as Chrome does.
  static Set<int> ownRuns(String text) {
    final runs = ScriptRuns.of(text);
    if (runs.length < 2) return const {};
    final dots = <int>{};
    var start = 0;
    for (final (end, script) in runs) {
      final ownRun =
          script == UnicodeScripts.coptic &&
          text.substring(start, end).contains('\u00B7');
      if (ownRun) {
        for (var index = start; index < end; index++) {
          dots.add(index);
        }
      }
      start = end;
    }
    return dots;
  }
}
