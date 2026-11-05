import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/cascade/computed_style.dart';
import 'package:fluffy_css/src/parsing/parsing.dart';
import 'package:fluffy_css/src/values/values.dart';

/// Answers `@container` conditions from the sizes layout gave the containers.
///
/// Style runs before layout, so a container has no size the first time its
/// descendants are styled. That pass uses the viewport as a guess, and
/// [update] runs after layout: it compares what each condition saw with the
/// size layout settled on and queues a restyle of the container's subtree
/// only where an answer changed.
final class ContainerQueries {
  ContainerQueries(this._arena, this._styleOf, this._environment);

  final DocumentArena _arena;
  final ComputedStyle Function(int node) _styleOf;
  final MediaEnvironment Function() _environment;

  /// The width and height each queried container had when last judged. A
  /// height of `-1` is a block size the container does not report.
  final Map<int, (double, double)> _judged = {};

  /// Containers whose size some length in their subtree was resolved
  /// against, through `cqw`, `cqi` and their relatives.
  final Set<int> _measuredByUnits = {};

  /// Every query of every rule, to tell whether a size change matters.
  final List<ContainerQuery> _queries = [];
  var _laidOut = false;

  /// Whether any rule uses `@container`.
  bool get isEmpty => _queries.isEmpty;

  /// Forgets what was judged and takes the queries of [rules].
  /// Forgets the containers from [first] on, which the document dropped
  /// ([DocumentArena.truncate]).
  void forgetFrom(int first) {
    _judged.removeWhere((node, _) => node >= first);
    _measuredByUnits.removeWhere((node) => node >= first);
  }

  void reset(Iterable<StyleRule> rules) {
    _judged.clear();
    _measuredByUnits.clear();
    _queries.clear();
    final seen = Set<ContainerQuery>.identity();
    for (final rule in rules) {
      for (final query in rule.container) {
        if (seen.add(query)) _queries.add(query);
      }
    }
  }

  /// Whether every query of [queries] holds for [node], each against its
  /// nearest matching container.
  bool holds(List<ContainerQuery> queries, int node) {
    for (final query in queries) {
      final container = _nearest(node, query.name);
      if (container == DocumentArena.noNode) return false;
      final (width, height) = _judge(container);
      final prefersDark = _environment().prefersDark;
      if (!query.holds(width, height, prefersDark: prefersDark)) return false;
    }
    return true;
  }

  /// The content box of the container [node]'s container units measure, or
  /// `null` when [node] has none. A container that only reports its inline
  /// size has a negative height.
  (double, double)? sizeForUnits(int node) {
    final container = _nearest(node, '');
    if (container == DocumentArena.noNode) return null;
    _measuredByUnits.add(container);
    return _judge(container);
  }

  /// Compares the settled container sizes with those the styles were judged
  /// on, and queues the subtrees whose answers differ. Returns whether any
  /// was queued, so the caller restyles and lays out once more.
  bool update() {
    _laidOut = true;
    if (_judged.isEmpty) return false;
    var queued = false;
    for (final entry in _judged.entries.toList()) {
      final container = entry.key;
      if (container >= _arena.length || !_isContainer(_styleOf(container))) {
        _judged.remove(container);
        continue;
      }
      final now = _measure(container);
      final before = entry.value;
      if (now == before) continue;
      _judged[container] = now;
      final resized = (now.$1 - before.$1).abs() > 0.01;
      final unitsMoved = resized && _measuredByUnits.contains(container);
      if (!unitsMoved && !_answersDiffer(before, now)) continue;
      var child = _arena.flatFirstChild(container);
      while (child != DocumentArena.noNode) {
        _arena.markDirty(child, DirtyFlags.style);
        child = _arena.flatNextSibling(child);
      }
      queued = true;
    }
    return queued;
  }

  bool _answersDiffer((double, double) before, (double, double) now) {
    final prefersDark = _environment().prefersDark;
    for (final query in _queries) {
      final was = query.holds(before.$1, before.$2, prefersDark: prefersDark);
      if (was != query.holds(now.$1, now.$2, prefersDark: prefersDark)) {
        return true;
      }
    }
    return false;
  }

  (double, double) _judge(int container) {
    final known = _judged[container];
    if (known != null) return known;
    var size = _measure(container);
    final unlaid = size.$1 == 0 && size.$2 <= 0;
    if (unlaid && !_laidOut) {
      final environment = _environment();
      size = (environment.width, environment.height);
    }
    _judged[container] = size;
    return size;
  }

  /// The content box of [container], or a negative height when the container
  /// only reports its inline size.
  (double, double) _measure(int container) {
    final style = _styleOf(container);
    final boxes = _arena.layoutBoxes;
    final width =
        boxes[container * 4 + 2] -
        style.pxOf(Prop.paddingLeft) -
        style.pxOf(Prop.paddingRight) -
        style.pxOf(Prop.borderLeftWidth) -
        style.pxOf(Prop.borderRightWidth);
    final height =
        boxes[container * 4 + 3] -
        style.pxOf(Prop.paddingTop) -
        style.pxOf(Prop.paddingBottom) -
        style.pxOf(Prop.borderTopWidth) -
        style.pxOf(Prop.borderBottomWidth);
    return (
      width.clamp(0, double.infinity),
      switch (style.keywordOf(Prop.containerType) == Kw.size) {
        true => height.clamp(0, double.infinity),
        false => -1,
      },
    );
  }

  bool _isContainer(ComputedStyle style) {
    final type = style.keywordOf(Prop.containerType);
    return type == Kw.size || type == Kw.inlineSize;
  }

  /// The closest ancestor of [node] that is a container, and has [name] when
  /// one is asked for. A generated box may query its own element.
  int _nearest(int node, String name) {
    var cursor = switch (_arena.isPseudo(node)) {
      true => _arena.parentIdx[node],
      false => _arena.flatParent(node),
    };
    while (cursor != DocumentArena.noNode) {
      if (_arena.isElement(cursor) && _named(_styleOf(cursor), name)) {
        return cursor;
      }
      cursor = _arena.flatParent(cursor);
    }
    return DocumentArena.noNode;
  }

  bool _named(ComputedStyle style, String name) {
    if (!_isContainer(style)) return false;
    if (name.isEmpty) return true;
    final atom = style.rawAtom(Prop.containerName);
    if (atom < 0) return false;
    return _arena.atoms.resolve(atom).toLowerCase().split(' ').contains(name);
  }
}
