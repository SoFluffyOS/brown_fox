import 'dart:collection';
import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/parsing/sheet_rebinder.dart';
import 'package:fluffy_css/src/parsing/stylesheet.dart';
import 'package:fluffy_css/src/parsing/stylesheet_parser.dart';

typedef _Layers = ({Map<String, int> paths, List<String> anonymous});

/// A sheet parsed once, as the document that last took it holds it, with
/// what another parser needs to take it over.
final class _CachedSheet {
  _CachedSheet(
    this.text,
    this.sheet,
    AtomTable atoms,
    this.firstOrder,
    this.layers,
  ) : table = WeakReference(atoms),
      _source = atoms,
      base = atoms.origin.base,
      baseLength = atoms.origin.length;

  final String text;
  StyleSheet sheet;
  int firstOrder;
  _Layers layers;

  /// The table [sheet]'s atoms are ids of, while it lives.
  WeakReference<AtomTable> table;

  /// That table, held only until the names the sheet uses are copied out,
  /// so a cached sheet does not keep a whole page's names alive.
  AtomTable? _source;

  /// The table the first one was copied from and how many names it had
  /// then: ids below that mean the same in every table copied from it.
  final AtomTable? base;
  final int baseLength;

  /// The atoms [sheet] uses past the seeded names, ascending, and their
  /// names, once copied out of the source table.
  List<int> usedAtoms = const [];
  List<String> usedNames = const [];

  /// How many leading ids mean the same name in the first table and [to].
  int prefixWith(AtomTable to) {
    final origin = to.origin;
    if (base != null && identical(origin.base, base)) {
      return math.min(baseLength, origin.length);
    }
    return Atoms.seed.length;
  }
}

/// Parsed stylesheets by their text, for every document of the process: a
/// page loaded again, another page of the same site or a second tab parses
/// a sheet it has seen once. A document whose names got the same ids, as a
/// page loaded again does, takes the parsed sheet as it is; another gets a
/// copy with its own atoms, which costs a fraction of parsing. Bounded by
/// the characters of the sheets kept; the least recently used go first.
final class SheetCache {
  SheetCache({this.maxChars = 8 * 1024 * 1024});

  /// The cache the documents of this process share.
  static final SheetCache shared = SheetCache();

  /// The cache the SVG documents shown on their own share: their sheets
  /// are read by [StyleSheetParser.svg], so they are kept apart from
  /// pages'.
  static final SheetCache svg = _ParseAgainCache();

  /// Characters of sheet text kept at most.
  final int maxChars;

  final LinkedHashMap<int, List<_CachedSheet>> _entries = LinkedHashMap();
  var _chars = 0;

  /// Sheets served from the cache, those served without a copy, and those
  /// parsed, for tests and profiling.
  int hits = 0;
  int reused = 0;
  int misses = 0;

  /// Characters of sheet text held now.
  int get chars => _chars;

  /// Drops every sheet.
  void clear() {
    _entries.clear();
    _chars = 0;
  }

  /// [css] parsed by [parser] with rule order starting at [firstOrder], as
  /// [StyleSheetParser.parse] gives it, from the cache when the same text
  /// was parsed before.
  StyleSheet parse(StyleSheetParser parser, String css, {int firstOrder = 0}) {
    final key = Object.hash(css.length, css.hashCode);
    final bucket = _entries.remove(key);
    if (bucket != null) {
      _entries[key] = bucket;
      for (final cached in bucket) {
        if (cached.text != css) continue;
        hits++;
        return _adopt(parser, cached, firstOrder);
      }
    }
    misses++;
    final sheet = parser.parse(css, firstOrder: firstOrder);
    if (css.length > maxChars ~/ 4) return sheet;
    final layers = parser.lastLayers;
    final cached = _CachedSheet(css, sheet, parser.atoms, firstOrder, (
      paths: Map.of(layers.paths),
      anonymous: List.of(layers.anonymous),
    ));
    (_entries[key] ??= []).add(cached);
    _chars += css.length;
    _trim();
    return sheet;
  }

  /// Whether [css] is parsed and kept.
  bool holds(String css) {
    final bucket = _entries[Object.hash(css.length, css.hashCode)];
    if (bucket == null) return false;
    for (final cached in bucket) {
      if (cached.text == css) return true;
    }
    return false;
  }

  /// The text kept equal to [css], or [css] when none is: a sheet read
  /// again is a new string of the same text, which a page that keeps it
  /// would hold beside the one kept here.
  String kept(String css) {
    final bucket = _entries[Object.hash(css.length, css.hashCode)];
    if (bucket == null) return css;
    for (final cached in bucket) {
      if (cached.text == css) return cached.text;
    }
    return css;
  }

