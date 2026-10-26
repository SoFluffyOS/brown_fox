/// Decides which `style` attributes apply, as a page's
/// Content-Security-Policy does under `style-src`. What script writes
/// through `element.style` always applies, as in browsers; the rest asks
/// [judge].
final class StyleAttributeGate {
  /// Whether a `style` attribute holding a text applies. Unset, every one
  /// does and nothing is kept.
  bool Function(String text)? judge;

  /// The style text script last wrote through the CSSOM, by element.
  final Map<int, String> _written = {};

  /// Script set the `style` attribute of [node] to [text] through the
  /// CSSOM.
  void wroteByScript(int node, String text) {
    if (judge == null) return;
    _written[node] = text;
  }

  /// Whether the `style` attribute [text] of [node] applies.
  bool applies(int node, String text) {
    final decide = judge;
    if (decide == null) return true;
    if (_written[node] == text) return true;
    return decide(text);
  }
}
