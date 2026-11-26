import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_svg/src/geometry/geometry.dart';
import 'package:fluffy_svg/src/render/svg_color_matrix.dart';
import 'package:fluffy_svg/src/render/svg_embedded.dart';
import 'package:fluffy_svg/src/render/svg_filter_shaders.dart';
import 'package:fluffy_svg/src/render/svg_turbulence_tables.dart';

part 'svg_filter_pixels.dart';

/// What filters need from the renderer drawing them.
abstract interface class SvgFilterHost {
  DocumentArena get arena;

  /// The style of [node] where it is drawn.
  ComputedStyle styleOf(int node);

  /// [raw], a length, in user units against [basis] for percentages.
  double parseLength(String raw, double basis);

  double get viewportWidth;
  double get viewportHeight;

  /// The box of what [node] draws in its own user space, `null` when it
  /// draws nothing.
  ui.Rect? localBounds(int node);

  /// The picture a `<feImage>` names by a URL, once loaded.
  SvgEmbedded? pictureAt(String href);

  /// The element [id] names, or [DocumentArena.noNode].
  int elementById(String id);

  /// Draws [node] in the current user space, as `<use>` draws what it
  /// names.
  void drawReferenced(ui.Canvas canvas, int node);

  /// How a bitmap is filtered as it is scaled, by `image-rendering`.
  ui.FilterQuality imageQuality(ComputedStyle style);

  /// Says a primitive was drawn before its shader arrived (see
  /// [SvgFilterShaders]), so what was drawn is to be drawn again then.
  void shadersMissing();

  /// The transform that fits [box] into a [width] by [height] viewport by
  /// the `preserveAspectRatio` of [node].
  Affine fitViewBox(
    int node,
    (double, double, double, double) box,
    double width,
    double height,
  );
}

/// A filter drawn as a layer: an offset, in user units or fractions of the
/// bounding box, then a blur, its deviations and whether it blurs in
/// linear RGB.
typedef _FilterLayer = ({double offsetX, double offsetY, _FilterBlur? blur});
typedef _FilterBlur = ({double x, double y, bool linear});

/// An image a primitive made, and whether its colors are linear RGB.
typedef _Result = ({ui.Image image, bool linear, ui.Rect region});

/// Applies an SVG `<filter>` to what an element draws, as Chrome does: the
/// element is drawn into an image covering the filter region at the
/// resolution it is shown at, each primitive makes a new image from its
/// inputs (in linear RGB unless `color-interpolation-filters` says sRGB),
/// and the last one is drawn back in its place.
///
/// Blur, offset, flood, composite, merge, color matrix, component transfer
/// (linear), blend, drop shadow and tile are drawn; other primitives pass
/// their input through.
final class SvgFilterEffect {
  SvgFilterEffect(this.host);

  final SvgFilterHost host;

  DocumentArena get _arena => host.arena;
  late final AtomTable _atoms = _arena.atoms;
  late final int _x = _atoms.intern('x');
  late final int _y = _atoms.intern('y');
  late final int _width = _atoms.intern('width');
  late final int _height = _atoms.intern('height');
  late final int _filterUnits = _atoms.intern('filterunits');
  late final int _primitiveUnits = _atoms.intern('primitiveunits');
  late final int _in = _atoms.intern('in');
  late final int _in2 = _atoms.intern('in2');
  late final int _result = _atoms.intern('result');
  late final int _stdDeviation = _atoms.intern('stddeviation');
  late final int _dx = _atoms.intern('dx');
  late final int _dy = _atoms.intern('dy');
  late final int _operator = _atoms.intern('operator');
  late final int _k1 = _atoms.intern('k1');
  late final int _k2 = _atoms.intern('k2');
  late final int _k3 = _atoms.intern('k3');
  late final int _k4 = _atoms.intern('k4');
  late final int _type = _atoms.intern('type');
  late final int _values = _atoms.intern('values');
  late final int _mode = _atoms.intern('mode');
  late final int _slope = _atoms.intern('slope');
  late final int _intercept = _atoms.intern('intercept');
  late final int _tableValues = _atoms.intern('tablevalues');
  late final int _amplitude = _atoms.intern('amplitude');
  late final int _exponent = _atoms.intern('exponent');
  late final int _offsetAttr = _atoms.intern('offset');
  late final int _href = _atoms.intern('href');
  late final int _xlinkHref = _atoms.intern('xlink:href');
  late final _PixelAtoms _pixelAtoms = _PixelAtoms(_atoms);

  /// The most pixels a filter region is drawn with; larger regions are
  /// drawn at a lower resolution.
  static const int maxPixels = 4096 * 4096;

  /// The longest side a filter region is drawn with, which every GPU and
  /// the software rasterizer can hold as one image; a longer region is
  /// drawn at a lower resolution.
  static const int maxSide = 8192;

  /// Whether [filter] has primitives; one without draws nothing.
  bool hasPrimitives(int filter) {
    // Chrome reads no primitives through a filter's `href`.
    var child = _arena.firstChildIdx[filter];
    while (child != DocumentArena.noNode) {
      if (_isPrimitive(child)) return true;
      child = _arena.nextSiblingIdx[child];
    }
    return false;
  }

  /// How many times an element may be filtered by [filter] at once, the
  /// `<feImage>` of a filter drawing it while it is filtered: once, then
  /// it is drawn unfiltered. Chrome filters it twice when the filter gives
  /// none of its region's attributes, as probes of nested `<feImage>`
  /// cycles show (a rect whose filter images itself is moved by the
  /// filter region's corner twice, once with the same region written out).
  int reentries(int filter) {
    final writesRegion =
        _attribute(filter, _x) != null ||
        _attribute(filter, _y) != null ||
        _attribute(filter, _width) != null ||
        _attribute(filter, _height) != null ||
        _attribute(filter, _filterUnits) != null;
    return switch (writesRegion) {
      true => 1,
      false => 2,
    };
  }

  bool _isPrimitive(int node) =>
      _arena.isElement(node) &&
      _atoms.resolve(_arena.tagAtom[node]).startsWith('fe');

  String? _attribute(int node, int name) => _arena.attribute(node, name);

