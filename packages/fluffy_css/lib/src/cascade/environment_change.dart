/// What a new media environment changes in the styles of a document.
enum EnvironmentChange {
  /// Nothing: no media rule flips and no computed value moves.
  none,

  /// Values computed from viewport units move, or rules whose subjects
  /// name a tag, id or class switch on or off: the elements those may
  /// restyle are flagged, and a restyle of the flagged elements brings the
  /// page up to date.
  flagged,

  /// The colour scheme moved, or a rule that switched reaches elements no
  /// name tells: every element is restyled.
  all,
}
