/// What a new media environment changes in the styles of a document.
enum EnvironmentChange {
  /// Nothing: no media rule flips and no computed value moves.
  none,

  /// Only values computed from viewport units move; the elements holding
  /// them are flagged, and a restyle of the flagged elements brings the
  /// page up to date.
  viewportUnits,

  /// Rules apply that did not, or the colour scheme moved: every element
  /// is restyled.
  all,
}
