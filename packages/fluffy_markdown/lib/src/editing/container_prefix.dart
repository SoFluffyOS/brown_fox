import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_markdown/src/editing/list_marker.dart';
import 'package:fluffy_markdown/src/editing/markdown_tree.dart';

/// The Markdown a new line inside quotes and list items starts with to stay
/// inside them: `> ` for a quote, the width of its marker in spaces for a
/// list item.
final class ContainerPrefix {
  const ContainerPrefix(this.tree);

  final MarkdownTree tree;

  /// The prefix of a line that goes on inside [node] and what holds it.
  String within(int node) => _prefix(node);

  /// The prefix of a line inside what holds [node], [node] left out.
  String outside(int node) => _prefix(tree.parentOf(node));

  String _prefix(int from) {
    final parts = <String>[];
    for (
      var cursor = from;
      cursor != MarkdownTree.noNode;
      cursor = tree.parentOf(cursor)
    ) {
      if (!tree.isElement(cursor)) continue;
      final tag = tree.tagOf(cursor);
      if (tag == Atoms.blockquote) parts.add('> ');
      if (tag == Atoms.li) parts.add(' ' * (markerOf(cursor)?.width ?? 2));
    }
    return parts.reversed.join();
  }

  /// The marker of the list item [item].
  ListMarker? markerOf(int item) {
    final range = tree.rangeOf(item);
    if (range == null) return null;
    return ListMarker.read(tree.text, range.$1);
  }

  /// How far in from its line's start the marker of [item] stands.
  int markerColumn(int item) {
    final range = tree.rangeOf(item);
    if (range == null) return 0;
    return range.$1 - tree.lineStart(range.$1);
  }

  /// [prefix] for a line that shows nothing: without its trailing spaces.
  static String blank(String prefix) => prefix.trimRight();
}
