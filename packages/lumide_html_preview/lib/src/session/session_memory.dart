/// What the caches of a page hold, in bytes where they count bytes, for
/// memory budgets and a host's own memory page.
final class SessionMemory {
  const SessionMemory({
    required this.nodes,
    required this.paragraphs,
    required this.textPictureBytes,
    required this.decodedImageBytes,
    required this.sharedImageBytes,
    required this.keptFileBytes,
  });

  /// Nodes of the document on screen.
  final int nodes;

  /// Shaped paragraphs alive in the pool.
  final int paragraphs;

  /// Recorded text kept so a screen of text is not shaped again.
  final int textPictureBytes;

  /// Pixels of the pictures this page decoded and keeps.
  final int decodedImageBytes;

  /// Pixels of the pictures kept for every page of the process.
  final int sharedImageBytes;

  /// Downloaded files kept for the page to read again.
  final int keptFileBytes;

  /// The bytes counted above.
  int get totalBytes =>
      textPictureBytes + decodedImageBytes + sharedImageBytes + keptFileBytes;
}
