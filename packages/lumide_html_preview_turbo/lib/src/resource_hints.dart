/// What a page tells the network layer to do ahead of time.
enum ResourceHintKind {
  /// `<link rel="dns-prefetch">`
  dnsPrefetch,

  /// `<link rel="preconnect">`
  preconnect,

  /// `<link rel="preload">` and `modulepreload`: needed by this page soon.
  preload,

  /// `<link rel="prefetch">`: probably needed by the next page.
  prefetch,
}

/// Receives the hints of a web page. A browser connects, resolves names and
/// fetches ahead on them; a host that does not care passes none.
abstract interface class ResourceHints {
  /// The `<link rel>` of [page] asked for [kind] on [target]. [destination]
  /// is the `as` attribute of a preload: `style`, `script`, `font`, `image`.
  void hint(
    Uri page,
    Uri target,
    ResourceHintKind kind, {
    String destination = 'empty',
  });

  /// The pointer is over a link on [page] that leads to [target].
  void linkHovered(Uri page, Uri target);
}
