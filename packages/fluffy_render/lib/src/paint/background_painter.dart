import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/paint/blend_plan.dart';
import 'package:fluffy_render/src/paint/border_ring.dart';
import 'package:fluffy_render/src/paint/shader_cache.dart';
import 'package:fluffy_svg/fluffy_svg.dart';

/// Looks up a decoded image for a CSS `url()`, or `null` while it loads.
typedef ImageLookup = ui.Image? Function(String url);

/// Looks up a parsed SVG file for a CSS `url()`, or `null`.
typedef SvgLookup = SvgImage? Function(String url);

/// One stop of a gradient: a color and where it sits, as a fraction of the
/// gradient line and pixels added to it, or unset when both are `null`.
final class _Stop {
  _Stop(this.color);

  int color;
  double? fraction;
  double? pixels;

  /// The length of the stop when it is in units of the box painted, such
  /// as em or a container's, worked out for each box that draws it.
  CssValue? relative;
}

enum _Kind { none, url, linear, radial, conic }

/// How a background layer repeats along one axis.
enum _Tiling { once, repeat, space, round }

/// One `background-image` layer.
final class _Layer {
  _Layer(this.kind);

  final _Kind kind;
  String url = '';
  var repeating = false;
  final List<_Stop> stops = [];

  /// Linear: an angle in degrees, or a corner as `(sx, sy)` of `-1 | 1`.
  double angle = 180;
  (int, int)? corner;

  /// Radial and conic: shape and size keywords, and the center as two
  /// position tokens.
  var circle = false;
  var sizeKeyword = 'farthest-corner';
  List<String> explicitRadius = const [];
  List<String> center = const ['50%', '50%'];
  double from = 0;
}

/// Gradient stops ready for the engine, and how far past the ends of the
/// gradient line they reach.
final class _Resolved {
  _Resolved(this.colors, this.stops, this.lo, this.hi);

  final List<ui.Color> colors;
  final List<double> stops;
  final double lo;
  final double hi;
}

/// Painting that needs the parsed forms of `background-image`, `outline`
/// and the sizing properties around them. Each raw value is parsed once and
/// remembered by its atom.
final class BackgroundPainter {
  BackgroundPainter(this.atoms, {this.zeroAdvance, this.rootFontSize});

  /// The viewport where the page is drawn, the area a layer with
  /// `background-attachment: fixed` is placed and sized against.
  ui.Rect Function()? viewport;

  /// Clips [canvas] to the border box [clip] the layers are painted in: a
  /// square one on whole pixels of the screen, each edge on the nearest,
  /// as Chrome snaps a background's rects, so an image fills the same
  /// pixels as the color under it; rounded corners stay smooth.
  static void _clipLayers(ui.Canvas canvas, ui.RRect clip) {
    if (!clip.isRect || !_upright(canvas.getTransform())) {
      canvas.clipRRect(clip, doAntiAlias: true);
      return;
    }
    canvas.clipRect(_snapped(canvas, clip.outerRect), doAntiAlias: false);
  }

  static bool _upright(Float64List m) =>
      m[1].abs() < 1e-9 && m[4].abs() < 1e-9 && m[0] > 0 && m[5] > 0;

  /// [rect] with each edge on the nearest pixel of the screen [canvas]
  /// draws on, or as it is when the canvas is turned or skewed.
  static ui.Rect _snapped(ui.Canvas canvas, ui.Rect rect) {
    final m = canvas.getTransform();
    if (!_upright(m)) return rect;
    double snapX(double value) =>
        ((value * m[0] + m[12]).roundToDouble() - m[12]) / m[0];
    double snapY(double value) =>
        ((value * m[5] + m[13]).roundToDouble() - m[13]) / m[5];
    return ui.Rect.fromLTRB(
      snapX(rect.left),
      snapY(rect.top),
      snapX(rect.right),
      snapY(rect.bottom),
    );
  }

  final AtomTable atoms;

  /// The advance of `0` in the font of a style, what `ch` stands for.
  final double Function(ComputedStyle style)? zeroAdvance;

  /// The font size of the root element, what `rem` stands for.
  final double Function()? rootFontSize;

  // The units of the style whose layers are being drawn.
  double _em = 16;
  double _ch = 16 * defaultChEms;
  double _rem = 16;

  /// The width and height of the container a box takes `cqw` and `cqh`
  /// from, given the box: what places a gradient stop in those units.
  (double, double) Function(int node)? containerBasis;

  /// The box whose layers are being drawn, or -1 when no box was given.
  int _node = -1;

  /// Gradient shaders reused from frame to frame.
  final ShaderCache shaders = ShaderCache();

  final Map<int, List<_Layer>> _layerCache = {};
  final ui.Paint _paint = ui.Paint();

  // ───────────── parsing helpers ─────────────

  List<String> _commas(String text) {
    final parts = <String>[];
    var depth = 0;
    var start = 0;
    for (var index = 0; index < text.length; index++) {
      switch (text[index]) {
        case '(':
          depth++;
        case ')':
          depth--;
        case ',' when depth == 0:
          parts.add(text.substring(start, index).trim());
          start = index + 1;
      }
    }
    final tail = text.substring(start).trim();
    if (tail.isNotEmpty || parts.isNotEmpty) parts.add(tail);
    return parts;
  }

  List<String> _words(String text) => ValueParser.tokens(text);

  int? _color(String token, int current) {
    final lower = token.trim().toLowerCase();
    if (lower == 'currentcolor') return current;
    if (lower == 'transparent') return 0x00000000;
    return CssColor.parse(lower);
  }

  List<_Layer> _layersOf(int atom) {
    final cached = _layerCache[atom];
    if (cached != null) return cached;
    final text = atoms.resolve(atom).trim();
    final result = <_Layer>[];
    if (text.toLowerCase() != 'none') {
      for (final part in _commas(text)) {
        result.add(_parseLayer(part));
      }
    }
    return _layerCache[atom] = result;
  }

