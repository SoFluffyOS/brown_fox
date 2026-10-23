/// What a parse found besides the tree: the nodes the CSS and script engines
/// process next, in document order.
final class HtmlParseResult {
  HtmlParseResult({
    required this.root,
    required this.bufferId,
    required this.styleNodes,
    required this.scriptNodes,
    required this.linkNodes,
    this.quirksMode = false,
  });

  /// The `#document` node.
  final int root;

  /// The source buffer the spans index into.
  final int bufferId;

  /// `<style>` elements; their text child's span is the stylesheet.
  final List<int> styleNodes;

  /// `<script>` elements, inline or with a `src` attribute.
  final List<int> scriptNodes;

  /// `<link>` elements, for `rel="stylesheet"`.
  final List<int> linkNodes;

  /// Whether the page has no modern doctype, so browsers lay it out with
  /// their old compatibility rules.
  final bool quirksMode;
}