  /// Draws what [draw] paints for the element [node] through [filter].
  ///
  /// [box], when given, is the bounding box of what is filtered in place of
  /// the box of [node], as for an HTML box a `filter: url()` names a
  /// `<filter>` for.
  void apply(
    ui.Canvas canvas,
    int node,
    int filter,
    void Function(ui.Canvas canvas) draw, {
    ui.Rect? box,
  }) {
    if (_layerOf(filter) case final layer?) {
      _applyLayer(canvas, node, filter, layer, draw, box: box);
      return;
    }
    final bounds = box ?? host.localBounds(node);
    final userUnits =
        (_attribute(filter, _filterUnits) ?? '').trim() == 'userSpaceOnUse';
    if (!userUnits && (bounds == null || bounds.isEmpty)) return;
    final region = _region(filter, bounds, userUnits: userUnits);
    if (region.isEmpty) return;
    final space = _space(
      canvas,
      _onPixels(canvas, region),
      bounds ?? region,
      boxUnits:
          (_attribute(filter, _primitiveUnits) ?? '').trim() ==
          'objectBoundingBox',
      filterRegion: region,
    );
    if (space == null) return;
    final source = _source(space, draw);
    final result = _run(filter, space, source);
    _show(canvas, space, result);
  }

  /// Whether [filter] is drawn as a layer of the canvas (see [_layerOf]),
  /// which a picture recorded once can replay at any scale, rather than
  /// rasterized at the resolution it is drawn at.
  bool drawsAsLayer(int filter) => _layerOf(filter) != null;

  /// The primitives of [filter] as one layer's image filter, when they are
  /// a blur of what is filtered, offset or not (a text shadow, as badges
  /// draw), without subregions or names other primitives read: Skia then
  /// blurs the layer at the resolution it is drawn at, as Chrome draws the
  /// same primitive. `null` for other filters.
  _FilterLayer? _layerOf(int filter) {
    var offsetX = 0.0;
    var offsetY = 0.0;
    var offsets = 0;
    _FilterBlur? blur;
    var primitives = 0;
    var previous = 'SourceGraphic';
    var child = _arena.firstChildIdx[filter];
    while (child != DocumentArena.noNode) {
      if (!_isPrimitive(child)) {
        child = _arena.nextSiblingIdx[child];
        continue;
      }
      primitives++;
      // A blur comes last; one offset may come before it.
      if (blur != null) return null;
      final input = (_attribute(child, _in) ?? '').trim();
      final readsPrevious = input.isEmpty || input == previous;
      if (!readsPrevious) return null;
      final hasSubregion =
          _attribute(child, _x) != null ||
          _attribute(child, _y) != null ||
          _attribute(child, _width) != null ||
          _attribute(child, _height) != null;
      if (hasSubregion) return null;
      switch (_atoms.resolve(_arena.tagAtom[child])) {
        case 'feoffset' when offsets == 0:
          offsets++;
          offsetX = _number(child, _dx, 0);
          offsetY = _number(child, _dy, 0);
        // Chrome draws no edge mode for a blur.
        case 'fegaussianblur':
          final (deviationX, deviationY) = _deviations(child);
          blur = (x: deviationX, y: deviationY, linear: _linear(child));
        default:
          return null;
      }
      final name = (_attribute(child, _result) ?? '').trim();
      if (name.isNotEmpty) previous = name;
      child = _arena.nextSiblingIdx[child];
    }
    if (primitives == 0) return null;
    return (offsetX: offsetX, offsetY: offsetY, blur: blur);
  }

  /// The `stdDeviation` of [primitive], x and y, as Chrome reads it: a
  /// value that is not one or two numbers is 0, and so is a negative one,
  /// which leaves that direction unblurred.
  (double, double) _deviations(int primitive) {
    final raw = (_attribute(primitive, _stdDeviation) ?? '').trim();
    if (raw.isEmpty) return (0, 0);
    final words = raw.split(RegExp(r'[\s,]+'));
    final parts = [for (final word in words) ?double.tryParse(word)];
    final valid =
        parts.length == words.length &&
        (parts.length == 1 || parts.length == 2) &&
        parts.every((part) => part.isFinite);
    if (!valid) return (0, 0);
    return (math.max(0, parts.first), math.max(0, parts.last));
  }

  /// The blurs layers were drawn through, by deviations and whether they
  /// blur in linear RGB: a filter made once is handed to the text engine's
  /// canvas once, and badges blur their text's shadow alike.
  static final Map<(double, double, bool), ui.ImageFilter> _layerBlurs = {};
  static const int _keptLayerBlurs = 32;

  /// Blurs made for layers since the process started; for tests.
  static int layerBlursMade = 0;

  static ui.ImageFilter _layerBlur(
    double sigmaX,
    double sigmaY, {
    required bool linear,
  }) {
    final key = (sigmaX, sigmaY, linear);
    if (_layerBlurs[key] case final known?) return known;
    layerBlursMade++;
    final blurring = ui.ImageFilter.blur(
      sigmaX: math.max(sigmaX, 0.0001),
      sigmaY: math.max(sigmaY, 0.0001),
      tileMode: ui.TileMode.decal,
    );
    final made = switch (linear) {
      true => ui.ImageFilter.compose(
        outer: ui.ImageFilter.compose(
          outer: const ui.ColorFilter.linearToSrgbGamma(),
          inner: blurring,
        ),
        inner: const ui.ColorFilter.srgbToLinearGamma(),
      ),
      false => blurring,
    };
    if (_layerBlurs.length >= _keptLayerBlurs) {
      _layerBlurs.remove(_layerBlurs.keys.first);
    }
    return _layerBlurs[key] = made;
  }

  /// Draws what [draw] paints through [layer], the primitives of [filter],
  /// in a layer of [canvas] clipped to the filter region.
  void _applyLayer(
    ui.Canvas canvas,
    int node,
    int filter,
    _FilterLayer layer,
    void Function(ui.Canvas canvas) draw, {
    ui.Rect? box,
  }) {
    final bounds = box ?? host.localBounds(node);
    final userUnits =
        (_attribute(filter, _filterUnits) ?? '').trim() == 'userSpaceOnUse';
    if (!userUnits && (bounds == null || bounds.isEmpty)) return;
    final region = _region(filter, bounds, userUnits: userUnits);
    if (region.isEmpty) return;
    final boxUnits =
        (_attribute(filter, _primitiveUnits) ?? '').trim() ==
        'objectBoundingBox';
    final unitX = switch (boxUnits) {
      true => (bounds ?? region).width,
      false => 1.0,
    };
    final unitY = switch (boxUnits) {
      true => (bounds ?? region).height,
      false => 1.0,
    };
    final paint = ui.Paint();
    if (layer.blur case final blur?) {
      final sigmaX = blur.x * unitX;
      final sigmaY = blur.y * unitY;
      if (sigmaX > 0 || sigmaY > 0) {
        paint.imageFilter = _layerBlur(sigmaX, sigmaY, linear: blur.linear);
      }
    }
    canvas
      ..save()
      ..clipRect(region)
      ..saveLayer(region, paint)
      // The offset's result is clipped to the region, and what it moves,
      // what is filtered, to the region where it was.
      ..clipRect(region)
      ..translate(layer.offsetX * unitX, layer.offsetY * unitY)
      ..clipRect(region);
    draw(canvas);
    canvas
      ..restore()
      ..restore();
  }

