import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_svg/src/render/render.dart';

/// The styles the cascade gave the elements of standalone documents, kept
/// by where each element stands: its name, the attributes that can reach
/// its style, and the same of each of its ancestors, under the sheets of
/// the document. Without author rules an element's style follows from
/// those alone (the user-agent rules read names and a few attributes,
/// presentation attributes and `style` set the rest, and the parent's
/// style is the same for the same ancestors), so a document whose every
/// element stands where one styled before stood is styled without a
/// cascade, as icons of a set, which repeat the same root and the same
/// few kinds of shapes. So it is under sheets whose selectors read only
/// names, ids, classes, ancestors and states (see [remembersUnder]), with
/// ids and classes then told apart, as a badge that carries its own small
/// sheet.
final class SvgStyleMemo {
  SvgStyleMemo(this.atoms, this.pool)
    : _ignored = {for (final name in _geometry) atoms.intern(name)},
      _width = atoms.intern('width'),
      _height = atoms.intern('height'),
      _href = atoms.intern('href'),
      _xlinkHref = atoms.intern('xlink:href'),
      _dir = atoms.intern('dir'),
      _svg = atoms.intern('svg'),
      _id = atoms.intern('id'),
      _class = atoms.intern('class');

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
  final int _id;
  final int _class;

  /// What in a sheet may read more of an element than its path: siblings
  /// (`+`, `~` and the structural pseudo-classes), children (`:empty`,
  /// `:has`), attributes the path leaves out (`[`), and at-rules, which
  /// may ask about what the picture is drawn in.
  static final RegExp _beyondPath = RegExp(
    r'[+~\[@]|nth|first|last|only|empty|has\(|of-type',
    caseSensitive: false,
  );

  /// Whether elements styled under [sheets] can be remembered by where
  /// they stand.
  static bool remembersUnder(List<String> sheets) =>
      !sheets.any(_beyondPath.hasMatch);

  /// The places of documents' roots, by the author rules they are styled
  /// under.
  final Map<String, int> _roots = {};

  /// The places below a root, by a hash of what [_Place] holds: found
  /// without making a string of an element's attributes.
  final Map<int, List<int>> _byHash = {};
  final List<_Place?> _places = [];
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
  int get length => _styles.length;

  /// Gives every element and text of [arena], a freshly parsed document,
  /// the style an element in its place was given, under the author rules
  /// [scope] names and the document's own [sheets], and returns where the
  /// styles of the copies of its elements are kept. Returns `null`, having
  /// set some styles or none, when an element stands where none stood or
  /// the document is one the memo cannot speak for.
  SvgInstanceStyles? fill(
    DocumentArena arena,
    String scope, {
    List<String> sheets = const [],
  }) => _walk(arena, scope, sheets, false);

  /// Keeps the styles the cascade gave the elements of [arena] under
  /// [scope] and [sheets], and returns where the styles of the copies of
  /// its elements are kept.
  SvgInstanceStyles? learn(
    DocumentArena arena,
    String scope, {
    List<String> sheets = const [],
  }) {
    if (_styles.length > _maxPaths) {
      _roots.clear();
      _byHash.clear();
      _places.clear();
      _styles.clear();
      _instances.clear();
      _generation++;
    }
    return _walk(arena, scope, sheets, true);
  }

