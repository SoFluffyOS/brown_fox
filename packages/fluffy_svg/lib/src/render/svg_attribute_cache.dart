import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_svg/src/geometry/geometry.dart';

/// What the renderer reads from a document's attributes and tree alone (the
/// paths of `d`, `transform` attributes, what `href` names and whether a
/// `<use>` leads back to itself), worked out once and kept while the tree,
/// its attributes and its node count stay as they are: a page's script that
/// edits them moves the arena's versions on, and a page still being parsed
/// adds nodes.
final class SvgAttributeCache {
  SvgAttributeCache(this.arena);

  final DocumentArena arena;

  var _structure = -1;
  var _attributes = -1;
  var _length = -1;

  final Map<int, ui.Path> _paths = {};
  final Map<int, Affine?> _transforms = {};
  final Map<int, int> _references = {};
  final Map<int, bool> _cycles = {};
  final Map<int, (double, double, double, double)?> _viewBoxes = {};
  final Map<int, ((double, double)?, bool)> _aspects = {};

  /// Empties the cache when the document changed since it was filled.
  void _check() {
    final same =
        _structure == arena.structureVersion &&
        _attributes == arena.attributeVersion &&
        _length == arena.length;
    if (same) return;
    _structure = arena.structureVersion;
    _attributes = arena.attributeVersion;
    _length = arena.length;
    _paths.clear();
    _transforms.clear();
    _references.clear();
    _cycles.clear();
    _viewBoxes.clear();
    _aspects.clear();
  }

  /// The path of [node] made by [make], kept.
  ui.Path path(int node, ui.Path Function() make) {
    _check();
    return _paths[node] ??= make();
  }

  /// The transform [node]'s `transform` attribute gives, kept; `null` for
  /// one that gives none.
  Affine? transform(int node, Affine? Function() make) {
    _check();
    if (_transforms.containsKey(node)) return _transforms[node];
    return _transforms[node] = make();
  }

  /// The element [node] references, kept.
  int reference(int node, int Function() find) {
    _check();
    return _references[node] ??= find();
  }

  /// The `viewBox` of [node] read by [read], kept.
  (double, double, double, double)? viewBox(
    int node,
    (double, double, double, double)? Function() read,
  ) {
    _check();
    if (_viewBoxes.containsKey(node)) return _viewBoxes[node];
    return _viewBoxes[node] = read();
  }

  /// The `preserveAspectRatio` of [node] read by [read], kept.
  ((double, double)?, bool) aspect(
    int node,
    ((double, double)?, bool) Function() read,
  ) {
    _check();
    return _aspects[node] ??= read();
  }

  /// Whether the `<use>` [node] leads back to itself, kept.
  bool cycles(int node, bool Function() find) {
    _check();
    return _cycles[node] ??= find();
  }

  /// Whether the `<use>` [node] is known to lead to no cycle, as a search
  /// from another found on its way; read and kept by the search [cycles]
  /// runs, which found the cache current.
  bool knownAcyclic(int node) => _cycles[node] == false;

  /// Keeps that the `<use>` [node] leads to no cycle (see [knownAcyclic]).
  void noteAcyclic(int node) => _cycles[node] = false;
}