  /// The pixels [region] covers on [canvas], at most [maxPixels] and
  /// [maxSide] on a side.
  _FilterSpace? _space(
    ui.Canvas canvas,
    ui.Rect region,
    ui.Rect bounds, {
    required bool boxUnits,
    ui.Rect? filterRegion,
  }) {
    final transform = canvas.getTransform();
    var scaleX = math.sqrt(
      transform[0] * transform[0] + transform[1] * transform[1],
    );
    var scaleY = math.sqrt(
      transform[4] * transform[4] + transform[5] * transform[5],
    );
    if (scaleX <= 0 || scaleY <= 0) return null;
    // A region on whole pixels spans a whole number of them, which the
    // product only misses by a rounding error.
    int pixels(double extent) =>
        switch ((extent - extent.round()).abs() < 1e-6) {
          true => extent.round(),
          false => extent.ceil(),
        };
    var width = pixels(region.width * scaleX);
    var height = pixels(region.height * scaleY);
    if (width <= 0 || height <= 0) return null;
    if (width * height > maxPixels) {
      final shrink = math.sqrt(maxPixels / (width * height));
      width = math.max(1, (width * shrink).floor());
      height = math.max(1, (height * shrink).floor());
    }
    final longest = math.max(width, height);
    if (longest > maxSide) {
      final shrink = maxSide / longest;
      width = math.max(1, (width * shrink).floor());
      height = math.max(1, (height * shrink).floor());
    }
    return _FilterSpace(
      region: region,
      width: width,
      height: height,
      scaleX: width / region.width,
      scaleY: height / region.height,
      bounds: bounds,
      boxUnits: boxUnits,
      filterRegion: filterRegion ?? region,
    );
  }

  /// [region] grown to whole pixels of the canvas when the canvas is not
  /// turned, so what is filtered is drawn on the pixels it is shown on and
  /// not resampled half a pixel over.
  static ui.Rect _onPixels(ui.Canvas canvas, ui.Rect region) {
    final m = canvas.getTransform();
    final upright = m[1] == 0 && m[4] == 0 && m[0] > 0 && m[5] > 0;
    if (!upright) return region;
    final left = (region.left * m[0] + m[12]).floorToDouble();
    final top = (region.top * m[5] + m[13]).floorToDouble();
    final right = (region.right * m[0] + m[12]).ceilToDouble();
    final bottom = (region.bottom * m[5] + m[13]).ceilToDouble();
    return ui.Rect.fromLTRB(
      (left - m[12]) / m[0],
      (top - m[13]) / m[5],
      (right - m[12]) / m[0],
      (bottom - m[13]) / m[5],
    );
  }

  ui.Image _source(_FilterSpace space, void Function(ui.Canvas) draw) =>
      _record(space, (target) {
        target
          ..scale(space.scaleX, space.scaleY)
          ..translate(-space.region.left, -space.region.top);
        draw(target);
      });

  void _show(ui.Canvas canvas, _FilterSpace space, _Result result) {
    final shown = _inSpace(result, linear: false, space: space);
    final clipped = space.filterRegion != space.region;
    if (clipped) {
      canvas
        ..save()
        ..clipRect(space.filterRegion);
    }
    canvas.drawImageRect(
      shown,
      ui.Rect.fromLTWH(0, 0, space.width.toDouble(), space.height.toDouble()),
      space.region,
      ui.Paint()..filterQuality = ui.FilterQuality.low,
    );
    if (clipped) canvas.restore();
  }

  /// Draws what [draw] paints for [node] through the CSS filter functions
  /// [functions] (`blur`, `drop-shadow` and the color functions), in sRGB,
  /// one after the other. `false` when one is invalid, so the filter does
  /// not apply.
  ///
  /// [box], when given, is what they filter covers in place of the box of
  /// [node]: what the filters before them in a list drew.
  bool applyFunctions(
    ui.Canvas canvas,
    int node,
    List<(String, String)> functions,
    void Function(ui.Canvas canvas) draw, {
    ui.Rect? box,
  }) {
    final steps = <_Step>[];
    var margin = 0.0;
    for (final (name, arguments) in functions) {
      final step = _step(name, arguments.trim(), host.styleOf(node));
      if (step == null) return false;
      steps.add(step);
      margin += step.reach;
    }
    final bounds = box ?? host.localBounds(node);
    if (bounds == null || bounds.isEmpty) return true;
    final region = _onPixels(canvas, bounds.inflate(margin + 1));
    final space = _space(canvas, region, bounds, boxUnits: false);
    if (space == null) return true;
    var image = _source(space, draw);
    for (final step in steps) {
      final before = image;
      image = _record(space, (target) => step.paint(target, before, space));
    }
    _show(canvas, space, (
      image: image,
      linear: false,
      region: space.pixelRegion,
    ));
    return true;
  }

  /// What [node] filtered by the `<filter>` [filter] can cover, its filter
  /// region, in its user space; `null` when it draws nothing.
  ui.Rect? regionFor(int node, int filter) {
    final bounds = host.localBounds(node);
    final userUnits =
        (_attribute(filter, _filterUnits) ?? '').trim() == 'userSpaceOnUse';
    if (!userUnits && (bounds == null || bounds.isEmpty)) return null;
    final region = _region(filter, bounds, userUnits: userUnits);
    if (region.isEmpty) return null;
    return region;
  }

  /// How far the CSS filter functions [functions] reach past what they
  /// filter, in user units, for [node].
  double reachOf(int node, List<(String, String)> functions) {
    final style = host.styleOf(node);
    var reach = 0.0;
    for (final (name, arguments) in functions) {
      reach += _step(name, arguments.trim(), style)?.reach ?? 0;
    }
    return reach;
  }

  /// Whether every function of [functions] is valid for [node]; one that
  /// is not leaves a whole `filter` list without effect.
  bool validFunctions(int node, List<(String, String)> functions) {
    final style = host.styleOf(node);
    for (final (name, arguments) in functions) {
      if (_step(name, arguments.trim(), style) == null) return false;
    }
    return true;
  }

