import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_svg/src/render/render.dart';

/// The styles the cascade gave the elements of standalone documents that
/// have no sheets of their own, kept by where each element stands: its
/// name, the attributes that can reach its style, and the same of each of
/// its ancestors. Without author rules an element's style follows from
/// those alone (the user-agent rules read names and a few attributes,
/// presentation attributes and `style` set the rest, and the parent's
/// style is the same for the same ancestors), so a document whose every
/// element stands where one styled before stood is styled without a
/// cascade, as icons of a set, which repeat the same root and the same
/// few kinds of shapes.
final class SvgStyleMemo {
  SvgStyleMemo(this.atoms, this.pool)
    : _ignored = {
        for (final name in _geometry) atoms.intern(name),
      },
      _width = atoms.intern('width'),
      _height = atoms.intern('height'),
      _href = atoms.intern('href'),
      _xlinkHref = atoms.intern('xlink:href'),
      _dir = atoms.intern('dir'),
      _svg = atoms.intern('svg');

  final AtomTable atoms;
  final StylePool pool;

  /// Attributes no user-agent rule reads and no presentation attribute is:
  /// the shapes' geometry and the names, which only author rules match,
  /// and of all attributes the ones that differ from one icon to the next.
  static const List<String> _geometry = [
    'd',
    'points',
    'x',
    'y',
    'x1',
    'y1',
    'x2',
    'y2',
    'cx',
    'cy',
    'r',
    'rx',
    'ry',
    'fx',
    'fy',
    'fr',
    'dx',
    'dy',
    'rotate',
    'viewbox',
    'preserveaspectratio',
    'transform',
    'gradienttransform',
    'gradientunits',
    'patterntransform',
    'patternunits',
    'patterncontentunits',
    'offset',
    'pathlength',
    'stddeviation',
    'id',
    'class',
    'xmlns',
    'xmlns:xlink',
    'version',
  ];

  final Set<int> _ignored;
  final int _width;
  final int _height;
  final int _href;
  final int _xlinkHref;
  final int _dir;
  final int _svg;

  final Map<String, int> _paths = {};
  final List<int> _styles = [];

  /// The styles of copies `<use>` shows, by the path of the element copied
  /// and the style it inherits there.
  final Map<int, int> _instances = {};

  /// Moves on each time the paths are dropped, so a document styled from
  /// those before no longer reads what new paths keep.
  var _generation = 0;

  /// Paths kept before the lot is dropped; a miss only runs the cascade.
  static const int _maxPaths = 1 << 14;

  /// How many places are kept; for tests.
  int get length => _paths.length;

  /// Gives every element and text of [arena], a freshly parsed document,
  /// the style an element in its place was given, under the author rules
  /// [scope] names, and returns where the styles of the copies of its
  /// elements are kept. Returns `null`, having set some styles or none,
  /// when an element stands where none stood or the document is one the
  /// memo cannot speak for.
  SvgInstanceStyles? fill(DocumentArena arena, String scope) =>
      _walk(arena, scope, false);

  /// Keeps the styles the cascade gave the elements of [arena], and
  /// returns where the styles of the copies of its elements are kept.
  SvgInstanceStyles? learn(DocumentArena arena, String scope) {
    if (_paths.length > _maxPaths) {
      _paths.clear();
      _styles.clear();
      _instances.clear();
      _generation++;
    }
    return _walk(arena, scope, true);
  }

  _Instances? _walk(DocumentArena arena, String scope, bool learn) {
    if (!arena.isLinear || arena.length == 0) return null;
    final length = arena.length;
    final paths = Int32List(length);
    final root = _pathOf(scope, learn);
    if (root < 0) return null;
    paths[0] = root;
    final key = StringBuffer();
    for (var node = 1; node < length; node++) {
      final parent = arena.parentIdx[node];
      if (parent < 0 || parent >= node) return null;
      final tag = arena.tagAtom[node];
      if (tag == Atoms.text) {
        if (learn) continue;
        arena.styleId[node] = switch (parent == 0) {
          true => pool.initialId,
          false => arena.styleId[parent],
        };
        continue;
      }
      if (!arena.isElement(node)) continue;
      // The root of an HTML document sets what `rem` reads for the
      // elements after it, which no path tells.
      if (tag == Atoms.html) return null;
      key
        ..clear()
        ..write(paths[parent])
        ..write('<')
        ..write(tag);
      for (
        var slot = arena.firstAttr[node];
        slot != DocumentArena.noNode;
        slot = arena.attrNext[slot]
      ) {
        final name = arena.attrName[slot];
        if (!_reaches(tag, name)) continue;
        final value = arena.attributeAt(slot);
        // `dir="auto"` takes its direction from the text.
        if (name == _dir && value.trim().toLowerCase() == 'auto') {
          return null;
        }
        key
          ..write(' ')
          ..write(name)
          ..write('=')
          ..write(value.length)
          ..write(':')
          ..write(value);
      }
      final path = _pathOf(key.toString(), learn);
      if (path < 0) return null;
      paths[node] = path;
      switch (learn) {
        case true:
          _styles[path] = arena.styleId[node];
        case false:
          arena.styleId[node] = _styles[path];
      }
    }
    return _Instances(this, paths, _generation);
  }

  /// Whether the attribute [name] of an element named [tag] can reach its
  /// style: an `<svg>`'s size is a presentation attribute, and a link's
  /// target makes it a `:link`.
  bool _reaches(int tag, int name) {
    if (name == _width || name == _height) return tag == _svg;
    if (name == _href || name == _xlinkHref) return tag == Atoms.a;
    return !_ignored.contains(name);
  }

  /// The path [key] names, made when [learn], or -1.
  int _pathOf(String key, bool learn) {
    if (_paths[key] case final known?) return known;
    if (!learn) return -1;
    _styles.add(pool.initialId);
    return _paths[key] = _styles.length - 1;
  }
}

/// The styles of the copies of one document's elements, kept in the memo
/// by the paths its elements stand at.
final class _Instances implements SvgInstanceStyles {
  _Instances(this._memo, this._paths, this._generation);

  final SvgStyleMemo _memo;
  final Int32List _paths;
  final int _generation;

  /// Where [node] and [parentStyleId] are kept, or -1 when the memo's
  /// paths are no longer the ones the document was styled by.
  int _key(int node, int parentStyleId) {
    final current = _memo._generation == _generation;
    if (!current || node <= 0 || node >= _paths.length) return -1;
    // Paths stay far under 2^21 and styles under 2^32: one integer holds
    // both, on the web too.
    return _paths[node] * 0x100000000 + parentStyleId;
  }

  @override
  int? styleOf(int node, int parentStyleId) {
    final key = _key(node, parentStyleId);
    if (key < 0) return null;
    return _memo._instances[key];
  }

  @override
  void keep(int node, int parentStyleId, int styleId) {
    final key = _key(node, parentStyleId);
    if (key < 0) return;
    _memo._instances[key] = styleId;
  }
}
