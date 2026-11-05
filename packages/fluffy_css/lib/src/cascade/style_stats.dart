/// Counters of the work the cascade did, for tests and profiling.
final class StyleStats {
  int nodesStyled = 0;

  /// Rules tried because they were bucketed under the node's id, class or tag.
  int candidates = 0;

  /// Candidates that needed ancestors and reached the Bloom test.
  int ancestorChecked = 0;

  /// Candidates rejected by the Bloom test alone.
  int bloomRejected = 0;

  /// Candidates that went through full selector matching.
  int fullMatches = 0;

  int matched = 0;

  /// Chains of ancestors whose stable rules were worked out, not found
  /// remembered.
  int chainScans = 0;

  /// Elements that reused a style from an element with the same parent style
  /// and the same matched blocks, skipping declaration application.
  int styleShares = 0;

  /// Of the ancestor-dependent candidates that did not match, the share the
  /// Bloom test rejected without walking any ancestor.
  double get bloomRejectionRate {
    final failedMatches = fullMatchesWithAncestors - matchedWithAncestors;
    final failures = bloomRejected + failedMatches;
    if (failures <= 0) return 1;
    return bloomRejected / failures;
  }

  int fullMatchesWithAncestors = 0;
  int matchedWithAncestors = 0;

  /// Rules looked over to learn which elements styling may leave waiting
  /// and which may get generated boxes.
  int reachRules = 0;

  void reset() {
    nodesStyled = 0;
    candidates = 0;
    ancestorChecked = 0;
    bloomRejected = 0;
    fullMatches = 0;
    matched = 0;
    chainScans = 0;
    styleShares = 0;
    fullMatchesWithAncestors = 0;
    matchedWithAncestors = 0;
    reachRules = 0;
  }
}
