import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/broken_alt.dart';
import 'package:fluffy_render/src/layout/content_image.dart';
import 'package:fluffy_render/src/layout/control_metrics.dart';
import 'package:fluffy_svg/fluffy_svg.dart';

/// What a `<canvas>` shows: the picture its scripts drew, at the size of its
/// drawing buffer.
abstract interface class CanvasLayer {
  /// The drawing so far, or `null` when nothing was drawn.
  ui.Picture? snapshot();

  /// The size of the drawing buffer, from the element's `width` and `height`.
  int get bufferWidth;
  int get bufferHeight;
}

/// The content size of a replaced element.
///
/// [ratio] says the width and height belong together: when CSS sets only one
/// of them the other follows, as for images.
typedef ReplacedBox = ({double width, double height, bool ratio});

final Expando<SvgVectorEmbedded> _vectorEmbeds = Expando();
final Expando<SvgRasterEmbedded> _rasterEmbeds = Expando();

/// [image] as a picture an SVG `<image>` shows, made once per document.
SvgVectorEmbedded _vectorEmbed(SvgImage image) =>
    _vectorEmbeds[image] ??= SvgVectorEmbedded(
      image.width,
      image.height,
      image.paint,
      hasViewBox: image.hasViewBox,
    );

/// [image] as a picture an SVG `<image>` shows, made once per bitmap.
SvgRasterEmbedded _rasterEmbed(ui.Image image) =>
    _rasterEmbeds[image] ??= SvgRasterEmbedded(image);

/// Supplies natural sizes for elements whose content is not in the tree, such
/// as decoded images. The default knows only what attributes say.
class ReplacedSizes {
  const ReplacedSizes();

  /// Natural size of the image behind [node], once loaded.
  ui.Size? imageSize(int node) => null;

  /// The decoded image behind [node], once loaded, for painting.
  ui.Image? image(int node) => null;

  /// Told that layout reached the picture element [node], whose size its
  /// attributes give: a host starts loading a picture the parser did not,
  /// as one loaded only once it nears the view.
  void reached(int node) {}

  /// The pictures layout reached that wait for the view to near them before
  /// they load, as `loading="lazy"` ones far from it do in Chrome.
  Iterable<int> get waitingForView => const [];

  /// Told that the waiting picture [node] nears the view: it starts
  /// loading.
  void nearView(int node) {}

  /// Whether loading the image behind [node] failed, so a browser shows its
  /// `alt` text instead.
  bool isBroken(int node) => false;

  /// The drawing surface of a `<canvas>` element, if a script asked for one.
  CanvasLayer? canvasLayer(int node) => null;

  /// The vector image behind an `<img>` whose source is an SVG file.
  SvgImage? svgImage(int node) => null;

  /// The vector image at a CSS `url()` that names an SVG file.
  SvgImage? svgForUrl(String url) => null;

  /// The decoded image at a CSS `url()`, once loaded, for backgrounds.
  ui.Image? imageForUrl(String url) => null;

  /// The picture at [url] an `<image>` or `<feImage>` inside the inline
  /// `<svg>` [svg] shows, once loaded: an SVG file as [svgForUrl] gives it,
  /// or a bitmap as [imageForUrl] does, so the page's pictures and those of
  /// its inline SVG share one cache. A host that loads it later paints
  /// [svg] again when it arrives.
  SvgEmbedded? svgEmbed(int svg, String url) {
    if (svgForUrl(url) case final vector?) return _vectorEmbed(vector);
    if (imageForUrl(url) case final bitmap?) return _rasterEmbed(bitmap);
    return null;
  }

  /// The content height of the replaced box [node] laid out [width] wide,
  /// for a box the host draws whose height follows its width, such as a
  /// widget standing in for an element; `null` keeps the height [measure]
  /// gave.
  double? heightAt(DocumentArena arena, int node, double width) => null;

  /// How far below the top of its content the replaced box [node] has its
  /// baseline, for a box the host draws with text in it; `null` stands it
  /// on its bottom margin edge, as a picture.
  double? baselineOf(DocumentArena arena, int node) => null;

