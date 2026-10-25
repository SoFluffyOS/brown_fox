import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';

/// Whether a scripted scroll animates.
extension ScriptedScrollBehavior on DomContext {
  /// Whether scrolling [box] with the `behavior` option [behavior] is smooth:
  /// `smooth` and `instant` say so, anything else follows the box's
  /// `scroll-behavior`, the root element's for the viewport ([box] `-1`).
  bool scrollsSmoothly(Object? behavior, int box) => switch (behavior) {
    'smooth' => true,
    'instant' => false,
    _ => _prefersSmooth(box),
  };

  bool _prefersSmooth(int box) {
    final styles = this.styles;
    final node = switch (box < 0) {
      true => documentElement(),
      false => box,
    };
    if (styles == null || node == DocumentArena.noNode) return false;
    if (node >= arena.length || !arena.isElement(node)) return false;
    return styles.styleOf(node).keywordOf(Prop.scrollBehavior) == Kw.smooth;
  }
}