  _Step? _step(String name, String arguments, ComputedStyle style) {
    double? amount(double fallback, {bool clampOne = true}) {
      if (arguments.isEmpty) return fallback;
      final percent = arguments.endsWith('%');
      final value = double.tryParse(
        switch (percent) {
          true => arguments.substring(0, arguments.length - 1),
          false => arguments,
        },
      );
      if (value == null || value < 0) return null;
      final scaled = switch (percent) {
        true => value / 100,
        false => value,
      };
      return switch (clampOne) {
        true => math.min(scaled, 1.0),
        false => scaled,
      };
    }

    List<double>? matrix(List<double>? Function() build) => build();
    switch (name) {
      case 'blur':
        if (arguments.endsWith('%') || _bareLength(arguments)) return null;
        final radius = switch (arguments.isEmpty) {
          true => 0.0,
          false => host.parseLength(arguments, 0),
        };
        if (radius < 0 || arguments.contains(RegExp(r'[\s,]'))) return null;
        return _Step(radius * 3, (canvas, image, space) {
          _blurred(canvas, image, radius * space.scaleX, radius * space.scaleY);
        });
      case 'drop-shadow':
        return _shadow(arguments, style);
      case 'hue-rotate':
        final angle = _angle(arguments);
        if (angle == null) return null;
        return _colorStep(SvgColorMatrix.hueRotate(angle));
      default:
        final values = switch (name) {
          'grayscale' => matrix(
            () => switch (amount(1)) {
              final a? => SvgColorMatrix.grayscale(a),
              null => null,
            },
          ),
          'sepia' => matrix(
            () => switch (amount(1)) {
              final a? => SvgColorMatrix.sepia(a),
              null => null,
            },
          ),
          'invert' => matrix(
            () => switch (amount(1)) {
              final a? => SvgColorMatrix.invert(a),
              null => null,
            },
          ),
          'opacity' => matrix(
            () => switch (amount(1)) {
              final a? => SvgColorMatrix.opacity(a),
              null => null,
            },
          ),
          'saturate' => matrix(
            () => switch (amount(1, clampOne: false)) {
              final a? => SvgColorMatrix.saturate(a),
              null => null,
            },
          ),
          'brightness' => matrix(
            () => switch (amount(1, clampOne: false)) {
              final a? => SvgColorMatrix.brightness(a),
              null => null,
            },
          ),
          'contrast' => matrix(
            () => switch (amount(1, clampOne: false)) {
              final a? => SvgColorMatrix.contrast(a),
              null => null,
            },
          ),
          _ => null,
        };
        if (values == null) return null;
        return _colorStep(values);
    }
  }

  /// Whether [text] is a number other than 0 without a unit, which CSS
  /// takes for no length (an SVG `filter` attribute's `drop-shadow()`
  /// lengths came in pixels from the cascade).
  static bool _bareLength(String text) {
    final number = double.tryParse(text.trim());
    return number != null && number != 0;
  }

  _Step _colorStep(List<double> values) => _Step(0, (canvas, image, _) {
    canvas.drawImage(
      image,
      ui.Offset.zero,
      ui.Paint()..colorFilter = ui.ColorFilter.matrix(values),
    );
  });

  double? _angle(String raw) {
    if (raw.isEmpty) return 0;
    final match = RegExp(r'^([+-]?[\d.]+)([a-z]*)$').firstMatch(raw);
    if (match == null) return null;
    final value = double.tryParse(match.group(1) ?? '');
    if (value == null) return null;
    return switch (match.group(2)) {
      '' || 'deg' => value,
      'rad' => value * 180 / math.pi,
      'grad' => value * 0.9,
      'turn' => value * 360,
      _ => null,
    };
  }

  _Step? _shadow(String arguments, ComputedStyle style) {
    final tokens = RegExp(
      r'[a-z]+\([^)]*\)|#[0-9a-fA-F]+|[^\s,]+',
    ).allMatches(arguments).map((match) => match.group(0) ?? '').toList();
    int? color;
    final lengths = <double>[];
    for (final token in tokens) {
      final asNumber = RegExp(r'^[+-]?[\d.]').hasMatch(token);
      if (asNumber) {
        if (token.endsWith('%') || _bareLength(token)) return null;
        lengths.add(host.parseLength(token, 0));
        continue;
      }
      if (color != null) return null;
      color = switch (token.toLowerCase()) {
        'currentcolor' => style.color,
        final named => CssColor.parse(named),
      };
      if (color == null) return null;
    }
    if (lengths.length < 2 || lengths.length > 3) {
      if (lengths.isNotEmpty || tokens.isNotEmpty) return null;
    }
    double at(int index) => switch (index < lengths.length) {
      true => lengths[index],
      false => 0.0,
    };
    final dx = at(0);
    final dy = at(1);
    final radius = at(2);
    if (radius < 0) return null;
    final argb = color ?? style.color;
    return _Step(dx.abs() + dy.abs() + radius * 3, (canvas, image, space) {
      canvas.saveLayer(
        null,
        ui.Paint()
          ..colorFilter = ui.ColorFilter.mode(
            ui.Color(argb),
            ui.BlendMode.srcIn,
          ),
      );
      canvas.translate(dx * space.scaleX, dy * space.scaleY);
      _blurred(canvas, image, radius * space.scaleX, radius * space.scaleY);
      canvas
        ..restore()
        ..drawImage(image, ui.Offset.zero, ui.Paint());
    });
  }

  ui.Rect _region(int filter, ui.Rect? bounds, {required bool userUnits}) {
    double read(int name, double fallback, double basis, double origin) {
      final raw = _attribute(filter, name);
      if (userUnits) {
        if (raw == null) return fallback;
        return host.parseLength(raw, basis);
      }
      final fraction = switch (raw) {
        null => fallback,
        final text when text.trim().endsWith('%') => host.parseLength(text, 1),
        final text => double.tryParse(text.trim()) ?? fallback,
      };
      return origin + fraction * basis;
    }

    if (userUnits) {
      final box = bounds ?? ui.Rect.zero;
      final vw = host.viewportWidth;
      final vh = host.viewportHeight;
      final x = read(_x, box.left - box.width * 0.1, vw, 0);
      final y = read(_y, box.top - box.height * 0.1, vh, 0);
      final w = read(_width, box.width * 1.2, vw, 0);
      final h = read(_height, box.height * 1.2, vh, 0);
      if (_attribute(filter, _x) == null && bounds == null) {
        return ui.Rect.fromLTWH(-0.1 * vw, -0.1 * vh, 1.2 * vw, 1.2 * vh);
      }
      return ui.Rect.fromLTWH(x, y, w, h);
    }
    final box = bounds ?? ui.Rect.zero;
    return ui.Rect.fromLTWH(
      read(_x, -0.1, box.width, box.left),
      read(_y, -0.1, box.height, box.top),
      read(_width, 1.2, box.width, 0),
      read(_height, 1.2, box.height, 0),
    );
  }