  /// The content size of [node] if it is a replaced or form-control element,
  /// otherwise `null`.
  ReplacedBox? measure(DocumentArena arena, int node, ComputedStyle style) {
    final contentUrl = ContentImage.urlOf(arena, node, style);
    if (contentUrl != null) return _urlImage(contentUrl);
    final tag = arena.tagAtom[node];
    final attributeWidth = _pixels(arena, node, Atoms.width);
    final attributeHeight = _pixels(arena, node, Atoms.height);
    switch (tag) {
      case Atoms.img:
        return _image(
          node,
          _unlessSetAside(attributeWidth, style, Atoms.width),
          _unlessSetAside(attributeHeight, style, Atoms.height),
          sourceless: namesNoImage(arena, node),
          attributeRatio: _ratioOf(attributeWidth, attributeHeight),
        );
      case Atoms.input:
        return _input(arena, node, style, attributeWidth, attributeHeight);
      case Atoms.textarea:
        return _textarea(arena, node, style);
      case Atoms.select:
        final fontSize = style.fontSize;
        return (width: fontSize * 8, height: fontSize * 1.2, ratio: false);
    }
    final name = arena.atoms.resolve(tag);
    switch (name) {
      case 'svg':
        return svgBox(
          arena,
          node,
          _svgLength(arena, node, Atoms.width, style),
          _svgLength(arena, node, Atoms.height, style),
        );
      case 'canvas':
        final width = attributeWidth ?? 300;
        final height = attributeHeight ?? 150;
        return (width: width, height: height, ratio: true);
      // Ten and five ems by one, as Chrome's user-agent sheet sizes them.
      case 'progress':
        return (
          width: style.fontSize * 10,
          height: style.fontSize,
          ratio: false,
        );
      case 'meter':
        return (
          width: style.fontSize * 5,
          height: style.fontSize,
          ratio: false,
        );
      case 'video' || 'iframe' || 'audio' || 'embed':
        return (
          width: attributeWidth ?? 300,
          height: attributeHeight ?? 150,
          ratio: false,
        );
      // One with no picture and no fallback content is a box of its own
      // for the plugin Chrome does not have, as big as a frame.
      case 'object':
        return switch (objectPicture(arena, node)) {
          final url? => _objectImage(url, attributeWidth, attributeHeight),
          null when !_holdsFallback(arena, node) => (
            width: attributeWidth ?? 300,
            height: attributeHeight ?? 150,
            ratio: false,
          ),
          null => null,
        };
    }
    return null;
  }

