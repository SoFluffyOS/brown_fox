/// A place in the page's text: a text node and an offset into the text
/// shown for it, whitespace collapsed as the paragraph holds it.
final class TextPoint {
  const TextPoint(this.node, this.offset);

  final int node;
  final int offset;

  @override
  bool operator ==(Object other) =>
      other is TextPoint && other.node == node && other.offset == offset;

  @override
  int get hashCode => Object.hash(node, offset);

  @override
  String toString() => 'TextPoint($node, $offset)';
}
