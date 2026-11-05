/// What a link reference definition gives the links that name it.
final class LinkDefinition {
  const LinkDefinition({
    required this.url,
    required this.title,
    required this.urlStart,
    required this.urlEnd,
    required this.titleStart,
    required this.titleEnd,
    required this.at,
  });

  /// The destination as a link's `href` holds it.
  final String url;

  /// The title, or `null` when the definition has none.
  final String? title;

  /// The source range of the destination as written, or `-1` when it is
  /// not one range of the source.
  final int urlStart;
  final int urlEnd;

  /// The source range of the title inside its quotes, or `-1`.
  final int titleStart;
  final int titleEnd;

  /// Where the definition starts in the source.
  final int at;

  @override
  bool operator ==(Object other) =>
      other is LinkDefinition && other.url == url && other.title == title;

  @override
  int get hashCode => Object.hash(url, title);
}