  _Instances? _walk(
    DocumentArena arena,
    String scope,
    List<String> sheets,
    bool learn,
  ) {
    if (!arena.isLinear || arena.length == 0) return null;
    if (!remembersUnder(sheets)) return null;
    final authored = sheets.isNotEmpty;
    final length = arena.length;
    final paths = Int32List(length);
    final root = _rootOf(switch (authored) {
      true => '$scope\u0000${sheets.join('\u0000')}',
      false => scope,
    }, learn);
    if (root < 0) return null;
    paths[0] = root;
    final names = <int>[];
    final texts = <String>[];
    final starts = <int>[];
    final ends = <int>[];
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
      names.clear();
      texts.clear();
      starts.clear();
      ends.clear();
      var hash = _mix(_mix(0x811C9DC5, paths[parent]), tag);
      for (
        var slot = arena.firstAttr[node];
        slot != DocumentArena.noNode;
        slot = arena.attrNext[slot]
      ) {
        final name = arena.attrName[slot];
        if (!_reaches(tag, name, authored)) continue;
        // The value as its span of the source where it stands there as
        // it reads, so finding a place makes no string.
        final start = arena.attrStart[slot];
        final end = start + arena.attrLength[slot];
        final plain = name != _dir && !arena.attrOverrides.containsKey(slot);
        final (text, from, to) = switch (arena.sourceOf(
          arena.attrBuffer[slot],
        )) {
          StringSourceText(:final text)
              when plain && !_hasReference(text, start, end) =>
            (text, start, end),
          _ => _whole(arena.attributeAt(slot)),
        };
        // `dir="auto"` takes its direction from the text.
        if (name == _dir && text.trim().toLowerCase() == 'auto') return null;
        names.add(name);
        texts.add(text);
        starts.add(from);
        ends.add(to);
        hash = _mix(hash, name);
        for (var index = from; index < to; index++) {
          hash = _mix(hash, text.codeUnitAt(index));
        }
        hash = _mix(hash, -1);
      }
      final path = _placeOf(
        hash,
        paths[parent],
        tag,
        names,
        texts,
        starts,
        ends,
        learn,
      );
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
  /// style: an `<svg>`'s size is a presentation attribute, a link's
  /// target makes it a `:link`, and author rules match ids and classes.
  bool _reaches(int tag, int name, bool authored) {
    if (authored && (name == _id || name == _class)) return true;
    if (name == _width || name == _height) return tag == _svg;
    if (name == _href || name == _xlinkHref) return tag == Atoms.a;
    return !_ignored.contains(name);
  }

  /// The place of a root under the rules [key] names, made when [learn],
  /// or -1.
  int _rootOf(String key, bool learn) {
    if (_roots[key] case final known?) return known;
    if (!learn) return -1;
    final id = _styles.length;
    _styles.add(pool.initialId);
    _places.add(null);
    return _roots[key] = id;
  }

  /// The place of an element named [tag] under the place [parent], whose
  /// attributes that reach its style are [names], each valued as the code
  /// units of the same entry of [texts] from [starts] to [ends]; made when
  /// [learn], or -1.
  int _placeOf(
    int hash,
    int parent,
    int tag,
    List<int> names,
    List<String> texts,
    List<int> starts,
    List<int> ends,
    bool learn,
  ) {
    final bucket = _byHash[hash];
    if (bucket != null) {
      for (final candidate in bucket) {
        final place = _places[candidate];
        if (place != null &&
            place.matches(parent, tag, names, texts, starts, ends)) {
          return candidate;
        }
      }
    }
    if (!learn) return -1;
    final id = _styles.length;
    _styles.add(pool.initialId);
    _places.add(
      _Place(parent, tag, Int32List.fromList(names), [
        for (var index = 0; index < names.length; index++)
          texts[index].substring(starts[index], ends[index]),
      ]),
    );
    (_byHash[hash] ??= []).add(id);
    return id;
  }

  static (String, int, int) _whole(String text) => (text, 0, text.length);

  /// Whether the source from [start] to [end] holds a character reference,
  /// which the value reads decoded.
  static bool _hasReference(String text, int start, int end) {
    for (var index = start; index < end; index++) {
      if (text.codeUnitAt(index) == 0x26) return true;
    }
    return false;
  }

  static int _mix(int hash, int value) =>
      ((hash ^ value) * 0x01000193) & 0x3FFFFFFF;
}

/// Where an element stands: the place of its parent, its name, and the
/// names and values of its attributes that reach its style.
final class _Place {
  _Place(this.parent, this.tag, this.names, this.values);

  final int parent;
  final int tag;
  final Int32List names;
  final List<String> values;

  /// Whether an element with these attributes stands here (see
  /// [SvgStyleMemo._placeOf]).
  bool matches(
    int parent,
    int tag,
    List<int> names,
    List<String> texts,
    List<int> starts,
    List<int> ends,
  ) {
    if (parent != this.parent || tag != this.tag) return false;
    if (names.length != this.names.length) return false;
    for (var index = 0; index < names.length; index++) {
      if (names[index] != this.names[index]) return false;
      final value = values[index];
      final text = texts[index];
      final start = starts[index];
      if (ends[index] - start != value.length) return false;
      for (var at = 0; at < value.length; at++) {
        if (text.codeUnitAt(start + at) != value.codeUnitAt(at)) return false;
      }
    }
    return true;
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
