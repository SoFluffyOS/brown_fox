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
    bool Function(int element, CounterScopes scopes)? marker,
  }) : _waiting = waiting,
       _marker = marker;

  final DocumentArena _arena;
  final ComputedStyle Function(int node) _styleOf;

  /// Gives the `::marker` of the list item [element] the text its content
  /// shows with the counters in [scopes]; whether that text changed.
  final bool Function(int element, CounterScopes scopes)? _marker;

  /// The counter every list item steps on, as Chrome counts it.
  static const String listItem = 'list-item';

  late final int _reversedAtom = _arena.atoms.intern('reversed');
  late final int _startAtom = _arena.atoms.intern('start');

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
      if (_arena.isElement(child) && !waits) _visit(child, parent);
      child = _arena.flatNextSibling(child);
    }
  }

  void _visit(int element, int parent) {
    final style = _styleOf(element);
    if (style.isDisplayNone) return;
    _apply(style, element: element, parent: parent);
    if (style.display == Kw.listItem) {
      if (_marker?.call(element, _scopes) ?? false) {
        changedBoxes.add(element);
        _changed = true;
      }
    }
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

  /// The counters [style] resets, increments and sets, in that order. For
  /// an [element] (not a generated box) of [parent], a list resets
  /// `list-item` and a list item steps it on unless their own properties
  /// name it, as Chrome's sheet has them do.
  void _apply(
    ComputedStyle style, {
    int element = DocumentArena.noNode,
    int parent = DocumentArena.noNode,
  }) {
    final resets = _entries(style, Prop.counterReset, 0);
    for (final entry in resets) {
      _scopes.reset(entry.name, entry.value);
    }
    if (element != DocumentArena.noNode && !_names(resets, listItem)) {
      switch (_arena.tagAtom[element]) {
        case Atoms.ol || Atoms.ul || Atoms.menu:
          _scopes.reset(listItem, _listStart(element));
      }
    }
    final increments = _entries(style, Prop.counterIncrement, 1);
    for (final entry in increments) {
      _scopes.increment(entry.name, entry.value);
    }
    final countsItem =
        element != DocumentArena.noNode && style.display == Kw.listItem;
    if (countsItem && !_names(increments, listItem)) {
      _scopes.increment(listItem, _itemStep(parent));
    }
    for (final entry in _entries(style, Prop.counterSet, 0)) {
      _scopes.set(entry.name, entry.value);
    }
  }

  static bool _names(List<CounterEntry> entries, String name) {
    for (final entry in entries) {
      if (entry.name == name) return true;
    }
    return false;
  }

  /// What `list-item` starts at in the list [element]: one before an `ol`'s
  /// `start`, 1 for a `reversed` one counting down, else 0.
  int _listStart(int element) {
    if (_arena.tagAtom[element] != Atoms.ol) return 0;
    final start = int.tryParse(_arena.attribute(element, _startAtom) ?? '');
    final reversed = _arena.attribute(element, _reversedAtom) != null;
    return switch ((start, reversed)) {
      (final value?, false) => value - 1,
      (final value?, true) => value + 1,
      (null, true) => 1,
      (null, false) => 0,
    };
  }

  /// How far a list item of [parent] steps `list-item`: down in a
  /// `reversed` `ol`.
  int _itemStep(int parent) {
    final reversed =
        parent != DocumentArena.noNode &&
        _arena.tagAtom[parent] == Atoms.ol &&
        _arena.attribute(parent, _reversedAtom) != null;
    return switch (reversed) {
      true => -1,
      false => 1,
    };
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
