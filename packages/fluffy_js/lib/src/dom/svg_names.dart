import 'package:fluffy_core/fluffy_core.dart';

/// The mixed-case names of SVG elements and attributes, which the parser
/// reads in lower case as it reads every name: script sees them as the
/// HTML parser's adjustment of foreign content spells them (`viewBox`,
/// `linearGradient`), while the engine keeps comparing lower-case atoms.
abstract final class SvgNames {
  /// The spelling of the SVG element name [lower].
  static String element(String lower) => _elements[lower] ?? lower;

  /// The spelling of the attribute [lower] of an SVG element.
  static String attribute(String lower) => _attributes[lower] ?? lower;

  /// Whether [node] is an element of an `<svg>` tree: the `<svg>` itself or
  /// one under it, short of a `<foreignObject>` that holds HTML again.
  static bool inSvg(DocumentArena arena, int node) {
    final atoms = arena.atoms;
    final svg = atoms.lookup('svg');
    if (svg < 0) return false;
    final foreign = atoms.lookup('foreignobject');
    var cursor = node;
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      final tag = arena.tagAtom[cursor];
      if (tag == svg) return true;
      if (cursor != node && tag == foreign) return false;
      cursor = arena.parentIdx[cursor];
    }
    return false;
  }

  static final Map<String, String> _elements = {
    for (final name in const [
      'altGlyph',
      'altGlyphDef',
      'altGlyphItem',
      'animateColor',
      'animateMotion',
      'animateTransform',
      'clipPath',
      'feBlend',
      'feColorMatrix',
      'feComponentTransfer',
      'feComposite',
      'feConvolveMatrix',
      'feDiffuseLighting',
      'feDisplacementMap',
      'feDistantLight',
      'feDropShadow',
      'feFlood',
      'feFuncA',
      'feFuncB',
      'feFuncG',
      'feFuncR',
      'feGaussianBlur',
      'feImage',
      'feMerge',
      'feMergeNode',
      'feMorphology',
      'feOffset',
      'fePointLight',
      'feSpecularLighting',
      'feSpotLight',
      'feTile',
      'feTurbulence',
      'foreignObject',
      'glyphRef',
      'linearGradient',
      'radialGradient',
      'textPath',
    ])
      name.toLowerCase(): name,
  };

  static final Map<String, String> _attributes = {
    for (final name in const [
      'attributeName',
      'attributeType',
      'baseFrequency',
      'baseProfile',
      'calcMode',
      'clipPathUnits',
      'diffuseConstant',
      'edgeMode',
      'filterUnits',
      'glyphRef',
      'gradientTransform',
      'gradientUnits',
      'kernelMatrix',
      'kernelUnitLength',
      'keyPoints',
      'keySplines',
      'keyTimes',
      'lengthAdjust',
      'limitingConeAngle',
      'markerHeight',
      'markerUnits',
      'markerWidth',
      'maskContentUnits',
      'maskUnits',
      'numOctaves',
      'pathLength',
      'patternContentUnits',
      'patternTransform',
      'patternUnits',
      'pointsAtX',
      'pointsAtY',
      'pointsAtZ',
      'preserveAlpha',
      'preserveAspectRatio',
      'primitiveUnits',
      'refX',
      'refY',
      'repeatCount',
      'repeatDur',
      'requiredExtensions',
      'requiredFeatures',
      'specularConstant',
      'specularExponent',
      'spreadMethod',
      'startOffset',
      'stdDeviation',
      'stitchTiles',
      'surfaceScale',
      'systemLanguage',
      'tableValues',
      'targetX',
      'targetY',
      'textLength',
      'viewBox',
      'viewTarget',
      'xChannelSelector',
      'yChannelSelector',
      'zoomAndPan',
    ])
      name.toLowerCase(): name,
  };
}