  ui.Image _record(_FilterSpace space, void Function(ui.Canvas) paint) =>
      _recordSized(space.width, space.height, paint);

  ui.Image _recordSized(
    int width,
    int height,
    void Function(ui.Canvas) paint,
  ) {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    paint(canvas);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(math.max(1, width), math.max(1, height));
    picture.dispose();
    return image;
  }

  _Result _run(int filter, _FilterSpace space, ui.Image source) {
    final sourceResult = (
      image: source,
      linear: false,
      region: space.pixelRegion,
    );
    final named = <String, _Result>{};
    _Result? last;
    var child = _arena.firstChildIdx[filter];
    while (child != DocumentArena.noNode) {
      if (_isPrimitive(child)) {
        final linear = _linear(child);
        final previous = last;
        _Result resolve(String name) => switch (name) {
          'SourceGraphic' => sourceResult,
          'SourceAlpha' => _alpha(sourceResult, space),
          '' => previous ?? sourceResult,
          _ => named[name] ?? previous ?? sourceResult,
        };

        final fallback = _defaultSubregion(child, space, previous, named);
        final region = _subregion(child, space, fallback);
        final made = _primitive(child, space, region, linear, resolve);
        last = made;
        final name = (_attribute(child, _result) ?? '').trim();
        if (name.isNotEmpty) named[name] = made;
      }
      child = _arena.nextSiblingIdx[child];
    }
    return last ?? sourceResult;
  }

  bool _linear(int primitive) {
    final atom = host
        .styleOf(primitive)
        .rawAtom(
          Prop.colorInterpolationFilters,
        );
    if (atom < 0) return true;
    return _atoms.resolve(atom).trim().toLowerCase() != 'srgb';
  }

  static const Set<String> _standardInputs = {
    'SourceGraphic',
    'SourceAlpha',
    'BackgroundImage',
    'BackgroundAlpha',
    'FillPaint',
    'StrokePaint',
  };

  /// The subregion [primitive] has where its attributes give none, in
  /// pixels of the filter space: the union of the subregions of the results
  /// it reads, or the filter region when it reads none (`feFlood`,
  /// `feImage`, `feTurbulence`), reads what is filtered, or is `feTile`, as
  /// Chrome has it. A tile then repeats what its input covers.
  ui.Rect _defaultSubregion(
    int primitive,
    _FilterSpace space,
    _Result? previous,
    Map<String, _Result> named,
  ) {
    final whole = space.pixelRegion;
    final names = switch (_atoms.resolve(_arena.tagAtom[primitive])) {
      'fetile' || 'feimage' || 'feturbulence' || 'feflood' => null,
      'femerge' => [
        for (
          var node = _arena.firstChildIdx[primitive];
          node != DocumentArena.noNode;
          node = _arena.nextSiblingIdx[node]
        )
          if (_arena.isElement(node) &&
              _atoms.resolve(_arena.tagAtom[node]) == 'femergenode')
            (_attribute(node, _in) ?? '').trim(),
      ],
      'fecomposite' || 'feblend' || 'fedisplacementmap' => [
        (_attribute(primitive, _in) ?? '').trim(),
        (_attribute(primitive, _in2) ?? '').trim(),
      ],
      _ => [(_attribute(primitive, _in) ?? '').trim()],
    };
    if (names == null || names.isEmpty) return whole;
    ui.Rect? union;
    for (final name in names) {
      if (_standardInputs.contains(name)) return whole;
      final read = named[name] ?? previous;
      if (read == null) return whole;
      union = union?.expandToInclude(read.region) ?? read.region;
    }
    return union ?? whole;
  }

  /// The subregion of [primitive] in pixels of the filter space: its `x`,
  /// `y`, `width` and `height`, each in place of that of [fallback], the
  /// subregion it has without them; `x` and `y` move it.
  ui.Rect _subregion(int primitive, _FilterSpace space, ui.Rect fallback) {
    double? read(int name, double basis, double origin) {
      final raw = _attribute(primitive, name);
      if (raw == null) return null;
      if (space.boxUnits) {
        final fraction = switch (raw.trim().endsWith('%')) {
          true => host.parseLength(raw, 1),
          false => double.tryParse(raw.trim()) ?? 0,
        };
        return origin + fraction * basis;
      }
      return host.parseLength(raw, basis);
    }

    final box = space.bounds;
    final vw = switch (space.boxUnits) {
      true => box.width,
      false => host.viewportWidth,
    };
    final vh = switch (space.boxUnits) {
      true => box.height,
      false => host.viewportHeight,
    };
    final originX = switch (space.boxUnits) {
      true => box.left,
      false => 0.0,
    };
    final originY = switch (space.boxUnits) {
      true => box.top,
      false => 0.0,
    };
    final x = read(_x, vw, originX);
    final y = read(_y, vh, originY);
    final width = read(_width, vw, 0);
    final height = read(_height, vh, 0);
    final left = switch (x) {
      final value? => space.toPixelX(value),
      null => fallback.left,
    };
    final top = switch (y) {
      final value? => space.toPixelY(value),
      null => fallback.top,
    };
    final pixelWidth = switch (width) {
      final value? => value * space.scaleX,
      null => fallback.width,
    };
    final pixelHeight = switch (height) {
      final value? => value * space.scaleY,
      null => fallback.height,
    };
    return ui.Rect.fromLTWH(left, top, pixelWidth, pixelHeight);
  }

  /// A length of [primitive] in user units: in the bounding box when
  /// `primitiveUnits` is `objectBoundingBox`.
  (double, double) _pair(
    int primitive,
    int name,
    _FilterSpace space, {
    double fallback = 0,
  }) {
    final raw = _attribute(primitive, name);
    if (raw == null) return (fallback, fallback);
    final parts = [
      for (final part in raw.trim().split(RegExp(r'[\s,]+')))
        ?double.tryParse(part),
    ];
    if (parts.isEmpty) return (fallback, fallback);
    final first = parts.first;
    final second = switch (parts.length) {
      1 => first,
      _ => parts[1],
    };
    if (!space.boxUnits) return (first, second);
    return (first * space.bounds.width, second * space.bounds.height);
  }