  /// Whether the `<object>` [node] holds fallback content: any child but
  /// white space and `<param>` elements, a comment too, as Chrome reads it.
  static bool _holdsFallback(DocumentArena arena, int node) {
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      final tag = arena.tagAtom[child];
      final nothing = switch (tag) {
        Atoms.text => arena.isBlankText(child),
        Atoms.param => true,
        _ => false,
      };
      if (!nothing) return true;
      child = arena.nextSiblingIdx[child];
    }
    return false;
  }

  /// The address of the picture the `<object>` [node] shows: its `data`,
  /// when its `type` names an image or it has none, or `null`. Whether the
  /// picture loaded decides whether the object shows it or its fallback
  /// content (see [measure]).
  static String? objectPicture(DocumentArena arena, int node) {
    if (arena.atoms.resolve(arena.tagAtom[node]) != 'object') return null;
    final data = arena.attribute(node, arena.atoms.intern('data'))?.trim();
    if (data == null || data.isEmpty) return null;
    final type = arena.attribute(node, arena.atoms.intern('type'))?.trim();
    if (type == null || type.isEmpty) return data;
    if (type.toLowerCase().startsWith('image/')) return data;
    return null;
  }

  /// The content size of an `<object>` that shows the picture at [url], as
  /// an `<img>` of it would have, or `null` while the picture has not
  /// loaded or when it failed, as the object then shows its fallback
  /// content as Chrome does.
  ReplacedBox? _objectImage(
    String url,
    double? attributeWidth,
    double? attributeHeight,
  ) {
    layoutUsesUrl(url);
    final natural = switch (svgForUrl(url)) {
      final vector? => ui.Size(vector.width, vector.height),
      null => naturalSizeForUrl(url),
    };
    if (natural == null || natural.width <= 0 || natural.height <= 0) {
      return null;
    }
    return switch ((attributeWidth, attributeHeight)) {
      (final width?, final height?) => (
        width: width,
        height: height,
        ratio: true,
      ),
      (final width?, null) => (
        width: width,
        height: width * natural.height / natural.width,
        ratio: true,
      ),
      (null, final height?) => (
        width: height * natural.width / natural.height,
        height: height,
        ratio: true,
      ),
      (null, null) => (
        width: natural.width,
        height: natural.height,
        ratio: true,
      ),
    };
  }

  /// A generated box whose `content` is the picture at [url], sized by the
  /// picture; empty until it has loaded.
  ReplacedBox _urlImage(String url) {
    layoutUsesUrl(url);
    final vector = svgForUrl(url);
    if (vector != null) {
      return (width: vector.width, height: vector.height, ratio: true);
    }
    final size = naturalSizeForUrl(url);
    if (size == null) return (width: 0, height: 0, ratio: false);
    return (width: size.width, height: size.height, ratio: true);
  }

  /// Told that layout sizes a box by the picture at [url], so a host knows
  /// that its arrival needs layout again and not only a repaint.
  void layoutUsesUrl(String url) {}

  /// The natural size of the decoded image at a CSS `url()`, once loaded.
  /// A host that keeps a smaller copy answers with the original's size.
  ui.Size? naturalSizeForUrl(String url) {
    final image = imageForUrl(url);
    if (image == null) return null;
    return ui.Size(image.width.toDouble(), image.height.toDouble());
  }

  /// The content size of the `<img>` [node] sized by the `width` and
  /// `height` of the `<source>` [source] whose image it shows, as Chrome
  /// maps a source's dimensions onto its image.
  ReplacedBox sourceSizedImage(
    DocumentArena arena,
    int node,
    int source,
    ComputedStyle style,
  ) {
    final width = _pixels(arena, source, Atoms.width);
    final height = _pixels(arena, source, Atoms.height);
    return _image(
      node,
      _unlessSetAside(width, style, Atoms.width),
      _unlessSetAside(height, style, Atoms.height),
      sourceless: namesNoImage(arena, node),
      attributeRatio: _ratioOf(width, height),
    );
  }

  /// The height over the width the `width` and `height` attributes give,
  /// which stays the picture's ratio until its image is known when the
  /// page sets either size to `auto`; `null` without both.
  static double? _ratioOf(double? width, double? height) =>
      switch ((width, height)) {
        (final width?, final height?) when width > 0 => height / width,
        _ => null,
      };

  /// [pixels], a picture's `width` or `height` [attribute], unless its
  /// [style] sets that size to `auto`.
  static double? _unlessSetAside(
    double? pixels,
    ComputedStyle style,
    int attribute,
  ) => switch (BrokenAlt.setsAside(style, attribute)) {
    true => null,
    false => pixels,
  };

  /// Whether the picture [node] names no image at all: no `src`, no
  /// `srcset` and no `<source>` with one in a `<picture>` around it, so
  /// none will ever load.
  static bool namesNoImage(DocumentArena arena, int node) =>
      !PictureSource.namesImage(arena, node);

  /// A picture with one size given and no image to give the other: while
  /// one may still load, the other follows a square; when none ever will,
  /// as Chrome lays it out, it is 0.
  ReplacedBox _image(
    int node,
    double? attributeWidth,
    double? attributeHeight, {
    required bool sourceless,
    double? attributeRatio,
  }) {
    // Both sizes given: the picture's own size does not matter.
    if ((attributeWidth, attributeHeight) case (final width?, final height?)) {
      reached(node);
      return (width: width, height: height, ratio: true);
    }
    final natural = imageSize(node);
    final naturalWidth = natural?.width;
    final naturalHeight = natural?.height;
    final known =
        naturalWidth != null &&
        naturalHeight != null &&
        naturalWidth > 0 &&
        naturalHeight > 0;
    final keepsRatio = known || attributeRatio != null;
    switch ((attributeWidth, attributeHeight)) {
      case (final width?, null):
        final ratio = switch ((known, attributeRatio, sourceless)) {
          (true, _, _) => (naturalHeight ?? 0) / (naturalWidth ?? 1),
          (false, final given?, _) => given,
          // Nothing loaded gives the other side nothing yet, as in Chrome.
          (false, null, _) => 0.0,
        };
        return (width: width, height: width * ratio, ratio: keepsRatio);
      case (null, final height?):
        final ratio = switch ((known, attributeRatio, sourceless)) {
          (true, _, _) => (naturalWidth ?? 0) / (naturalHeight ?? 1),
          (false, final given?, _) when given > 0 => 1 / given,
          (false, _, _) => 0.0,
        };
        return (width: height * ratio, height: height, ratio: keepsRatio);
    }
    return (width: naturalWidth ?? 0, height: naturalHeight ?? 0, ratio: known);
  }

  /// Whether the `list` of the input [node] names a <datalist>.
  static bool hasDatalist(DocumentArena arena, int node) {
    final list = arena.attribute(node, arena.atoms.intern('list'));
    if (list == null || list.isEmpty) return false;
    final target = arena.elementById(arena.atoms.intern(list));
    return target != DocumentArena.noNode &&
        arena.atoms.resolve(arena.tagAtom[target]) == 'datalist';
  }

  ReplacedBox? _input(
    DocumentArena arena,
    int node,
    ComputedStyle style,
    double? attributeWidth,
    double? attributeHeight,
  ) {
    final type = (arena.attribute(node, Atoms.typeAttr) ?? 'text')
        .toLowerCase();
    final fontSize = style.fontSize;
    switch (type) {
      case 'hidden':
        return (width: 0, height: 0, ratio: false);
      // The theme draws a box 13px square; one the page draws itself has
      // no size of its own.
      case 'checkbox' || 'radio'
          when style.keywordOf(Prop.appearance) == Kw.none:
        return (width: 0, height: 0, ratio: false);
      case 'checkbox' || 'radio':
        return (width: 13, height: 13, ratio: false);
      case 'submit' || 'button' || 'reset':
        final label = buttonLabel(arena, node) ?? '';
        return (
          width: label.length * fontSize * 0.55,
          height: _lineHeightOf(style) ?? fontSize * 1.15,
          ratio: false,
        );
      // Tick marks for the options of a list stand under the track.
      case 'range':
        return (
          width: 129,
          height: switch (hasDatalist(arena, node)) {
            true => 22,
            false => 16,
          },
          ratio: false,
        );
      case 'color':
        return (width: 50, height: 27, ratio: false);
      case 'image':
        return _image(
          node,
          attributeWidth,
          attributeHeight,
          sourceless: false,
        );
    }
    final size =
        int.tryParse(arena.attribute(node, arena.atoms.intern('size')) ?? '') ??
        20;
    // The width allows for one more of the widest glyph, as browsers do.
    final lineHeight = _lineHeightOf(style) ?? 0;
    return (
      width: attributeWidth ?? (size * 0.574 + 1.795) * fontSize,
      height: math.max(fontSize * 1.15, lineHeight),
      ratio: false,
    );
  }

  /// The `line-height` of [style] in pixels, or `null` for `normal`.
  static double? _lineHeightOf(ComputedStyle style) =>
      switch (style.kindOf(Prop.lineHeight)) {
        ValueKind.number => style.numberOf(Prop.lineHeight) * style.fontSize,
        ValueKind.length => style.pxOf(Prop.lineHeight),
        _ => null,
      };

  ReplacedBox _textarea(DocumentArena arena, int node, ComputedStyle style) {
    final cols =
        int.tryParse(arena.attribute(node, arena.atoms.intern('cols')) ?? '') ??
        20;
    final rows =
        int.tryParse(arena.attribute(node, arena.atoms.intern('rows')) ?? '') ??
        2;
    final fontSize = style.fontSize;
    return (
      width: cols * fontSize * 0.55,
      height: rows * fontSize * 1.15,
      ratio: false,
    );
  }

  /// The text an `<input>` button shows, or `null` for any other element.
  String? buttonLabel(DocumentArena arena, int node) {
    if (arena.tagAtom[node] != Atoms.input) return null;
    final type = (arena.attribute(node, Atoms.typeAttr) ?? 'text')
        .toLowerCase();
    return switch (type) {
      'submit' => arena.attribute(node, Atoms.valueAttr) ?? 'Submit',
      'reset' => arena.attribute(node, Atoms.valueAttr) ?? 'Reset',
      'button' => arena.attribute(node, Atoms.valueAttr) ?? '',
      _ => null,
    };
  }

  /// Whether [node] is a control that shows a line of text centred in its
  /// box, which then sits on the baseline of that text among inline boxes.
  bool showsCentredText(DocumentArena arena, int node) =>
      controlKind(arena, node) != null;

  /// The kind of control [node] is when it shows a line of text centred in
  /// its box, or `null`.
  ControlKind? controlKind(DocumentArena arena, int node) {
    final tag = arena.tagAtom[node];
    if (tag == Atoms.select) return ControlKind.select;
    if (tag != Atoms.input) return null;
    final type = (arena.attribute(node, Atoms.typeAttr) ?? 'text')
        .toLowerCase();
    return switch (type) {
      'hidden' ||
      'checkbox' ||
      'radio' ||
      'range' ||
      'color' ||
      'image' => null,
      'submit' || 'reset' || 'button' => ControlKind.button,
      _ => ControlKind.field,
    };
  }

  /// The rows a select shows as a list box, with `multiple` or a `size`
  /// above one, or `null` for a drop-down.
  int? listBoxRows(DocumentArena arena, int node) {
    final rows = int.tryParse(
      arena.attribute(node, arena.atoms.intern('size')) ?? '',
    );
    if (rows != null && rows > 1) return rows;
    final multiple = arena.attribute(node, arena.atoms.intern('multiple'));
    return switch (multiple) {
      null => null,
      _ => rows ?? 4,
    };
  }

  /// Whether [node], styled [style], is a box Chrome stands on the bottom
  /// of its border box rather than of its margin box: a range, or a
  /// checkbox or radio button the theme draws; one the page draws itself
  /// stands on its margin box as a picture does.
  bool standsOnBorderBox(DocumentArena arena, int node, ComputedStyle style) {
    if (arena.tagAtom[node] != Atoms.input) return false;
    final type = (arena.attribute(node, Atoms.typeAttr) ?? 'text')
        .toLowerCase();
    return switch (type) {
      'range' => true,
      'checkbox' || 'radio' => style.keywordOf(Prop.appearance) != Kw.none,
      _ => false,
    };
  }

  /// Whether [node] is a color input, which stands on the bottom of its
  /// swatch ([ControlMetrics.colorSwatchBottom]).
  bool isColorWell(DocumentArena arena, int node) =>
      arena.tagAtom[node] == Atoms.input &&
      (arena.attribute(node, Atoms.typeAttr) ?? '').toLowerCase() == 'color';

  /// Whether [node] is an inline `<svg>` that has a `viewBox` but no size of
  /// its own, which then fills the width of its container.
  bool fillsContainer(DocumentArena arena, int node) {
    if (arena.atoms.resolve(arena.tagAtom[node]) != 'svg') return false;
    if (_pixels(arena, node, Atoms.width) != null) return false;
    if (_pixels(arena, node, Atoms.height) != null) return false;
    return switch (svgViewBox(arena, node)) {
      (final width, final height) => width > 0 && height > 0,
      _ => false,
    };
  }

  /// The size of an inline `<svg>`: its `width` and `height` attributes, or
  /// the shape of its `viewBox`, or 300 by 150.
  ReplacedBox svgBox(
    DocumentArena arena,
    int node,
    double? attributeWidth,
    double? attributeHeight,
  ) {
    final viewBox = svgViewBox(arena, node);
    final ratio = switch (viewBox) {
      (final width, final height) when width > 0 && height > 0 =>
        width / height,
      _ => null,
    };
    switch ((attributeWidth, attributeHeight, ratio)) {
      case (final width?, final height?, _):
        return (width: width, height: height, ratio: true);
      case (final width?, null, final shape?):
        return (width: width, height: width / shape, ratio: true);
      case (null, final height?, final shape?):
        return (width: height * shape, height: height, ratio: true);
      case (final width?, null, null):
        return (width: width, height: 150, ratio: false);
      case (null, final height?, null):
        return (width: 300, height: height, ratio: false);
      case (null, null, final shape?):
        return (width: 300, height: 300 / shape, ratio: true);
    }
    return (width: 300, height: 150, ratio: false);
  }

  /// The `width` or `height` of an `<svg>`, a presentation attribute that
  /// takes any length: em in the element's own font size, absolute units
  /// in pixels. A percentage or a unit that needs the page is left to CSS.
  static double? _svgLength(
    DocumentArena arena,
    int node,
    int attribute,
    ComputedStyle style,
  ) {
    final raw = arena.attribute(node, attribute)?.trim().toLowerCase();
    if (raw == null) return null;
    final match = RegExp(
      r'^(\d*\.?\d+(?:e[+-]?\d+)?)([a-z]*)$',
    ).firstMatch(raw);
    if (match == null) return null;
    final number = double.tryParse(match.group(1) ?? '');
    if (number == null) return null;
    final scale = switch (match.group(2)) {
      '' || 'px' => 1.0,
      'em' => style.fontSize,
      'pt' => 4 / 3,
      'pc' => 16.0,
      'in' => 96.0,
      'cm' => 96 / 2.54,
      'mm' => 96 / 25.4,
      'q' => 96 / 101.6,
      _ => null,
    };
    if (scale == null) return null;
    return number * scale;
  }

  static double? _pixels(DocumentArena arena, int node, int attribute) {
    final raw = arena.attribute(node, attribute);
    if (raw == null) return null;
    final digits = RegExp(r'^\s*(\d+(?:\.\d+)?)').firstMatch(raw);
    if (digits == null || raw.trim().endsWith('%')) return null;
    return double.tryParse(digits.group(1) ?? '');
  }
}