  /// The text of a quoted CSS string with its escapes undone: `\"` is a
  /// quote, as in the data URLs of icons written in double quotes.
  static String _unescaped(String text) {
    if (!text.contains(r'\')) return text;
    return text.replaceAllMapped(_escape, (match) {
      final hex = match.group(1);
      if (hex != null) {
        final code = int.parse(hex, radix: 16);
        return String.fromCharCode(switch (code == 0 || code > 0x10FFFF) {
          true => 0xFFFD,
          false => code,
        });
      }
      return match.group(2) ?? '';
    });
  }

  static final RegExp _escape = RegExp(r'\\(?:([0-9a-fA-F]{1,6})\s?|(.))');

  _Layer _parseLayer(String text) {
    final lower = text.toLowerCase();
    if (lower.startsWith('url(')) {
      var inner = text.substring(4, text.length - 1).trim();
      if (inner.length >= 2 &&
          (inner.startsWith('"') || inner.startsWith("'"))) {
        inner = _unescaped(inner.substring(1, inner.length - 1));
      }
      return _Layer(_Kind.url)..url = inner;
    }
    final open = text.indexOf('(');
    if (open < 0 || !text.endsWith(')')) return _Layer(_Kind.none);
    final prefixed = lower.startsWith('-webkit-');
    final name = lower.substring(switch (prefixed) {
      true => 8,
      false => 0,
    }, open);
    final args = _commas(text.substring(open + 1, text.length - 1));
    final repeating = name.startsWith('repeating-');
    final base = switch (repeating) {
      true => name.substring(10),
      false => name,
    };
    switch (base) {
      case 'linear-gradient':
        return _parseLinear(args, repeating, legacy: prefixed);
      case 'radial-gradient':
        return _parseRadial(args, repeating);
      case 'conic-gradient':
        return _parseConic(args);
    }
    return _Layer(_Kind.none);
  }

  void _readStops(_Layer layer, List<String> args) {
    for (final arg in args) {
      final words = _words(arg);
      if (words.isEmpty) continue;
      final color = _color(words.first, 0xFF000000);
      if (color == null) continue;
      final positions = words.skip(1).toList();
      if (positions.isEmpty) {
        layer.stops.add(_Stop(color));
        continue;
      }
      for (final position in positions) {
        final stop = _Stop(color);
        final lower = position.toLowerCase();
        if (lower.endsWith('%')) {
          stop.fraction =
              (double.tryParse(lower.substring(0, lower.length - 1)) ?? 0) /
              100;
        } else if (ValueParser.length(lower) case final value?) {
          // A calc() of a percentage and pixels sits at their sum.
          if (value.percent != 0) stop.fraction = value.percent / 100;
          stop.pixels = value.px;
          if (value.isRelative && value.math == null) stop.relative = value;
        } else if (lower.endsWith('deg')) {
          stop.fraction =
              (double.tryParse(lower.substring(0, lower.length - 3)) ?? 0) /
              360;
        }
        layer.stops.add(stop);
      }
    }
  }

  /// [legacy] is the `-webkit-` spelling: angles count counter-clockwise from
  /// east and bare side keywords name where the gradient starts.
  _Layer _parseLinear(
    List<String> args,
    bool repeating, {
    bool legacy = false,
  }) {
    final layer = _Layer(_Kind.linear)..repeating = repeating;
    var rest = args;
    if (args.isNotEmpty) {
      var first = args.first.toLowerCase().trim();
      final bareSides = RegExp(
        r'^(left|right|top|bottom)(\s+(left|right|top|bottom))?$',
      );
      if (legacy && bareSides.hasMatch(first)) {
        first = 'to ${first.split(RegExp(r'\s+')).map(_opposite).join(' ')}';
      }
      if (first.startsWith('to ')) {
        final words = first.substring(3).split(RegExp(r'\s+'));
        var sx = 0;
        var sy = 0;
        for (final word in words) {
          switch (word) {
            case 'left':
              sx = -1;
            case 'right':
              sx = 1;
            case 'top':
              sy = -1;
            case 'bottom':
              sy = 1;
          }
        }
        if (sx != 0 && sy != 0) {
          layer.corner = (sx, sy);
        } else {
          layer.angle = switch ((sx, sy)) {
            (0, -1) => 0,
            (1, 0) => 90,
            (0, 1) => 180,
            (-1, 0) => 270,
            _ => 180,
          };
        }
        rest = args.sublist(1);
      } else if (RegExp(r'^[+-]?[\d.]+(deg|grad|rad|turn)$').hasMatch(first)) {
        final angle = _angle(first);
        layer.angle = switch (legacy) {
          true => (450 - angle) % 360,
          false => angle,
        };
        rest = args.sublist(1);
      }
    }
    _readStops(layer, rest);
    return layer;
  }

  static String _opposite(String side) => switch (side) {
    'left' => 'right',
    'right' => 'left',
    'top' => 'bottom',
    _ => 'top',
  };

  double _angle(String text) {
    final number = double.tryParse(
      text.replaceAll(RegExp(r'[a-z]+$'), ''),
    );
    if (number == null) return 180;
    if (text.endsWith('grad')) return number * 0.9;
    if (text.endsWith('rad')) return number * 180 / math.pi;
    if (text.endsWith('turn')) return number * 360;
    return number;
  }

  _Layer _parseRadial(List<String> args, bool repeating) {
    final layer = _Layer(_Kind.radial)..repeating = repeating;
    var rest = args;
    if (args.isNotEmpty) {
      final first = args.first.toLowerCase().trim();
      final looksLikeSetup =
          first.startsWith('circle') ||
          first.startsWith('ellipse') ||
          first.contains(' at ') ||
          first.startsWith('at ') ||
          first.startsWith('closest-') ||
          first.startsWith('farthest-') ||
          RegExp(r'^[\d.]+(px|%|em|rem)').hasMatch(first);
      if (looksLikeSetup) {
        rest = args.sublist(1);
        var shape = first;
        final at = first.indexOf('at ');
        if (at >= 0) {
          layer.center = _words(first.substring(at + 3));
          shape = first.substring(0, at);
        }
        for (final word in _words(shape)) {
          switch (word) {
            case 'circle':
              layer.circle = true;
            case 'ellipse':
              layer.circle = false;
            case 'closest-side' ||
                'closest-corner' ||
                'farthest-side' ||
                'farthest-corner':
              layer.sizeKeyword = word;
            default:
              layer.explicitRadius = [...layer.explicitRadius, word];
          }
        }
        if (layer.explicitRadius.length == 1) layer.circle = true;
      }
    }
    _readStops(layer, rest);
    return layer;
  }

  _Layer _parseConic(List<String> args) {
    final layer = _Layer(_Kind.conic);
    var rest = args;
    if (args.isNotEmpty) {
      final first = args.first.toLowerCase().trim();
      if (first.startsWith('from ') ||
          first.contains(' at ') ||
          first.startsWith('at ')) {
        rest = args.sublist(1);
        final fromMatch = RegExp(
          r'from\s+([+-]?[\d.]+[a-z]+)',
        ).firstMatch(first);
        final fromText = fromMatch?.group(1);
        if (fromText != null) layer.from = _angle(fromText);
        final at = first.indexOf('at ');
        if (at >= 0) layer.center = _words(first.substring(at + 3));
      }
    }
    _readStops(layer, rest);
    return layer;
  }

  /// [box] grown by [amount] for an outline: a rounded corner grows with
  /// it, a square one stays square, as in Chrome.
  ui.RRect _grow(ui.RRect box, double amount) {
    if (amount == 0) return box;
    double radius(double value) => switch (value > 0) {
      true => math.max(0, value + amount),
      false => 0,
    };
    final rect = box.outerRect.inflate(amount);
    if (rect.width <= 0 || rect.height <= 0) {
      return ui.RRect.fromRectAndRadius(
        ui.Rect.fromCenter(center: rect.center, width: 0, height: 0),
        ui.Radius.zero,
      );
    }
    return ui.RRect.fromRectAndCorners(
      rect,
      topLeft: ui.Radius.elliptical(
        radius(box.tlRadiusX),
        radius(box.tlRadiusY),
      ),
      topRight: ui.Radius.elliptical(
        radius(box.trRadiusX),
        radius(box.trRadiusY),
      ),
      bottomRight: ui.Radius.elliptical(
        radius(box.brRadiusX),
        radius(box.brRadiusY),
      ),
      bottomLeft: ui.Radius.elliptical(
        radius(box.blRadiusX),
        radius(box.blRadiusY),
      ),
    );
  }

  // ───────────── outline ─────────────

  /// Draws the outline of [style] round [box], on a device [scale] pixels
  /// to the pixel.
  void paintOutline(
    ui.Canvas canvas,
    ComputedStyle style,
    ui.RRect box, {
    double scale = 1,
  }) {
    final lineStyle = style.keywordOf(Prop.outlineStyle);
    if (lineStyle == Kw.none || lineStyle == Kw.hidden) return;
    final width = style.pxOf(Prop.outlineWidth);
    if (width <= 0) return;
    var color = style.numberOf(Prop.outlineColor).toInt();
    if (style.kindOf(Prop.outlineColor) == ValueKind.currentColor) {
      color = style.color;
    }
    final offset = style.pxOf(Prop.outlineOffset);
    final inner = _grow(box, offset);
    final outer = _grow(box, offset + width);
    final drawnSolid = lineStyle == Kw.solid || lineStyle == Kw.auto;
    if (!drawnSolid) {
      BorderRing.paint(
        canvas,
        outer,
        [width, width, width, width],
        [lineStyle, lineStyle, lineStyle, lineStyle],
        [color, color, color, color],
        scale: scale,
      );
      return;
    }
    _paint
      ..color = ui.Color(color)
      ..maskFilter = null;
    canvas.drawDRRect(outer, inner, _paint);
  }

  // ───────────── background images ─────────────

  /// The box the background color of [style] fills, the clip of its last
  /// layer: the border box [border], or its [padding] or [content] box.
  ui.RRect colorBox(
    ComputedStyle style,
    ui.RRect border,
    ui.RRect padding,
    ui.RRect content,
  ) {
    final clips = _perLayer(style.rawAtom(Prop.backgroundClip));
    if (clips.isEmpty) return border;
    final image = style.rawAtom(Prop.backgroundImage);
    final layers = switch (image < 0) {
      true => 1,
      false => math.max(1, _layersOf(image).length),
    };
    return _clipBox(_at(clips, layers - 1, 'border-box'), padding, content) ??
        border;
  }

  /// The box `background-clip` [keyword] names, or `null` for the border
  /// box, which the layers are clipped to anyway.
  static ui.RRect? _clipBox(
    String keyword,
    ui.RRect? padding,
    ui.RRect? content,
  ) => switch (keyword) {
    'padding-box' => padding,
    'content-box' => content ?? padding,
    _ => null,
  };

  /// Whether [style] has any `background-image` to draw.
  bool hasImages(ComputedStyle style) {
    final atom = style.rawAtom(Prop.backgroundImage);
    if (atom < 0) return false;
    return _layersOf(atom).any((layer) => layer.kind != _Kind.none);
  }

  /// Paints the `background-image` layers of [style] inside the padding box
  /// [origin], clipped to the border box [clip], last layer first.
  ///
  /// A layer with `background-attachment: fixed` is placed against the
  /// viewport, unless [fixedScrolls]: in a transformed box Chrome places it
  /// against the box, as `scroll` does. A layer whose `background-clip` is
  /// `padding-box` or `content-box` is clipped to [paddingBox] or
  /// [contentBox] as well, and one whose `background-origin` is
  /// `border-box` or `content-box` is placed against [clip] or
  /// [contentBox] instead, where they are given. Gradient stops in a
  /// container's units take it from [node]'s. A layer with
  /// `background-attachment: local` in a scroller is placed against
  /// [scrollArea], the padding box of all the scroller scrolls moved by its
  /// scroll offset, as its content is, and kept inside the padding box.
  void paintImages(
    ui.Canvas canvas,
    ComputedStyle style,
    ui.RRect clip,
    ui.Rect origin,
    ImageLookup lookup,
    SvgLookup svgLookup, {
    bool fixedScrolls = false,
    ui.RRect? paddingBox,
    ui.RRect? contentBox,
    ui.Rect? scrollArea,
    int node = -1,
  }) {
    _node = node;
    _paintLayers(
      canvas,
      style,
      clip,
      origin,
      lookup,
      svgLookup,
      Prop.backgroundImage,
      Prop.backgroundSize,
      Prop.backgroundPosition,
      Prop.backgroundRepeat,
      blendProp: Prop.backgroundBlendMode,
      fixedScrolls: fixedScrolls,
      paddingBox: paddingBox,
      contentBox: contentBox,
      scrollArea: scrollArea,
    );
    _node = -1;
  }

  /// Whether a layer of [style] has `background-attachment: local`.
  bool hasLocalLayer(ComputedStyle style) {
    final atom = style.rawAtom(Prop.backgroundAttachment);
    if (atom < 0) return false;
    return _perLayer(atom).contains('local');
  }

  /// Whether a layer of [style] has `background-attachment: fixed`.
  bool hasFixedLayer(ComputedStyle style) {
    final atom = style.rawAtom(Prop.backgroundAttachment);
    if (atom < 0) return false;
    return _perLayer(atom).contains('fixed');
  }

  final Map<int, List<ui.BlendMode?>> _blendModes = {};

  List<ui.BlendMode?> _modesOf(int atom) => _blendModes.putIfAbsent(
    atom,
    () => [
      for (final word in _commas(atoms.resolve(atom))) BlendPlan.parse(word),
    ],
  );

  /// Whether a background image of [style] blends with the layers under it,
  /// which then have to be drawn apart from what is behind the box.
  bool blendsLayers(ComputedStyle style) {
    final atom = style.rawAtom(Prop.backgroundBlendMode);
    if (atom < 0) return false;
    return _modesOf(atom).any((mode) => mode != null);
  }

  /// Whether [style] has a `mask-image` to apply.
  bool hasMask(ComputedStyle style) {
    final atom = style.rawAtom(Prop.maskImage);
    if (atom < 0) return false;
    return _layersOf(atom).any((layer) => layer.kind != _Kind.none);
  }

  /// Draws the mask layers into the current layer with `dstIn`, so only what
  /// the mask covers stays visible: each placed against and clipped to the
  /// border box, or the [paddingBox] or [contentBox] `mask-origin` and
  /// `mask-clip` name, and combined with the layers under it as
  /// `mask-composite` says.
  void paintMask(
    ui.Canvas canvas,
    ComputedStyle style,
    ui.RRect box,
    ImageLookup lookup,
    SvgLookup svgLookup, {
    ui.RRect? paddingBox,
    ui.RRect? contentBox,
  }) {
    canvas.saveLayer(box.outerRect, ui.Paint()..blendMode = ui.BlendMode.dstIn);
    _paintLayers(
      canvas,
      style,
      box,
      box.outerRect,
      lookup,
      svgLookup,
      Prop.maskImage,
      Prop.maskSize,
      Prop.maskPosition,
      Prop.maskRepeat,
      clipProp: Prop.maskClip,
      originProp: Prop.maskOrigin,
      firstOrigin: 'border-box',
      compositeProp: Prop.maskComposite,
      paddingBox: paddingBox ?? box,
      contentBox: contentBox,
    );
    canvas.restore();
  }

  /// The blend mode a layer of `mask-composite` [name] is drawn over the
  /// layers under it in, or `null` for `add`.
  static ui.BlendMode? _compositeMode(String name) => switch (name) {
    'subtract' => ui.BlendMode.srcOut,
    'intersect' => ui.BlendMode.srcIn,
    'exclude' => ui.BlendMode.xor,
    _ => null,
  };

  void _paintLayers(
    ui.Canvas canvas,
    ComputedStyle style,
    ui.RRect clip,
    ui.Rect origin,
    ImageLookup lookup,
    SvgLookup svgLookup,
    int imageProp,
    int sizeProp,
    int positionProp,
    int repeatProp, {
    int? blendProp,
    bool fixedScrolls = false,
    ui.RRect? paddingBox,
    ui.RRect? contentBox,
    ui.Rect? scrollArea,
    int clipProp = Prop.backgroundClip,
    int originProp = Prop.backgroundOrigin,
    String firstOrigin = 'padding-box',
    int? compositeProp,
  }) {
    final atom = style.rawAtom(imageProp);
    if (atom < 0) return;
    final layers = _layersOf(atom);
    if (layers.isEmpty) return;
    _unitsOf(style);
    final blendAtom = switch (blendProp) {
      final prop? => style.rawAtom(prop),
      null => -1,
    };
    final blends = switch (blendAtom < 0) {
      true => const <ui.BlendMode?>[],
      false => _modesOf(blendAtom),
    };
    final sizes = _perLayer(style.rawAtom(sizeProp));
    final positions = _perLayer(style.rawAtom(positionProp));
    final repeats = _perLayer(style.rawAtom(repeatProp));
    final attachments = switch (imageProp == Prop.backgroundImage) {
      true => _perLayer(style.rawAtom(Prop.backgroundAttachment)),
      false => const <String>[],
    };
    final clips = switch (paddingBox == null) {
      true => const <String>[],
      false => _perLayer(style.rawAtom(clipProp)),
    };
    final origins = switch (paddingBox == null) {
      true => const <String>[],
      false => _perLayer(style.rawAtom(originProp)),
    };
    final composites = switch (compositeProp) {
      final prop? => _perLayer(style.rawAtom(prop)),
      null => const <String>[],
    };
    final boxArea = _snapped(canvas, origin);
    canvas.save();
    _clipLayers(canvas, clip);
    for (var index = layers.length - 1; index >= 0; index--) {
      final layer = layers[index];
      final fixed =
          !fixedScrolls && _at(attachments, index, 'scroll') == 'fixed';
      final placed = switch (_at(origins, index, firstOrigin)) {
        'border-box' => _snapped(canvas, clip.outerRect),
        'padding-box' => switch (paddingBox) {
          final padding? => _snapped(canvas, padding.outerRect),
          null => boxArea,
        },
        'content-box' => switch (contentBox) {
          final content? => _snapped(canvas, content.outerRect),
          null => boxArea,
        },
        _ => boxArea,
      };
      final attachment = _at(attachments, index, 'scroll');
      final local = switch (scrollArea) {
        final area? when attachment == 'local' => area,
        _ => null,
      };
      final origin = switch ((fixed, viewport, local)) {
        (true, final area?, _) => area(),
        // Placed in all the box scrolls with the insets its origin box has
        // from the padding box, the border box reaching out of it.
        (_, _, final area?) => ui.Rect.fromLTRB(
          area.left + placed.left - boxArea.left,
          area.top + placed.top - boxArea.top,
          area.right - (boxArea.right - placed.right),
          area.bottom - (boxArea.bottom - placed.bottom),
        ),
        _ => placed,
      };
      final size = _at(sizes, index, 'auto');
      final position = _at(positions, index, '0% 0%');
      final repeat = _at(repeats, index, 'repeat');
      // A mask layer combines with the layers under it; the lowest has
      // none to combine with.
      final composite = switch (index == layers.length - 1) {
        true => null,
        false => _compositeMode(_at(composites, index, 'add')),
      };
      final blend = switch (blends.isEmpty) {
        true => composite,
        false => blends[index % blends.length],
      };
      if (blend != null) {
        canvas.saveLayer(clip.outerRect, ui.Paint()..blendMode = blend);
      }
      // A local layer scrolls with the content, inside the padding box.
      final layerClip = _clipBox(
        switch ((local, _at(clips, index, 'border-box'))) {
          (_?, 'border-box') => 'padding-box',
          (_, final keyword) => keyword,
        },
        paddingBox,
        contentBox,
      );
      if (layerClip != null) {
        canvas.save();
        _clipLayers(canvas, layerClip);
      }
      switch (layer.kind) {
        case _Kind.none:
          break;
        case _Kind.url:
          final vector = svgLookup(layer.url);
          if (vector != null) {
            _paintVector(
              canvas,
              vector,
              origin,
              clip.outerRect,
              size,
              position,
              repeat,
            );
            break;
          }
          final image = lookup(layer.url);
          if (image != null) {
            _paintImage(
              canvas,
              image,
              origin,
              clip.outerRect,
              size,
              position,
              repeat,
            );
          }
        case _Kind.linear || _Kind.radial || _Kind.conic:
          _paintGradient(
            canvas,
            layer,
            style.color,
            origin,
            clip.outerRect,
            size,
            position,
            repeat,
          );
      }
      if (layerClip != null) canvas.restore();
      if (blend != null) canvas.restore();
    }
    canvas.restore();
  }

  /// Takes the font-relative units of [style] for the lengths of the
  /// layers about to be drawn.
  void _unitsOf(ComputedStyle style) {
    _em = style.fontSize;
    _ch = switch (zeroAdvance) {
      final advance? => advance(style),
      null => style.fontSize * defaultChEms,
    };
    _rem = rootFontSize?.call() ?? 16;
  }

  /// The shader that draws [gradient], the text of a gradient function such
  /// as `linear-gradient(red, blue)`, over [box], its lengths in the units
  /// of [style]; `null` when the text is no gradient this painter draws.
  ui.Shader? gradientShader(
    ComputedStyle style,
    String gradient,
    ui.Rect box,
  ) {
    final layer = _gradients[gradient] ??= _parseLayer(gradient.trim());
    _unitsOf(style);
    return _gradientShader(layer, box, style.color);
  }

  final Map<String, _Layer> _gradients = {};

  List<String> _perLayer(int atom) {
    if (atom < 0) return const [];
    return _commas(atoms.resolve(atom));
  }

  String _at(List<String> list, int index, String fallback) {
    if (list.isEmpty) return fallback;
    return list[index % list.length];
  }

  /// Resolves one length or percentage of a size or position against
  /// [available]; `null` for `auto`.
  double? _measure(String token, double available) {
    final lower = token.toLowerCase();
    if (lower == 'auto') return null;
    if (_mathOf(lower, available) case final worked?) return worked;
    final value = ValueParser.length(lower);
    if (value == null) return null;
    return value.percent * available / 100 +
        value.px +
        value.em * _em +
        value.ch * _ch +
        value.rem * _rem;
  }

  /// A math function of relative lengths, such as `max(calc(1rem + 4px),
  /// 10px)`, worked out with this style's units and [available] for a
  /// percentage; `null` when it is none.
  double? _mathOf(String token, double available) {
    if (!MathFold.startsMath(token)) return null;
    final absolute = token.replaceAllMapped(_relative, (match) {
      final number = double.tryParse(match.group(1) ?? '') ?? 0;
      final px = switch (match.group(2)) {
        'rem' => number * _rem,
        'em' => number * _em,
        'ch' => number * _ch,
        _ => number * available / 100,
      };
      return '${px}px';
    });
    final result = MathFold.evaluate(absolute);
    if (result == null || result.unit != 'px') return null;
    return result.value;
  }

  static final RegExp _relative = RegExp(r'(\d*\.?\d+)(rem|em|ch|%)');

  (double, double) _tileSize(
    String size,
    ui.Rect origin,
    double? naturalWidth,
    double? naturalHeight,
  ) {
    final lower = size.toLowerCase().trim();
    final width = origin.width;
    final height = origin.height;
    if (naturalWidth != null && naturalHeight != null) {
      if (lower == 'cover' || lower == 'contain') {
        final scaleX = width / naturalWidth;
        final scaleY = height / naturalHeight;
        final scale = switch (lower == 'cover') {
          true => math.max(scaleX, scaleY),
          false => math.min(scaleX, scaleY),
        };
        return (naturalWidth * scale, naturalHeight * scale);
      }
    }
    final words = _words(lower);
    final sizeWidth = switch (words.isNotEmpty) {
      true => _measure(words[0], width),
      false => null,
    };
    final sizeHeight = switch (words.length > 1) {
      true => _measure(words[1], height),
      false => null,
    };
    if (naturalWidth == null || naturalHeight == null) {
      return (sizeWidth ?? width, sizeHeight ?? height);
    }
    if (sizeWidth != null && sizeHeight != null) return (sizeWidth, sizeHeight);
    if (sizeWidth != null) {
      return (sizeWidth, sizeWidth * naturalHeight / naturalWidth);
    }
    if (sizeHeight != null) {
      return (sizeHeight * naturalWidth / naturalHeight, sizeHeight);
    }
    return (naturalWidth, naturalHeight);
  }

  (double, double) _offset(
    String position,
    ui.Rect origin,
    double tileW,
    double tileH,
  ) {
    final words = _words(position.toLowerCase());
    double axis(
      List<String> tokens,
      double room,
      Set<String> startNames,
      Set<String> endNames,
    ) {
      // `left 10px`, `right 10px`, `center`, `25%`, `10px`.
      var value = room * 0.5;
      for (var index = 0; index < tokens.length; index++) {
        final token = tokens[index];
        if (token == 'center') {
          value = room * 0.5;
        } else if (startNames.contains(token)) {
          value = 0;
          if (index + 1 < tokens.length) {
            final offset = _measure(tokens[index + 1], room);
            if (offset != null) value = offset;
          }
        } else if (endNames.contains(token)) {
          value = room;
          if (index + 1 < tokens.length) {
            final offset = _measure(tokens[index + 1], room);
            if (offset != null) value = room - offset;
          }
        } else if (index == 0 || tokens[index - 1] == 'center') {
          final measured = _measure(token, room);
          if (measured != null) value = measured;
        }
      }
      return value;
    }

    final roomX = origin.width - tileW;
    final roomY = origin.height - tileH;
    final xTokens = <String>[];
    final yTokens = <String>[];
    if (words.length == 1) {
      final only = words.first;
      switch (only) {
        case 'top' || 'bottom':
          yTokens.add(only);
        default:
          xTokens.add(only);
      }
    } else if (words.length == 2 &&
        !{'top', 'bottom'}.contains(words[0]) &&
        !{'left', 'right'}.contains(words[1])) {
      xTokens.add(words[0]);
      yTokens.add(words[1]);
    } else {
      // Keyword forms in any order: group each keyword with its offset.
      var index = 0;
      while (index < words.length) {
        final word = words[index];
        final isVertical = word == 'top' || word == 'bottom';
        final isHorizontal = word == 'left' || word == 'right';
        final group = switch (isVertical) {
          true => yTokens,
          false => xTokens,
        };
        group.add(word);
        if ((isVertical || isHorizontal) &&
            index + 1 < words.length &&
            ValueParser.length(words[index + 1]) != null) {
          group.add(words[index + 1]);
          index++;
        }
        index++;
      }
    }
    return (
      axis(xTokens, roomX, const {'left'}, const {'right'}),
      axis(yTokens, roomY, const {'top'}, const {'bottom'}),
    );
  }

  /// How a `background-repeat` value [repeat] tiles a layer along x and
  /// along y: one keyword stands for both axes, but `repeat-x` and
  /// `repeat-y`, which repeat along one axis only.
  (_Tiling, _Tiling) _tilingOf(String repeat) {
    final words = _words(repeat.toLowerCase());
    if (words.isEmpty) return (_Tiling.repeat, _Tiling.repeat);
    if (words.length > 1) {
      return (_tilingNamed(words[0]), _tilingNamed(words[1]));
    }
    return switch (words.first) {
      'repeat-x' => (_Tiling.repeat, _Tiling.once),
      'repeat-y' => (_Tiling.once, _Tiling.repeat),
      final word => (_tilingNamed(word), _tilingNamed(word)),
    };
  }

  static _Tiling _tilingNamed(String word) => switch (word) {
    'no-repeat' => _Tiling.once,
    'space' => _Tiling.space,
    'round' => _Tiling.round,
    _ => _Tiling.repeat,
  };

  /// The length of a tile [size] long on an axis tiled by [tiling] across
  /// a positioning area [length] long: `round` stretches or squeezes it so
  /// a whole number of tiles fills the area.
  static double _roundedTile(_Tiling tiling, double size, double length) {
    if (tiling != _Tiling.round || size <= 0 || length <= 0) return size;
    return length / math.max(1, (length / size).round());
  }

  /// Where the tiles of one axis stand: the first at or before [clipStart]
  /// and the distance from one to the next, or only the tile [placed] by
  /// the layer's position when the axis does not repeat. `space` spreads
  /// as many whole tiles as the positioning area from [areaStart],
  /// [areaLength] long, holds from one end of it to the other, ignoring the
  /// position, unless it holds fewer than two.
  static ({double first, double step, bool repeats}) _run(
    _Tiling tiling,
    double size,
    double placed,
    double areaStart,
    double areaLength,
    double clipStart,
  ) {
    double before(double at, double step) =>
        at - ((at - clipStart) / step).ceil() * step;
    switch (tiling) {
      case _Tiling.once:
        return (first: placed, step: size, repeats: false);
      case _Tiling.space:
        final count = (areaLength / size + 1e-6).floor();
        if (count < 2) return (first: placed, step: size, repeats: false);
        final step = size + (areaLength - count * size) / (count - 1);
        return (first: before(areaStart, step), step: step, repeats: true);
      case _Tiling.repeat || _Tiling.round:
        return (first: before(placed, size), step: size, repeats: true);
    }
  }

  void _paintVector(
    ui.Canvas canvas,
    SvgImage vector,
    ui.Rect origin,
    ui.Rect clip,
    String size,
    String position,
    String repeat,
  ) {
    final (tilingX, tilingY) = _tilingOf(repeat);
    final (sizedW, sizedH) = _tileSize(
      size,
      origin,
      vector.width,
      vector.height,
    );
    final tileW = _roundedTile(tilingX, sizedW, origin.width);
    final tileH = _roundedTile(tilingY, sizedH, origin.height);
    if (tileW <= 0 || tileH <= 0) return;
    final (offsetX, offsetY) = _offset(position, origin, tileW, tileH);
    final across = _run(
      tilingX,
      tileW,
      origin.left + offsetX,
      origin.left,
      origin.width,
      clip.left,
    );
    final down = _run(
      tilingY,
      tileH,
      origin.top + offsetY,
      origin.top,
      origin.height,
      clip.top,
    );
    var count = 0;
    for (var y = down.first; count < 400; y += down.step) {
      if (y >= clip.bottom) break;
      for (var x = across.first; count < 400; x += across.step) {
        if (x >= clip.right) break;
        count++;
        vector.paint(canvas, ui.Rect.fromLTWH(x, y, tileW, tileH));
        if (!across.repeats) break;
      }
      if (!down.repeats) break;
    }
  }

  void _paintImage(
    ui.Canvas canvas,
    ui.Image image,
    ui.Rect origin,
    ui.Rect clip,
    String size,
    String position,
    String repeat,
  ) {
    final naturalWidth = image.width.toDouble();
    final naturalHeight = image.height.toDouble();
    final (tilingX, tilingY) = _tilingOf(repeat);
    final (sizedW, sizedH) = _tileSize(
      size,
      origin,
      naturalWidth,
      naturalHeight,
    );
    final tileW = _roundedTile(tilingX, sizedW, origin.width);
    final tileH = _roundedTile(tilingY, sizedH, origin.height);
    if (tileW <= 0 || tileH <= 0) return;
    final (offsetX, offsetY) = _offset(position, origin, tileW, tileH);
    final left = origin.left + offsetX;
    final top = origin.top + offsetY;
    final across = _run(
      tilingX,
      tileW,
      left,
      origin.left,
      origin.width,
      clip.left,
    );
    final down = _run(tilingY, tileH, top, origin.top, origin.height, clip.top);
    final repeatX = across.repeats;
    final repeatY = down.repeats;
    _paint
      ..color = const ui.Color(0xFFFFFFFF)
      ..filterQuality = ui.FilterQuality.medium
      ..maskFilter = null;
    // Tiles spread apart leave gaps no shader repeats: each is drawn.
    final spaced =
        (repeatX && across.step != tileW) || (repeatY && down.step != tileH);
    if (spaced) {
      final source = ui.Rect.fromLTWH(0, 0, naturalWidth, naturalHeight);
      var count = 0;
      for (
        var y = down.first;
        y < clip.bottom && count < 4000;
        y += down.step
      ) {
        for (
          var x = across.first;
          x < clip.right && count < 4000;
          x += across.step
        ) {
          count++;
          canvas.drawImageRect(
            image,
            source,
            ui.Rect.fromLTWH(x, y, tileW, tileH),
            _paint,
          );
          if (!repeatX) break;
        }
        if (!repeatY) break;
      }
      return;
    }
    if (!repeatX && !repeatY) {
      canvas.drawImageRect(
        image,
        ui.Rect.fromLTWH(0, 0, naturalWidth, naturalHeight),
        ui.Rect.fromLTWH(left, top, tileW, tileH),
        _paint,
      );
      return;
    }
    final matrix = Float64List.fromList([
      tileW / naturalWidth,
      0,
      0,
      0,
      0,
      tileH / naturalHeight,
      0,
      0,
      0,
      0,
      1,
      0,
      left,
      top,
      0,
      1,
    ]);
    _paint.shader = ui.ImageShader(
      image,
      switch (repeatX) {
        true => ui.TileMode.repeated,
        false => ui.TileMode.decal,
      },
      switch (repeatY) {
        true => ui.TileMode.repeated,
        false => ui.TileMode.decal,
      },
      matrix,
      filterQuality: ui.FilterQuality.medium,
    );
    canvas.drawRect(clip, _paint);
    _paint.shader = null;
  }

  // ───────────── gradients ─────────────

  /// The pixels of [stop]'s length, its units worked out for the box
  /// being painted.
  double? _stopPixels(_Stop stop) {
    final relative = stop.relative;
    if (relative == null) return stop.pixels;
    final view = viewport?.call() ?? ui.Rect.zero;
    final (width, height) = switch (relative.usesContainerUnits) {
      true => switch ((containerBasis, _node >= 0)) {
        (final basis?, true) => basis(_node),
        _ => (0.0, 0.0),
      },
      false => (0.0, 0.0),
    };
    return relative.resolvePx(
      fontSize: _em,
      rootFontSize: _rem,
      viewportWidth: view.width,
      viewportHeight: view.height,
      containerWidth: width,
      containerHeight: height,
      chWidth: _ch,
    );
  }

  /// What a shader of [layer] is kept under: the layer, with the pixels of
  /// its stops when units of the box place them.
  Object _shaderKey(_Layer layer) {
    if (!layer.stops.any((stop) => stop.relative != null)) return layer;
    return (
      layer,
      Object.hashAll([for (final stop in layer.stops) _stopPixels(stop)]),
    );
  }

  /// Stop colors and positions along a line [length] long, normalised to
  /// 0..1 over the range `lo..hi` of the original line. A range wider than
  /// 0..1 means the stops reach past the ends, so the caller stretches the
  /// line to match.
  _Resolved? _resolveStops(_Layer layer, double length, int current) {
    final stops = layer.stops;
    if (stops.isEmpty) return null;
    if (stops.length == 1) {
      final color = ui.Color(stops.first.color);
      return _Resolved([color, color], [0, 1], 0, 1);
    }
    final positions = <double?>[
      for (final stop in stops)
        switch ((stop.fraction, _stopPixels(stop))) {
          (final fraction?, final pixels?) when length > 0 =>
            fraction + pixels / length,
          (final fraction?, _) => fraction,
          (_, final pixels?) when length > 0 => pixels / length,
          _ => null,
        },
    ];
    positions[0] ??= 0;
    positions[positions.length - 1] ??= 1;
    var index = 0;
    while (index < positions.length) {
      if (positions[index] != null) {
        index++;
        continue;
      }
      final before = index - 1;
      var after = index;
      while (positions[after] == null) {
        after++;
      }
      final low = positions[before] ?? 0;
      final high = positions[after] ?? 1;
      final count = after - before;
      for (var gap = before + 1; gap < after; gap++) {
        positions[gap] = low + (high - low) * (gap - before) / count;
      }
      index = after;
    }
    final ordered = <double>[];
    var highest = double.negativeInfinity;
    for (final position in positions) {
      highest = math.max(highest, position ?? 0);
      ordered.add(highest);
    }
    final colors = [for (final stop in stops) stop.color];
    // `transparent` fades through its neighbour's color, not through black.
    for (var at = 0; at < colors.length; at++) {
      if (colors[at] >> 24 != 0) continue;
      var neighbour = -1;
      if (at + 1 < colors.length && colors[at + 1] >> 24 != 0) {
        neighbour = at + 1;
      }
      if (neighbour < 0 && at > 0 && colors[at - 1] >> 24 != 0) {
        neighbour = at - 1;
      }
      if (neighbour >= 0) colors[at] = colors[neighbour] & 0x00FFFFFF;
    }
    final first = ordered.first;
    final last = ordered.last;
    var lo = math.min(first, 0.0);
    var hi = math.max(last, 1.0);
    if (layer.repeating && last > first) {
      lo = first;
      hi = last;
    }
    if (hi - lo < 1e-6) hi = lo + 1e-6;
    return _Resolved(
      [for (final color in colors) ui.Color(color)],
      [for (final position in ordered) (position - lo) / (hi - lo)],
      lo,
      hi,
    );
  }

  void _paintGradient(
    ui.Canvas canvas,
    _Layer layer,
    int currentColor,
    ui.Rect origin,
    ui.Rect clip,
    String size,
    String position,
    String repeat,
  ) {
    final (tilingX, tilingY) = _tilingOf(repeat);
    final (sizedW, sizedH) = _tileSize(size, origin, null, null);
    final tileW = _roundedTile(tilingX, sizedW, origin.width);
    final tileH = _roundedTile(tilingY, sizedH, origin.height);
    if (tileW <= 0 || tileH <= 0) return;
    final (offsetX, offsetY) = _offset(position, origin, tileW, tileH);
    final tile = ui.Rect.fromLTWH(
      origin.left + offsetX,
      origin.top + offsetY,
      tileW,
      tileH,
    );
    // A tile wider than the box still repeats when its position leaves part
    // of the box bare, as an animated `background-position` does.
    final coversBox =
        tile.left <= clip.left + 0.5 &&
        tile.top <= clip.top + 0.5 &&
        tile.right >= clip.right - 0.5 &&
        tile.bottom >= clip.bottom - 0.5;
    final across = _run(
      tilingX,
      tileW,
      tile.left,
      origin.left,
      origin.width,
      clip.left,
    );
    final down = _run(
      tilingY,
      tileH,
      tile.top,
      origin.top,
      origin.height,
      clip.top,
    );
    final repeats = (across.repeats || down.repeats) && !coversBox;
    // Built at the origin and moved by the canvas, so it survives scrolling
    // and serves every tile of a repeating background.
    final shader = shaders.lookup(
      _shaderKey(layer),
      tileW,
      tileH,
      currentColor,
      () => _gradientShader(
        layer,
        ui.Rect.fromLTWH(0, 0, tileW, tileH),
        currentColor,
      ),
    );
    if (shader == null) return;
    _paint
      ..shader = shader
      ..color = const ui.Color(0xFFFFFFFF)
      ..maskFilter = null;
    if (!repeats) {
      canvas
        ..save()
        ..translate(tile.left, tile.top)
        ..drawRect(
          tile.intersect(clip.inflate(1)).shift(-tile.topLeft),
          _paint,
        )
        ..restore();
      _paint.shader = null;
      return;
    }
    // Tiled gradients: draw each visible tile.
    final cell = ui.Rect.fromLTWH(0, 0, tileW, tileH);
    var count = 0;
    for (var y = down.first; y < clip.bottom && count < 4000; y += down.step) {
      for (
        var x = across.first;
        x < clip.right && count < 4000;
        x += across.step
      ) {
        count++;
        canvas
          ..save()
          ..translate(x, y)
          ..drawRect(cell, _paint)
          ..restore();
        if (!across.repeats) break;
      }
      if (!down.repeats) break;
    }
    _paint.shader = null;
  }

  ui.Shader? _gradientShader(_Layer layer, ui.Rect box, int currentColor) {
    switch (layer.kind) {
      case _Kind.linear:
        return _linearShader(layer, box, currentColor);
      case _Kind.radial:
        return _radialShader(layer, box, currentColor);
      case _Kind.conic:
        return _conicShader(layer, box, currentColor);
      default:
        return null;
    }
  }

  ui.Shader? _linearShader(_Layer layer, ui.Rect box, int currentColor) {
    final w = box.width;
    final h = box.height;
    double dx;
    double dy;
    final corner = layer.corner;
    if (corner != null) {
      final (sx, sy) = corner;
      final length = math.sqrt(h * h + w * w);
      dx = sx * h / length;
      dy = sy * w / length;
    } else {
      final radians = layer.angle * math.pi / 180;
      dx = math.sin(radians);
      dy = -math.cos(radians);
    }
    final length = (w * dx).abs() + (h * dy).abs();
    final resolved = _resolveStops(layer, length, currentColor);
    if (resolved == null || length <= 0) return null;
    final center = box.center;
    final startX = center.dx - dx * length / 2;
    final startY = center.dy - dy * length / 2;
    final start = ui.Offset(
      startX + dx * length * resolved.lo,
      startY + dy * length * resolved.lo,
    );
    final end = ui.Offset(
      startX + dx * length * resolved.hi,
      startY + dy * length * resolved.hi,
    );
    return ui.Gradient.linear(
      start,
      end,
      resolved.colors,
      resolved.stops,
      switch (layer.repeating) {
        true => ui.TileMode.repeated,
        false => ui.TileMode.clamp,
      },
    );
  }

  ui.Offset _centerOf(List<String> tokens, ui.Rect box) {
    final x =
        _measure(
          tokens.isNotEmpty ? _keywordPercent(tokens[0]) : '50%',
          box.width,
        ) ??
        box.width / 2;
    final y =
        _measure(
          tokens.length > 1 ? _keywordPercent(tokens[1]) : '50%',
          box.height,
        ) ??
        box.height / 2;
    return ui.Offset(box.left + x, box.top + y);
  }

  String _keywordPercent(String token) => switch (token) {
    'left' || 'top' => '0%',
    'right' || 'bottom' => '100%',
    'center' => '50%',
    _ => token,
  };

  ui.Shader? _radialShader(_Layer layer, ui.Rect box, int currentColor) {
    final center = _centerOf(layer.center, box);
    final left = center.dx - box.left;
    final top = center.dy - box.top;
    final right = box.width - left;
    final bottom = box.height - top;
    double rx;
    double ry;
    final explicit = layer.explicitRadius;
    if (explicit.isNotEmpty) {
      rx = _measure(explicit[0], box.width) ?? box.width / 2;
      ry = switch (explicit.length > 1) {
        true => _measure(explicit[1], box.height) ?? rx,
        false => rx,
      };
    } else {
      switch (layer.sizeKeyword) {
        case 'closest-side':
          rx = math.min(left.abs(), right.abs());
          ry = math.min(top.abs(), bottom.abs());
          if (layer.circle) rx = ry = math.min(rx, ry);
        case 'farthest-side':
          rx = math.max(left.abs(), right.abs());
          ry = math.max(top.abs(), bottom.abs());
          if (layer.circle) rx = ry = math.max(rx, ry);
        case 'closest-corner':
          final cx = math.min(left.abs(), right.abs());
          final cy = math.min(top.abs(), bottom.abs());
          if (layer.circle) {
            rx = ry = math.sqrt(cx * cx + cy * cy);
          } else {
            rx = cx * math.sqrt2;
            ry = cy * math.sqrt2;
          }
        default:
          final fx = math.max(left.abs(), right.abs());
          final fy = math.max(top.abs(), bottom.abs());
          if (layer.circle) {
            rx = ry = math.sqrt(fx * fx + fy * fy);
          } else {
            rx = fx * math.sqrt2;
            ry = fy * math.sqrt2;
          }
      }
    }
    if (rx <= 0 || ry <= 0) return null;
    final resolved = _resolveStops(layer, rx, currentColor);
    if (resolved == null) return null;
    rx *= resolved.hi;
    ry *= resolved.hi;
    final squash = ry / rx;
    final matrix = Float64List.fromList([
      1,
      0,
      0,
      0,
      0,
      squash,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      center.dy * (1 - squash),
      0,
      1,
    ]);
    return ui.Gradient.radial(
      center,
      rx,
      resolved.colors,
      resolved.stops,
      switch (layer.repeating) {
        true => ui.TileMode.repeated,
        false => ui.TileMode.clamp,
      },
      matrix,
    );
  }

  ui.Shader? _conicShader(_Layer layer, ui.Rect box, int currentColor) {
    final center = _centerOf(layer.center, box);
    final resolved = _resolveStops(layer, 1, currentColor);
    if (resolved == null) return null;
    final start = layer.from * math.pi / 180 - math.pi / 2;
    return ui.Gradient.sweep(
      center,
      resolved.colors,
      resolved.stops,
      ui.TileMode.clamp,
      start,
      start + 2 * math.pi,
    );
  }
}