  double _number(int primitive, int name, double fallback) =>
      double.tryParse((_attribute(primitive, name) ?? '').trim()) ?? fallback;

  _Result _primitive(
    int primitive,
    _FilterSpace space,
    ui.Rect region,
    bool linear,
    _Result Function(String name) resolve,
  ) {
    _Result input(int attribute) =>
        resolve((_attribute(primitive, attribute) ?? '').trim());
    final name = _atoms.resolve(_arena.tagAtom[primitive]);
    switch (name) {
      case 'feflood':
        final style = host.styleOf(primitive);
        final color = _floodColor(style, linear: linear);
        return _make(space, region, linear, (canvas) {
          canvas.drawRect(region, ui.Paint()..color = color);
        });
      case 'fegaussianblur':
        final source = _inSpace(input(_in), linear: linear, space: space);
        final (writtenX, writtenY) = _deviations(primitive);
        final (deviationX, deviationY) = switch (space.boxUnits) {
          true => (
            writtenX * space.bounds.width,
            writtenY * space.bounds.height,
          ),
          false => (writtenX, writtenY),
        };
        return _make(space, region, linear, (canvas) {
          _blurred(
            canvas,
            source,
            deviationX * space.scaleX,
            deviationY * space.scaleY,
          );
        });
      case 'feoffset':
        final source = _inSpace(input(_in), linear: linear, space: space);
        final offsetY = switch (space.boxUnits) {
          true => _number(primitive, _dy, 0) * space.bounds.height,
          false => _number(primitive, _dy, 0),
        };
        final offsetX = switch (space.boxUnits) {
          true => _number(primitive, _dx, 0) * space.bounds.width,
          false => _number(primitive, _dx, 0),
        };
        return _make(space, region, linear, (canvas) {
          canvas.drawImage(
            source,
            ui.Offset(offsetX * space.scaleX, offsetY * space.scaleY),
            ui.Paint(),
          );
        });
      case 'femerge':
        final layers = <ui.Image>[];
        var node = _arena.firstChildIdx[primitive];
        while (node != DocumentArena.noNode) {
          if (_arena.isElement(node) &&
              _atoms.resolve(_arena.tagAtom[node]) == 'femergenode') {
            final chosen = resolve((_attribute(node, _in) ?? '').trim());
            layers.add(_inSpace(chosen, linear: linear, space: space));
          }
          node = _arena.nextSiblingIdx[node];
        }
        return _make(space, region, linear, (canvas) {
          for (final layer in layers) {
            canvas.drawImage(layer, ui.Offset.zero, ui.Paint());
          }
        });
      case 'fecomposite':
        return _composite(
          primitive,
          space,
          region,
          linear,
          input(_in),
          input(_in2),
        );
      case 'feblend':
        final top = _inSpace(input(_in), linear: linear, space: space);
        final bottom = _inSpace(input(_in2), linear: linear, space: space);
        final mode = _blendMode(
          (_attribute(primitive, _mode) ?? 'normal').trim(),
        );
        return _make(space, region, linear, (canvas) {
          canvas
            ..drawImage(bottom, ui.Offset.zero, ui.Paint())
            ..drawImage(top, ui.Offset.zero, ui.Paint()..blendMode = mode);
        });
      case 'fecolormatrix':
        final source = _inSpace(input(_in), linear: linear, space: space);
        final matrix = SvgColorMatrix.forPrimitive(
          (_attribute(primitive, _type) ?? 'matrix').trim(),
          _attribute(primitive, _values),
        );
        return _make(space, region, linear, (canvas) {
          canvas.drawImage(
            source,
            ui.Offset.zero,
            ui.Paint()..colorFilter = ui.ColorFilter.matrix(matrix),
          );
        });
      case 'fecomponenttransfer':
        final source = _inSpace(input(_in), linear: linear, space: space);
        if (_transfer(primitive, space, region, linear, source)
            case final tabled?) {
          return tabled;
        }
        final matrix = _transferMatrix(primitive);
        return _make(space, region, linear, (canvas) {
          canvas.drawImage(
            source,
            ui.Offset.zero,
            ui.Paint()..colorFilter = ui.ColorFilter.matrix(matrix),
          );
        });
      case 'fedropshadow':
        final source = _inSpace(input(_in), linear: linear, space: space);
        final (deviationX, deviationY) = _pair(
          primitive,
          _stdDeviation,
          space,
          fallback: 2,
        );
        final offsetX =
            _number(primitive, _dx, 2) *
            switch (space.boxUnits) {
              true => space.bounds.width,
              false => 1.0,
            };
        final offsetY =
            _number(primitive, _dy, 2) *
            switch (space.boxUnits) {
              true => space.bounds.height,
              false => 1.0,
            };
        final color = _floodColor(host.styleOf(primitive), linear: linear);
        return _make(space, region, linear, (canvas) {
          canvas.saveLayer(
            null,
            ui.Paint()
              ..colorFilter = ui.ColorFilter.mode(color, ui.BlendMode.srcIn),
          );
          canvas.translate(offsetX * space.scaleX, offsetY * space.scaleY);
          _blurred(
            canvas,
            source,
            math.max(0, deviationX) * space.scaleX,
            math.max(0, deviationY) * space.scaleY,
          );
          canvas
            ..restore()
            ..drawImage(source, ui.Offset.zero, ui.Paint());
        });
      case 'fetile':
        final from = input(_in);
        final source = _inSpace(from, linear: linear, space: space);
        final tile = from.region;
        if (tile.width < 1 || tile.height < 1) {
          return _make(space, region, linear, (_) {});
        }
        final piece = _recordSized(tile.width.ceil(), tile.height.ceil(), (
          canvas,
        ) {
          canvas.drawImageRect(
            source,
            tile,
            ui.Rect.fromLTWH(0, 0, tile.width, tile.height),
            ui.Paint(),
          );
        });
        final shader = ui.ImageShader(
          piece,
          ui.TileMode.repeated,
          ui.TileMode.repeated,
          Float64List.fromList([
            1, 0, 0, 0, //
            0, 1, 0, 0,
            0, 0, 1, 0,
            tile.left, tile.top, 0, 1,
          ]),
          filterQuality: ui.FilterQuality.none,
        );
        return _make(space, region, linear, (canvas) {
          canvas.drawRect(region, ui.Paint()..shader = shader);
        });
      case 'feturbulence':
        return _turbulence(primitive, space, region, linear);
      case 'fediffuselighting':
        return _lighting(
          primitive,
          space,
          region,
          linear,
          resolve,
          specular: false,
        );
      case 'fespecularlighting':
        return _lighting(
          primitive,
          space,
          region,
          linear,
          resolve,
          specular: true,
        );
      case 'femorphology':
        return _morphology(primitive, space, region, linear, resolve);
      case 'feconvolvematrix':
        return _convolve(primitive, space, region, linear, resolve);
      case 'fedisplacementmap':
        return _displacement(primitive, space, region, linear, resolve);
      case 'feimage':
        // What it draws is in sRGB, whatever space the filter works in.
        return _make(space, region, false, (canvas) {
          _image(canvas, primitive, space, region);
        });
      default:
        final passed = input(_in);
        return (
          image: _inSpace(passed, linear: linear, space: space),
          linear: linear,
          region: region,
        );
    }
  }

