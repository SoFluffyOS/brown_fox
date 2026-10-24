import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/cascade/computed_style.dart';
import 'package:fluffy_css/src/cascade/counters.dart';
import 'package:fluffy_css/src/values/values.dart';

/// Walks the styled tree in order, keeping the counters of `counter-reset`,
/// `counter-increment` and `counter-set`, and writes the text of generated
/// boxes whose `content` shows a counter.
final class CounterPass {
  CounterPass(
    this._arena,
    this._styleOf,
    this._contentText, {
    bool Function(int node)? waiting,
  }) : _waiting = waiting;

  final DocumentArena _arena;
  final ComputedStyle Function(int node) _styleOf;

  /// Elements still waiting to be styled, which count nothing yet: they
  /// are below what shows, and counters run again once they are styled.
  final bool Function(int node)? _waiting;

  /// The text of [raw], a `content` value, for [element] with [scopes].
  final String Function(int element, String raw, CounterScopes scopes)
  _contentText;

  final Map<int, List<CounterEntry>> _parsed = {};
  final CounterScopes _scopes = CounterScopes();
  var _changed = false;

  /// The generated boxes the last [run] gave new text.
  final List<int> changedBoxes = [];

  /// Runs over the document and returns whether a generated box got new text.
  bool run() {
    _changed = false;
    changedBoxes.clear();
    _parsed.clear();
    _walkChildren(0);
    return _changed;
  }

  void _walkChildren(int parent) {
    var child = _arena.flatFirstChild(parent);
    while (child != DocumentArena.noNode) {
      final waits = _waiting?.call(child) ?? false;
      if (_arena.isElement(child) && !waits) _visit(child);
      child = _arena.flatNextSibling(child);
    }
  }

  void _visit(int element) {
    final style = _styleOf(element);
    if (style.isDisplayNone) return;
    _apply(style);
    _scopes.beginChildren();
    _visitPseudo(element, before: true);
    _walkChildren(element);
    _visitPseudo(element, before: false);
    _scopes.endChildren();
  }

  void _visitPseudo(int element, {required bool before}) {
    final box = _arena.pseudoOf(element, before: before);
    if (box == DocumentArena.noNode) return;
    final style = _styleOf(box);
    if (style.isDisplayNone) return;
    _apply(style);
    final atom = style.rawAtom(Prop.content);
    if (atom < 0) return;
    final raw = _arena.atoms.resolve(atom);
    if (!raw.contains('counter')) return;
    final text = _contentText(element, raw.trim(), _scopes);
    final content = _arena.firstChildIdx[box];
    if (content == DocumentArena.noNode) return;
    if (_arena.textOverrides[content] == text) return;
    _arena.textOverrides[content] = text;
    _arena.markDirty(box, DirtyFlags.layout | DirtyFlags.paint);
    changedBoxes.add(box);
    _changed = true;
  }

  void _apply(ComputedStyle style) {
    for (final entry in _entries(style, Prop.counterReset, 0)) {
      _scopes.reset(entry.name, entry.value);
    }
    for (final entry in _entries(style, Prop.counterSet, 0)) {
      _scopes.set(entry.name, entry.value);
    }
    for (final entry in _entries(style, Prop.counterIncrement, 1)) {
      _scopes.increment(entry.name, entry.value);
    }
  }

  List<CounterEntry> _entries(ComputedStyle style, int prop, int fallback) {
    final atom = style.rawAtom(prop);
    if (atom < 0) return const [];
    final key = atom * 3 + fallback;
    return _parsed[key] ??= parseCounterEntries(
      _arena.atoms.resolve(atom),
      fallback,
    );
  }
}
