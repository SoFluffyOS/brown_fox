import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/parsing/parsing.dart';
import 'package:fluffy_css/src/selectors/selectors.dart';

/// Decides whether a rule inside `@scope` applies to an element: some
/// ancestor-or-self is a scoping root the rule's selector matches against,
/// and no limit stands between that root and the element.
final class ScopeMatcher {
  ScopeMatcher(this._arena, this._matcher);

  final DocumentArena _arena;
  final SelectorMatcher _matcher;

  bool matches(ScopeRule scope, ComplexSelector selector, int node) {
    final saved = _matcher.scope;
    try {
      var root = node;
      while (root != DocumentArena.noNode) {
        if (_arena.isElement(root) && _isRoot(scope, root)) {
          _matcher.scope = root;
          if (_matcher.matches(selector, node) &&
              !_limited(scope, root, node)) {
            return true;
          }
        }
        root = _arena.parentIdx[root];
      }
      return false;
    } finally {
      _matcher.scope = saved;
    }
  }

  bool _isRoot(ScopeRule scope, int node) {
    for (final root in scope.roots) {
      if (_matcher.matches(root, node)) return true;
    }
    return false;
  }

  /// Whether [node], or an element between it and [root], matches a limit.
  bool _limited(ScopeRule scope, int root, int node) {
    if (scope.limits.isEmpty) return false;
    var cursor = node;
    while (cursor != root && cursor != DocumentArena.noNode) {
      for (final limit in scope.limits) {
        if (_arena.isElement(cursor) && _matcher.matches(limit, cursor)) {
          return true;
        }
      }
      cursor = _arena.parentIdx[cursor];
    }
    return false;
  }
}
