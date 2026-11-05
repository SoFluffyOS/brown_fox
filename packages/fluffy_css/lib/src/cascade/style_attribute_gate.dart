import 'package:fluffy_core/fluffy_core.dart';

/// Decides which `style` attributes apply, as a page's
/// Content-Security-Policy does under `style-src`. What script writes
/// through `element.style` always applies, as in browsers; the rest asks
/// [judge]. A text that is refused leaves the element with the style it
/// last had applied, as in browsers.
final class StyleAttributeGate {
  StyleAttributeGate(this._arena);

  final DocumentArena _arena;

  bool Function(int node, String text)? _judge;

  /// Whether the `style` attribute of [node], holding a text, applies. Unset,
  /// every one does and nothing is kept.
  bool Function(int node, String text)? get judge => _judge;

  set judge(bool Function(int node, String text)? value) {
    _judge = value;
    _arena.styleAttributeChanging = switch (value) {
      null => null,
      _ => _changing,
    };
  }

  /// The style text script last wrote through the CSSOM, by element.
  final Map<int, String> _written = {};

  /// The style text each element keeps while its attribute is refused.
  final Map<int, String> _kept = {};

  /// Forgets the elements from [first] on, which the document dropped
  /// ([DocumentArena.truncate]).
  void forgetFrom(int first) {
    _written.removeWhere((node, _) => node >= first);
    _kept.removeWhere((node, _) => node >= first);
  }

  /// Script set the `style` attribute of [node] to [text] through the
  /// CSSOM.
  void wroteByScript(int node, String text) {
    if (_judge == null) return;
    _written[node] = text;
  }

  /// The style text of [node] that applies, given its attribute [text]:
  /// the text itself when it is allowed, else the last text that applied,
  /// else none.
  String effective(int node, String text) {
    final decide = _judge;
    if (decide == null) return text;
    if (_written[node] == text || decide(node, text)) return text;
    return _kept[node] ?? '';
  }

  /// The attribute of [node] is about to become [next], or go away when it
  /// is `null`: what applies now is what stays if [next] is refused.
  void _changing(int node, String? next) {
    final current = _arena.attribute(node, Atoms.style);
    if (next == null || current == null) {
      _kept.remove(node);
      _written.remove(node);
      return;
    }
    final applied = effective(node, current);
    if (applied.isEmpty) {
      _kept.remove(node);
      return;
    }
    _kept[node] = applied;
  }
}
