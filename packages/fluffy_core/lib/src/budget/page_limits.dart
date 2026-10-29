/// The ceilings on what a page may make the engine build, in one place.
///
/// They are far above anything a real page reaches (the memory bench loads
/// every parity site against them), and far below what takes a machine
/// down: they exist so a page whose script or style sheet grows without
/// bound is stopped in moments instead of taking all the memory there is.
abstract final class PageLimits {
  /// Nodes a document may hold once script has been at it.
  static const int nodes = 1 << 23;

  /// Nodes one task of script (a script, an event handler, a timer) may add.
  static const int nodesPerTask = 1 << 22;

  /// Component values in one declaration's value.
  static const int cssTokensPerValue = 1 << 18;

  /// Rules in one style sheet, nested ones counted.
  static const int cssRulesPerSheet = 1 << 21;

  /// How deep rules nest inside rules.
  static const int cssNesting = 128;

  /// Characters of a value after its `var()` references are replaced.
  static const int cssSubstitutedChars = 1 << 20;

  /// Boxes one layout pass may lay out, at least.
  static const int layoutBlocksFloor = 1 << 21;

  /// Boxes one layout pass may lay out for each node of the document.
  static const int layoutBlocksPerNode = 32;

  /// Units of allocation one task of script may make: an array slot, a
  /// string character, a byte of a typed array, or a small object each count
  /// one unit or a few.
  static const int scriptAllocationUnits = 1 << 28;

  /// Most elements an array may hold. Chrome allows 2^32 - 1 of them by
  /// keeping a sparse array in a dictionary; here every slot exists, so a
  /// length past this, 512 MB of slots, is the same `Invalid array length`.
  static const int arrayLength = 1 << 26;

  /// Most characters a string may hold. Chrome's is 2^29 - 24 (about a
  /// gigabyte); a page that builds one past this is not a page.
  static const int stringLength = 1 << 27;
}