  /// Draws what a `<feImage>` names into its subregion [region] (pixels):
  /// a picture fitted by its `preserveAspectRatio`, or an element drawn in
  /// the user space of the filtered element moved to the subregion's
  /// corner, as Chrome draws it.
  void _image(
    ui.Canvas canvas,
    int primitive,
    _FilterSpace space,
    ui.Rect region,
  ) {
    final href =
        (_attribute(primitive, _href) ??
                _attribute(primitive, _xlinkHref) ??
                '')
            .trim();
    if (href.isEmpty) return;
    if (href.startsWith('#')) {
      final element = host.elementById(href.substring(1));
      if (element == DocumentArena.noNode) return;
      canvas
        ..scale(space.scaleX, space.scaleY)
        ..translate(region.left / space.scaleX, region.top / space.scaleY);
      host.drawReferenced(canvas, element);
      return;
    }
    final picture = host.pictureAt(href);
    if (picture == null || picture.width <= 0 || picture.height <= 0) return;
    final fit = host.fitViewBox(
      primitive,
      (0, 0, picture.width, picture.height),
      region.width,
      region.height,
    );
    final (originX, originY) = fit.apply(0, 0);
    final (cornerX, cornerY) = fit.apply(picture.width, picture.height);
    final target = ui.Rect.fromLTRB(
      region.left + originX,
      region.top + originY,
      region.left + cornerX,
      region.top + cornerY,
    );
    switch (picture) {
      case SvgRasterEmbedded(:final image):
        canvas.drawImageRect(
          image,
          ui.Rect.fromLTWH(0, 0, picture.width, picture.height),
          target,
          ui.Paint()
            ..filterQuality = host.imageQuality(host.styleOf(primitive)),
        );
      case SvgVectorEmbedded(:final paint):
        paint(canvas, region);
      case SvgBrokenEmbedded():
        // A picture that cannot be had gives the filter nothing.
        break;
    }
  }

  _Result _composite(
    int primitive,
    _FilterSpace space,
    ui.Rect region,
    bool linear,
    _Result first,
    _Result second,
  ) {
    final top = _inSpace(first, linear: linear, space: space);
    final bottom = _inSpace(second, linear: linear, space: space);
    final operator = (_attribute(primitive, _operator) ?? 'over').trim();
    if (operator == 'arithmetic') {
      final k1 = _number(primitive, _k1, 0);
      final k2 = _number(primitive, _k2, 0);
      final k3 = _number(primitive, _k3, 0);
      final k4 = _number(primitive, _k4, 0);
      if (SvgFilterShaders.shader('arithmetic') case final shader?) {
        shader
          ..setFloat(0, space.width.toDouble())
          ..setFloat(1, space.height.toDouble())
          ..setFloat(2, k1)
          ..setFloat(3, k2)
          ..setFloat(4, k3)
          ..setFloat(5, k4)
          ..setImageSampler(0, top)
          ..setImageSampler(1, bottom);
        return _shaded(space, region, linear, shader);
      }
      // Until the shader arrives: a premultiplied color scaled by more than
      // 1 is clamped by its alpha here.
      host.shadersMissing();
      return _make(space, region, linear, (canvas) {
        _scaled(canvas, top, k2);
        _scaled(canvas, bottom, k3);
        if (k1 != 0) {
          canvas.saveLayer(
            null,
            ui.Paint()
              ..blendMode = ui.BlendMode.plus
              ..colorFilter = _scale(k1),
          );
          canvas
            ..drawImage(top, ui.Offset.zero, ui.Paint())
            ..drawImage(
              bottom,
              ui.Offset.zero,
              ui.Paint()..blendMode = ui.BlendMode.modulate,
            )
            ..restore();
        }
        if (k4 > 0) {
          canvas.drawRect(
            region,
            ui.Paint()
              ..color = ui.Color.fromRGBO(255, 255, 255, k4.clamp(0.0, 1.0))
              ..blendMode = ui.BlendMode.plus,
          );
        }
      });
    }
    final mode = switch (operator) {
      'in' => ui.BlendMode.srcIn,
      'out' => ui.BlendMode.srcOut,
      'atop' => ui.BlendMode.srcATop,
      'xor' => ui.BlendMode.xor,
      'lighter' => ui.BlendMode.plus,
      _ => ui.BlendMode.srcOver,
    };
    return _make(space, region, linear, (canvas) {
      canvas.saveLayer(null, ui.Paint());
      canvas
        ..drawImage(bottom, ui.Offset.zero, ui.Paint())
        ..drawImage(top, ui.Offset.zero, ui.Paint()..blendMode = mode)
        ..restore();
    });
  }

  void _scaled(ui.Canvas canvas, ui.Image image, double factor) {
    if (factor <= 0) return;
    canvas.drawImage(
      image,
      ui.Offset.zero,
      ui.Paint()
        ..blendMode = ui.BlendMode.plus
        ..colorFilter = _scale(factor),
    );
  }

  /// Multiplies every channel, alpha too, by [factor]: a premultiplied
  /// color times a number.
  ui.ColorFilter _scale(double factor) => ui.ColorFilter.matrix(<double>[
    1, 0, 0, 0, 0, //
    0, 1, 0, 0, 0,
    0, 0, 1, 0, 0,
    0, 0, 0, factor, 0,
  ]);

