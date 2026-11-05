import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/cascade/computed_style.dart';
import 'package:fluffy_css/src/cascade/style_pool.dart';
import 'package:fluffy_css/src/parsing/parsing.dart';
import 'package:fluffy_css/src/values/values.dart';

/// Which colour scheme an element is in, which picks the light or dark side
/// of every system colour and `light-dark()` it uses.
///
/// An element that lists schemes in `color-scheme` is in the one it names,
/// or in the one the user prefers when it lists both. One that says
/// `normal` is in the scheme of the document: what `<meta
/// name="color-scheme">` asks for, or light. While
/// [MediaEnvironment.darkDefaults] holds the document is dark unless the
/// page chose its own colours, see [settle].
final class ColorSchemes {
  ColorSchemes({
    required this.arena,
    required this.pool,
    required MediaEnvironment Function() environment,
    required bool Function(int node) hasStyle,
  }) : _environment = environment,
       _hasStyle = hasStyle;

  /// The relative luminance a background must reach for dark text to read
  /// better on it than light text does.
  static const double _lightBackground = 0.18;

  /// What a browser paints under a page in a dark scheme.
  static const int darkCanvas = MediaEnvironment.defaultDarkCanvas;

  final DocumentArena arena;
  final StylePool pool;
  final MediaEnvironment Function() _environment;
  final bool Function(int node) _hasStyle;

  late final int _nameAtom = arena.atoms.intern('name');
  late final int _contentAtom = arena.atoms.intern('content');
  final Map<int, int> _bitsByAtom = {};
  var _metaBits = 0;
  var _metaVersion = -1;

  /// Whether the page, left to the user agent, is shown dark: the guess
  /// before the page's own colours are known.
  var _pageDark = true;

  /// The [ColorSchemeBits] of a `color-scheme` value of [kind] and [first].
  int bitsOf(int kind, double first) {
    if (kind != ValueKind.atom) return 0;
    final atom = first.toInt();
    return _bitsByAtom[atom] ??= ColorSchemeBits.bitsOf(
      arena.atoms.resolve(atom),
    );
  }

  int _bitsOfStyle(ComputedStyle style) =>
      bitsOf(style.kindOf(Prop.colorScheme), style.numberOf(Prop.colorScheme));

  /// Whether an element listing [bits] is in a dark scheme.
  bool isDark(int bits) => _resolve(bits, _defaultDark);

  /// Whether an element of [style] is in a dark scheme.
  bool styleIsDark(ComputedStyle style) => isDark(_bitsOfStyle(style));

  bool _resolve(int bits, bool normalIsDark) => switch (bits & 3) {
    0 => normalIsDark,
    3 => _environment().prefersDark,
    2 => true,
    _ => false,
  };

  /// Whether the document is dark where an element says `normal`.
  bool get _defaultDark => switch (_metaBits & 3) {
    0 => _environment().darkDefaults && _pageDark,
    _ => _resolve(_metaBits, false),
  };

  /// Takes the new user preferences in. Returns whether colours may differ.
  bool environmentChanged(MediaEnvironment before, int root) {
    final after = _environment();
    if (before.prefersDark == after.prefersDark &&
        before.darkDefaults == after.darkDefaults) {
      return false;
    }
    // The page's backgrounds are known from the styles it has, so a page
    // already shown does not go dark and back.
    _pageDark = pageWantsDark(root);
    return true;
  }

  /// Reads `<meta name="color-scheme">` again when the document changed.
  /// Returns whether what it asks for did.
  bool metaChanged(int root) {
    final version = arena.structureVersion * 1000003 + arena.attributeVersion;
    if (version == _metaVersion) return false;
    _metaVersion = version;
    final bits = _metaBitsOf(root);
    if (bits == _metaBits) return false;
    _metaBits = bits;
    return true;
  }