  /// Keeps [sheet], parsed from [css] elsewhere with its atoms in [atoms]
  /// and its rules numbered from zero, as [parse] would have; the first
  /// document that parses [css] takes a copy with its own atoms.
  void keepParsed(
    String css,
    StyleSheet sheet,
    AtomTable atoms,
    ({Map<String, int> paths, List<String> anonymous}) layers,
  ) {
    if (holds(css) || css.length > maxChars ~/ 4) return;
    final cached = _CachedSheet(css, sheet, atoms, 0, (
      paths: Map.of(layers.paths),
      anonymous: List.of(layers.anonymous),
    ));
    (_entries[Object.hash(css.length, css.hashCode)] ??= []).add(cached);
    _chars += css.length;
    _trim();
  }

  StyleSheet _adopt(
    StyleSheetParser parser,
    _CachedSheet cached,
    int firstOrder,
  ) {
    final named = parser.nameLayers(
      cached.layers.paths,
      cached.layers.anonymous,
    );
    final layers = named.ids;
    final shift = firstOrder - cached.firstOrder;
    final layersKept = layers.entries.every(
      (entry) => entry.key == entry.value,
    );
    final to = parser.atoms;
    if (identical(cached.table.target, to)) {
      if (shift == 0 && layersKept) {
        reused++;
        return cached.sheet;
      }
      return _copy(cached.sheet, (id) => id, shift, layers);
    }
    final source = cached._source;
    final nameOf = <int, String>{
      for (var index = 0; index < cached.usedAtoms.length; index++)
        cached.usedAtoms[index]: cached.usedNames[index],
    };
    // Naming the atoms in the order the last table got them gives a page
    // loaded again the same ids, and then the sheet as it is.
    final mapped = <int, int>{};
    var same = source == null;
    for (final MapEntry(key: old, value: name) in nameOf.entries) {
      final here = to.intern(name);
      mapped[old] = here;
      if (here != old) same = false;
    }
    if (same && shift == 0 && layersKept) {
      reused++;
      cached.table = WeakReference(to);
      return cached.sheet;
    }
    final prefix = cached.prefixWith(to);
    final copy = _copy(
      cached.sheet,
      (id) {
        if (id < Atoms.seed.length) return id;
        if (mapped[id] case final known?) return known;
        final name = source?.resolve(id) ?? '';
        nameOf[id] = name;
        return mapped[id] = switch (id < prefix) {
          true => id,
          false => to.intern(name),
        };
      },
      shift,
      layers,
    );
    final byId = {
      for (final MapEntry(key: old, value: here) in mapped.entries)
        here: nameOf[old] ?? '',
    };
    final ascending = byId.keys.toList()..sort();
    cached
      ..sheet = copy
      ..table = WeakReference(to)
      ..firstOrder = firstOrder
      ..layers = named.layers
      ..usedAtoms = ascending
      ..usedNames = [for (final id in ascending) byId[id] ?? '']
      .._source = null;
    return copy;
  }

  static StyleSheet _copy(
    StyleSheet sheet,
    int Function(int atom) atom,
    int shift,
    Map<int, int> layers,
  ) =>
      SheetRebinder(atom: atom, orderShift: shift, layers: layers).sheet(sheet);

  void _trim() {
    while (_chars > maxChars && _entries.isNotEmpty) {
      final oldest = _entries.keys.first;
      final bucket = _entries.remove(oldest);
      for (final cached in bucket ?? const <_CachedSheet>[]) {
        _chars -= cached.text.length;
      }
    }
  }
}

/// A cache that parses a sheet again for a table other than the one it
/// was parsed against, where [SheetCache] copies it: the pictures of a
/// process share one table, so a copy is all but never wanted, and an app
/// that shows only pictures leaves the copying code out.
final class _ParseAgainCache extends SheetCache {
  @override
  StyleSheet _adopt(
    StyleSheetParser parser,
    _CachedSheet cached,
    int firstOrder,
  ) {
    final to = parser.atoms;
    final layers = cached.layers;
    final unmoved =
        identical(cached.table.target, to) &&
        firstOrder == cached.firstOrder &&
        layers.anonymous.isEmpty;
    if (unmoved) {
      final named = parser.nameLayers(layers.paths, layers.anonymous);
      if (named.ids.entries.every((entry) => entry.key == entry.value)) {
        reused++;
        return cached.sheet;
      }
    }
    final sheet = parser.parse(cached.text, firstOrder: firstOrder);
    final made = parser.lastLayers;
    cached
      ..sheet = sheet
      ..table = WeakReference(to)
      ..firstOrder = firstOrder
      ..layers = (paths: Map.of(made.paths), anonymous: List.of(made.anonymous))
      .._source = null;
    return sheet;
  }
}
