import 'package:fluffy_css/fluffy_css.dart';

/// Where a web font is in loading, as `FontFace.status` says.
enum FontLoadStatus {
  unloaded,
  loading,
  loaded,
  error;

  /// The name script reads.
  String get label => name;
}

/// One `@font-face` rule being fetched for the page.
final class FontLoad {
  FontLoad(this.face, this.key);

  final FontFaceRule face;

  /// What tells this rule from the page's others.
  final String key;

  FontLoadStatus status = FontLoadStatus.unloaded;

  /// When the request began on the page's [FontClock], or when the preload
  /// that it joined did.
  int startedAt = 0;

  /// Whether `optional` has already given up on the font: nothing had begun
  /// loading it when the page first needed it.
  bool isCold = false;

  /// Whether a `<link rel="preload">` had begun the fetch when the page
  /// first needed the font.
  bool isPreloaded = false;

  /// When the timer of the next change of period is due on the page's
  /// clock, or `null` with none set.
  int? dueAt;

  /// What the font resolver knows the face by in its family's font
  /// matching, or `null` for a `unicode-range` subset, a fallback of its
  /// family's main face that takes no part in it.
  int? matchedAs;

  /// Whether the face was given up on, which happens once.
  bool isGivenUp = false;

  /// Whether the font draws the page's text, not only fetched.
  bool isShown = false;

  /// Whether the font is held back by its block period: text set in it
  /// takes room but is not drawn.
  bool isBlocking = false;

  void Function()? cancelTimer;
}
