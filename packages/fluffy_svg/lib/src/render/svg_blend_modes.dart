import 'dart:ui' as ui;

/// The blend modes of `mix-blend-mode` and of `feBlend`'s `mode`, by name;
/// `normal` is none of them.
const Map<String, ui.BlendMode> svgBlendModes = {
  'multiply': ui.BlendMode.multiply,
  'screen': ui.BlendMode.screen,
  'overlay': ui.BlendMode.overlay,
  'darken': ui.BlendMode.darken,
  'lighten': ui.BlendMode.lighten,
  'color-dodge': ui.BlendMode.colorDodge,
  'color-burn': ui.BlendMode.colorBurn,
  'hard-light': ui.BlendMode.hardLight,
  'soft-light': ui.BlendMode.softLight,
  'difference': ui.BlendMode.difference,
  'exclusion': ui.BlendMode.exclusion,
  'hue': ui.BlendMode.hue,
  'saturation': ui.BlendMode.saturation,
  'color': ui.BlendMode.color,
  'luminosity': ui.BlendMode.luminosity,
  'plus-lighter': ui.BlendMode.plus,
};
