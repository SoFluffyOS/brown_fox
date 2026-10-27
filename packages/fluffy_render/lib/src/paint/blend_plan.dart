import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';

/// Which boxes blend with what is behind them, and which stacking contexts
/// must hold their content apart so a blend inside them reaches no further.
/// A page that blends nothing pays one length comparison per box.
final class BlendPlan {
  BlendPlan(this.engine);

  final LayoutEngine engine;

  final Map<int, ui.BlendMode?> _modes = {};

  /// Per style id: 0 not looked at, 1 no blend, 2 blends.
  Uint8List _blending = Uint8List(0);
  var _scanned = 0;
  var _any = false;

  /// The blend mode `mix-blend-mode` gives [style], or `null` for `normal`.
  ui.BlendMode? modeOf(ComputedStyle style) {
    final atom = style.rawAtom(Prop.mixBlendMode);
    if (atom < 0) return null;
    return _modes.putIfAbsent(
      atom,
      () => parse(engine.arena.atoms.resolve(atom)),
    );
  }

  /// The blend mode named [value], or `null` for `normal` and a name that
  /// is none.
  static ui.BlendMode? parse(String value) =>
      switch (value.trim().toLowerCase()) {
        'multiply' => ui.BlendMode.multiply,
        'screen' => ui.BlendMode.screen,
        'overlay' => ui.BlendMode.overlay,
        'darken' => ui.BlendMode.darken,
        'lighten' => ui.BlendMode.lighten,
        'color-dodge' => ui.BlendMode.colorDodge,
        'color-burn' => ui.BlendMode.colorBurn,
        'hard-light' => ui.BlendMode.hardLight,
        'soft-light' => ui.BlendMode.softLight,
        'difference' => ui.BlendMode.difference,
        'exclusion' => ui.BlendMode.exclusion,
        'hue' => ui.BlendMode.hue,
        'saturation' => ui.BlendMode.saturation,
        'color' => ui.BlendMode.color,
        'luminosity' => ui.BlendMode.luminosity,
        'plus-lighter' => ui.BlendMode.plus,
        _ => null,
      };

  /// Whether any box of the page blends with its backdrop.
  bool get isUsed {
    final pool = engine.styles.pool;
    if (_scanned != pool.length) _scan(pool);
    return _any;
  }

  void _scan(StylePool pool) {
    if (_blending.length < pool.length) {
      _blending = Uint8List(pool.length + (pool.length >> 1) + 16)
        ..setRange(0, _blending.length, _blending);
    }
    for (var id = _scanned; id < pool.length; id++) {
      final blends = modeOf(pool[id]) != null;
      _blending[id] = switch (blends) {
        true => 2,
        false => 1,
      };
      if (blends) _any = true;
    }
    _scanned = pool.length;
  }

  /// Whether a box below [node] blends, which [node], when it makes a
  /// stacking context, has to keep from reaching what is behind [node].
  bool blendsInside(int node) {
    if (!isUsed) return false;
    final arena = engine.arena;
    final blending = _blending;
    bool blends(int below) {
      final id = arena.styleId[below];
      return id < blending.length && blending[id] == 2;
    }

    if (arena.isLinear && arena.shadow.isEmpty) {
      final end = node + arena.subtreeSize[node];
      for (var below = node + 1; below < end; below++) {
        if (blends(below)) return true;
      }
      return false;
    }
    for (final below in arena.descendants(node)) {
      if (blends(below)) return true;
    }
    return false;
  }
}
