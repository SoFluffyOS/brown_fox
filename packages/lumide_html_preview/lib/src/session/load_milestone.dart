/// A point of a page load a host may want to know about.
enum LoadMilestone {
  /// The page is parsed and its files are requested.
  started,

  /// The files that hold back the first paint are in, or gave up: the page
  /// was styled and its scripts started.
  committed,

  /// The first frame with the page was painted.
  firstPaint,

  /// Every file the page asked for arrived and its scripts finished.
  settled,
}
