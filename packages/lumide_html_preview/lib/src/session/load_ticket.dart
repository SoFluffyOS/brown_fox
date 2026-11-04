/// One page load a session began: a [PageLoader] that brings the page in
/// itself hands it back with what it parsed, and the session drops what
/// comes back for a load that a newer one replaced.
final class LoadTicket {
  LoadTicket({
    required this.generation,
    required this.leavingIdle,
    this.resetScroll = false,
    this.scroll,
    this.key,
  });

  /// The session's reload count when the load began.
  final int generation;

  /// Whether the page on screen had nothing on its way when this load
  /// began, so it may be kept for back and forward when this one replaces
  /// it.
  final bool leavingIdle;

  /// Whether the page shows from the top, as a navigation wants.
  final bool resetScroll;

  /// Where to scroll once the page is tall enough, for a page restored from
  /// history.
  final double? scroll;

  /// What the host names the page by.
  final Object? key;
}