  int _metaBitsOf(int root) {
    if (root == DocumentArena.noNode) return 0;
    var head = arena.firstChildIdx[root];
    while (head != DocumentArena.noNode && arena.tagAtom[head] != Atoms.head) {
      head = arena.nextSiblingIdx[head];
    }
    if (head == DocumentArena.noNode) return 0;
    var child = arena.firstChildIdx[head];
    while (child != DocumentArena.noNode) {
      if (arena.tagAtom[child] == Atoms.meta &&
          arena.attribute(child, _nameAtom)?.toLowerCase() == 'color-scheme') {
        final content = arena.attribute(child, _contentAtom) ?? '';
        final normalized = ColorSchemeBits.normalize(content);
        return switch (normalized) {
          final value? => ColorSchemeBits.bitsOf(value),
          null => 0,
        };
      }
      child = arena.nextSiblingIdx[child];
    }
    return 0;
  }

  /// Decides whether the page is shown dark, from the styles it has now,
  /// while `darkDefaults` holds. Returns whether the answer changed, in
  /// which case every style that used a system colour is stale.
  bool settle(int root) {
    if (!_environment().darkDefaults) return false;
    final dark = pageWantsDark(root);
    if (dark == _pageDark) return false;
    _pageDark = dark;
    return _metaBits & 3 == 0;
  }

  /// Whether a page left to the user agent reads better with light text on
  /// dark than the other way round: it has not asked for a light scheme and
  /// has no background of its own that is light, on the root, the body or the
  /// first blocks in the body, which a page wraps itself in.
  bool pageWantsDark(int root) {
    if (root == DocumentArena.noNode || arena.length == 0) return true;
    if (!_hasStyle(root)) return true;
    final rootStyle = pool[arena.styleId[root]];
    if (_bitsOfStyle(rootStyle) & 3 == ColorSchemeBits.light) return false;
    var body = arena.firstChildIdx[root];
    while (body != DocumentArena.noNode && arena.tagAtom[body] != Atoms.body) {
      body = arena.nextSiblingIdx[body];
    }
    if (body != DocumentArena.noNode && _hasStyle(body)) {
      final bodyColor = pool[arena.styleId[body]].backgroundColor;
      if (bodyColor >> 24 != 0) return !_isLight(bodyColor);
    }
    final rootColor = rootStyle.backgroundColor;
    if (rootColor >> 24 != 0) return !_isLight(rootColor);
    if (body == DocumentArena.noNode) return true;
    var checked = 0;
    var child = arena.firstChildIdx[body];
    while (child != DocumentArena.noNode && checked < 2) {
      if (arena.isElement(child)) {
        if (!_hasStyle(child)) return true;
        final style = pool[arena.styleId[child]];
        if (_isBlockFlow(style)) {
          checked++;
          final color = style.backgroundColor;
          if (color >> 24 != 0 && _spansPage(style)) return !_isLight(color);
        }
      }
      child = arena.nextSiblingIdx[child];
    }
    return true;
  }

  bool _isBlockFlow(ComputedStyle style) =>
      !style.isOutOfFlow &&
      switch (style.display) {
        Kw.block || Kw.flex || Kw.grid || Kw.flowRoot || Kw.table => true,
        _ => false,
      };

  /// Whether a block is as wide as the page unless it is given a width that
  /// says otherwise; a narrower one is a card on the page, not its colour.
  bool _spansPage(ComputedStyle style) {
    if (style.kindOf(Prop.width) != ValueKind.length) return true;
    final percent = style.percentOf(Prop.width);
    final px = style.pxOf(Prop.width);
    final narrow = switch ((percent, px)) {
      (0, final pixels) => pixels < _environment().width * 0.9,
      (final share, 0) => share < 90,
      _ => false,
    };
    return !narrow;
  }

  static bool _isLight(int argb) {
    double channel(int shift) {
      final value = ((argb >> shift) & 0xFF) / 255;
      return switch (value <= 0.04045) {
        true => value / 12.92,
        false => math.pow((value + 0.055) / 1.055, 2.4).toDouble(),
      };
    }

    final luminance =
        0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0);
    return luminance >= _lightBackground;
  }

  /// What a browser paints under the page where the page paints nothing:
  /// the environment's dark canvas when the root is in a dark scheme, else
  /// nothing, for the host to show its own.
  int canvasColor(int root) => switch (rootIsDark(root)) {
    true => _environment().darkCanvas,
    false => 0,
  };

  /// Whether the root element is in a dark scheme.
  bool rootIsDark(int root) {
    if (root == DocumentArena.noNode || !_hasStyle(root)) return false;
    return isDark(_bitsOfStyle(pool[arena.styleId[root]]));
  }
}