  void _blurred(
    ui.Canvas canvas,
    ui.Image image,
    double sigmaX,
    double sigmaY,
  ) {
    if (sigmaX <= 0 && sigmaY <= 0) {
      canvas.drawImage(image, ui.Offset.zero, ui.Paint());
      return;
    }
    canvas.drawImage(
      image,
      ui.Offset.zero,
      ui.Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: math.max(sigmaX, 0.0001),
          sigmaY: math.max(sigmaY, 0.0001),
          tileMode: ui.TileMode.decal,
        ),
    );
  }

  ui.Color _floodColor(ComputedStyle style, {required bool linear}) {
    var argb = style.numberOf(Prop.floodColor).toInt();
    if (style.kindOf(Prop.floodColor) == ValueKind.currentColor) {
      argb = style.color;
    }
    final opacity = style.numberOf(Prop.floodOpacity).clamp(0.0, 1.0);
    final alpha = ((argb >>> 24) & 0xFF) / 255 * opacity;
    double channel(int shift) {
      final value = ((argb >> shift) & 0xFF) / 255;
      if (!linear) return value;
      return switch (value <= 0.04045) {
        true => value / 12.92,
        false => math.pow((value + 0.055) / 1.055, 2.4).toDouble(),
      };
    }

    return ui.Color.from(
      alpha: alpha,
      red: channel(16),
      green: channel(8),
      blue: channel(0),
    );
  }

  ui.BlendMode _blendMode(String mode) => switch (mode) {
    'multiply' => ui.BlendMode.multiply,
    'screen' => ui.BlendMode.screen,
    'darken' => ui.BlendMode.darken,
    'lighten' => ui.BlendMode.lighten,
    'overlay' => ui.BlendMode.overlay,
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
    _ => ui.BlendMode.srcOver,
  };

  /// The `feComponentTransfer` functions that are linear (identity,
  /// `linear`, and `table` or `discrete` with two equal-step values) as one
  /// color matrix; the others are left as identity.
  List<double> _transferMatrix(int primitive) {
    final rows = <String, (double, double)>{};
    var node = _arena.firstChildIdx[primitive];
    while (node != DocumentArena.noNode) {
      if (_arena.isElement(node)) {
        final tag = _atoms.resolve(_arena.tagAtom[node]);
        final channel = switch (tag) {
          'fefuncr' => 'r',
          'fefuncg' => 'g',
          'fefuncb' => 'b',
          'fefunca' => 'a',
          _ => '',
        };
        if (channel.isNotEmpty) rows[channel] = _transferFunction(node);
      }
      node = _arena.nextSiblingIdx[node];
    }
    (double, double) of(String channel) => rows[channel] ?? (1, 0);
    final (rs, ri) = of('r');
    final (gs, gi) = of('g');
    final (bs, bi) = of('b');
    final (alphaScale, ai) = of('a');
    return <double>[
      rs, 0, 0, 0, ri * 255, //
      0, gs, 0, 0, gi * 255,
      0, 0, bs, 0, bi * 255,
      0, 0, 0, alphaScale, ai * 255,
    ];
  }

  (double, double) _transferFunction(int node) {
    final type = (_attribute(node, _type) ?? '').trim();
    switch (type) {
      case 'linear':
        return (_number(node, _slope, 1), _number(node, _intercept, 0));
      case 'table':
        final values = [
          for (final part
              in (_attribute(node, _tableValues) ?? '').trim().split(
                RegExp(r'[\s,]+'),
              ))
            ?double.tryParse(part),
        ];
        if (values.length == 2) return (values[1] - values[0], values[0]);
        if (values.length == 1) return (0, values[0]);
        return (1, 0);
      case 'gamma':
        final amplitude = _number(node, _amplitude, 1);
        final exponent = _number(node, _exponent, 1);
        final offset = _number(node, _offsetAttr, 0);
        if (exponent == 1) return (amplitude, offset);
        return (1, 0);
      default:
        return (1, 0);
    }
  }

  _Result _alpha(_Result source, _FilterSpace space) {
    final image = _record(space, (canvas) {
      canvas.drawImage(
        source.image,
        ui.Offset.zero,
        ui.Paint()
          ..colorFilter = const ui.ColorFilter.matrix(<double>[
            0, 0, 0, 0, 0, //
            0, 0, 0, 0, 0,
            0, 0, 0, 0, 0,
            0, 0, 0, 1, 0,
          ]),
      );
    });
    return (image: image, linear: source.linear, region: source.region);
  }

  /// [result]'s image in linear RGB or sRGB.
  ui.Image _inSpace(
    _Result result, {
    required bool linear,
    required _FilterSpace space,
  }) {
    if (result.linear == linear) return result.image;
    return _record(space, (canvas) {
      canvas.drawImage(
        result.image,
        ui.Offset.zero,
        ui.Paint()
          ..colorFilter = switch (linear) {
            true => const ui.ColorFilter.srgbToLinearGamma(),
            false => const ui.ColorFilter.linearToSrgbGamma(),
          },
      );
    });
  }

  _Result _make(
    _FilterSpace space,
    ui.Rect region,
    bool linear,
    void Function(ui.Canvas canvas) paint,
  ) {
    final image = _record(space, (canvas) {
      canvas.clipRect(region);
      paint(canvas);
    });
    return (image: image, linear: linear, region: region);
  }
}

/// The pixels a filter works in: its region at the resolution it is shown
/// at.
/// One CSS filter function: how far it reaches past what it is given, in
/// user units, and how it paints its result from its input.
final class _Step {
  _Step(this.reach, this.paint);

  final double reach;
  final void Function(ui.Canvas canvas, ui.Image image, _FilterSpace space)
  paint;
}

final class _FilterSpace {
  _FilterSpace({
    required this.region,
    required this.width,
    required this.height,
    required this.scaleX,
    required this.scaleY,
    required this.bounds,
    required this.boxUnits,
    required this.filterRegion,
  });

  /// What the pixels cover in user units: the filter region grown to whole
  /// pixels of the canvas, so what is filtered is drawn on the pixels it is
  /// shown on.
  final ui.Rect region;

  /// The filter region in user units, which results are clipped to.
  final ui.Rect filterRegion;
  final int width;
  final int height;
  final double scaleX;
  final double scaleY;

  /// The bounding box of the filtered element in user units.
  final ui.Rect bounds;

  /// Whether primitive lengths are fractions of [bounds].
  final bool boxUnits;

  /// The filter region in pixels.
  ui.Rect get pixelRegion => ui.Rect.fromLTRB(
    toPixelX(filterRegion.left),
    toPixelY(filterRegion.top),
    toPixelX(filterRegion.right),
    toPixelY(filterRegion.bottom),
  );

  double toPixelX(double user) => (user - region.left) * scaleX;
  double toPixelY(double user) => (user - region.top) * scaleY;
}
