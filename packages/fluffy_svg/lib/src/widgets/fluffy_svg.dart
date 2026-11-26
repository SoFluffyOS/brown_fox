import 'dart:async';

import 'package:fluffy_svg/src/document/document.dart';
import 'package:fluffy_svg/src/text/text.dart';
import 'package:fluffy_svg/src/widgets/render_svg_picture.dart';
import 'package:fluffy_svg/src/widgets/svg_loader.dart';
import 'package:fluffy_svg/src/widgets/svg_picture_cache.dart';
import 'package:fluffy_svg/src/widgets/svg_raster_cache.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Builds what stands in for a picture while it loads.
typedef SvgPlaceholderBuilder = Widget Function(BuildContext context);

/// Builds what stands in for a picture that failed to load or holds no
/// `<svg>`.
typedef SvgErrorBuilder =
    Widget Function(BuildContext context, Object error, StackTrace? stackTrace);

/// Shows an SVG drawn as Chrome draws it.
///
/// Sized like an `<img>`: [width] and [height] when given, else the
/// picture's own `width` and `height` (or its `viewBox`), its aspect ratio
/// kept, within the constraints. The picture is fitted into that box by
/// [fit] and [alignment]. Parsed documents and the pictures recorded from
/// them are cached for the process, so the same icon in a list is parsed
/// once and replayed at each size it is shown at.
class FluffySvg extends StatefulWidget {
  /// A picture from [loader].
  const FluffySvg(
    this.loader, {
    super.key,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
    this.matchTextDirection = false,
    this.colorFilter,
    this.currentColor,
    this.semanticsLabel,
    this.excludeFromSemantics = false,
    this.placeholderBuilder,
    this.errorBuilder,
    this.fonts,
    this.rasterize = true,
    this.externalImages = false,
  });

  /// A picture from its text.
  FluffySvg.string(
    String source, {
    Key? key,
    double? width,
    double? height,
    BoxFit fit = BoxFit.contain,
    AlignmentGeometry alignment = Alignment.center,
    bool matchTextDirection = false,
    ColorFilter? colorFilter,
    Color? currentColor,
    String? semanticsLabel,
    bool excludeFromSemantics = false,
    SvgPlaceholderBuilder? placeholderBuilder,
    SvgErrorBuilder? errorBuilder,
    SvgFonts? fonts,
    bool rasterize = true,
    bool externalImages = false,
  }) : this(
         SvgStringLoader(source),
         key: key,
         width: width,
         height: height,
         fit: fit,
         alignment: alignment,
         matchTextDirection: matchTextDirection,
         colorFilter: colorFilter,
         currentColor: currentColor,
         semanticsLabel: semanticsLabel,
         excludeFromSemantics: excludeFromSemantics,
         placeholderBuilder: placeholderBuilder,
         errorBuilder: errorBuilder,
         fonts: fonts,
         rasterize: rasterize,
         externalImages: externalImages,
       );

  /// A picture from its UTF-8 (or gzipped) bytes.
  FluffySvg.memory(
    Uint8List bytes, {
    Key? key,
    double? width,
    double? height,
    BoxFit fit = BoxFit.contain,
    AlignmentGeometry alignment = Alignment.center,
    bool matchTextDirection = false,
    ColorFilter? colorFilter,
    Color? currentColor,
    String? semanticsLabel,
    bool excludeFromSemantics = false,
    SvgPlaceholderBuilder? placeholderBuilder,
    SvgErrorBuilder? errorBuilder,
    SvgFonts? fonts,
    bool rasterize = true,
    bool externalImages = false,
  }) : this(
         SvgBytesLoader(bytes),
         key: key,
         width: width,
         height: height,
         fit: fit,
         alignment: alignment,
         matchTextDirection: matchTextDirection,
         colorFilter: colorFilter,
         currentColor: currentColor,
         semanticsLabel: semanticsLabel,
         excludeFromSemantics: excludeFromSemantics,
         placeholderBuilder: placeholderBuilder,
         errorBuilder: errorBuilder,
         fonts: fonts,
         rasterize: rasterize,
         externalImages: externalImages,
       );

  /// A picture from the app's assets, as `Image.asset` finds them.
  FluffySvg.asset(
    String name, {
    Key? key,
    AssetBundle? bundle,
    String? package,
    double? width,
    double? height,
    BoxFit fit = BoxFit.contain,
    AlignmentGeometry alignment = Alignment.center,
    bool matchTextDirection = false,
    ColorFilter? colorFilter,
    Color? currentColor,
    String? semanticsLabel,
    bool excludeFromSemantics = false,
    SvgPlaceholderBuilder? placeholderBuilder,
    SvgErrorBuilder? errorBuilder,
    SvgFonts? fonts,
    bool rasterize = true,
    bool externalImages = false,
  }) : this(
         SvgAssetLoader(name, bundle: bundle, package: package),
         key: key,
         width: width,
         height: height,
         fit: fit,
         alignment: alignment,
         matchTextDirection: matchTextDirection,
         colorFilter: colorFilter,
         currentColor: currentColor,
         semanticsLabel: semanticsLabel,
         excludeFromSemantics: excludeFromSemantics,
         placeholderBuilder: placeholderBuilder,
         errorBuilder: errorBuilder,
         fonts: fonts,
         rasterize: rasterize,
         externalImages: externalImages,
       );

  /// A picture from a file on disk, by its path. Not on the web.
  FluffySvg.file(
    String path, {
    Key? key,
    double? width,
    double? height,
    BoxFit fit = BoxFit.contain,
    AlignmentGeometry alignment = Alignment.center,
    bool matchTextDirection = false,
    ColorFilter? colorFilter,
    Color? currentColor,
    String? semanticsLabel,
    bool excludeFromSemantics = false,
    SvgPlaceholderBuilder? placeholderBuilder,
    SvgErrorBuilder? errorBuilder,
    SvgFonts? fonts,
    bool rasterize = true,
    bool externalImages = false,
  }) : this(
         SvgFileLoader(path),
         key: key,
         width: width,
         height: height,
         fit: fit,
         alignment: alignment,
         matchTextDirection: matchTextDirection,
         colorFilter: colorFilter,
         currentColor: currentColor,
         semanticsLabel: semanticsLabel,
         excludeFromSemantics: excludeFromSemantics,
         placeholderBuilder: placeholderBuilder,
         errorBuilder: errorBuilder,
         fonts: fonts,
         rasterize: rasterize,
         externalImages: externalImages,
       );

  /// A picture from an `http`, `https` or `data:` URL.
  FluffySvg.network(
    String url, {
    Key? key,
    Map<String, String>? headers,
    double? width,
    double? height,
    BoxFit fit = BoxFit.contain,
    AlignmentGeometry alignment = Alignment.center,
    bool matchTextDirection = false,
    ColorFilter? colorFilter,
    Color? currentColor,
    String? semanticsLabel,
    bool excludeFromSemantics = false,
    SvgPlaceholderBuilder? placeholderBuilder,
    SvgErrorBuilder? errorBuilder,
    SvgFonts? fonts,
    bool rasterize = true,
    bool externalImages = false,
  }) : this(
         SvgNetworkLoader(url, headers: headers),
         key: key,
         width: width,
         height: height,
         fit: fit,
         alignment: alignment,
         matchTextDirection: matchTextDirection,
         colorFilter: colorFilter,
         currentColor: currentColor,
         semanticsLabel: semanticsLabel,
         excludeFromSemantics: excludeFromSemantics,
         placeholderBuilder: placeholderBuilder,
         errorBuilder: errorBuilder,
         fonts: fonts,
         rasterize: rasterize,
         externalImages: externalImages,
       );

  /// Where the text comes from.
  final SvgLoader loader;

  /// The width of the box; `null` takes it from the picture.
  final double? width;

  /// The height of the box; `null` takes it from the picture.
  final double? height;

  /// How the picture fills the box.
  final BoxFit fit;

  /// Where the picture stands in the box when it does not fill it.
  final AlignmentGeometry alignment;

  /// Whether the picture is mirrored in right-to-left text.
  final bool matchTextDirection;

  /// Applied to the whole picture, as `ColorFilter.mode(c, BlendMode.srcIn)`
  /// tints an icon.
  final ColorFilter? colorFilter;

  /// The `color` of the root, which `currentColor` in the document reads.
  final Color? currentColor;

  /// What the picture says to accessibility.
  final String? semanticsLabel;

  /// Whether the picture is left out of the semantics tree.
  final bool excludeFromSemantics;

  /// Shown while the text loads; an empty box of the given size otherwise.
  final SvgPlaceholderBuilder? placeholderBuilder;

  /// Shown when the text cannot be loaded or holds no `<svg>`; an empty box
  /// of the given size otherwise.
  final SvgErrorBuilder? errorBuilder;

  /// The fonts text is set in; [defaultFonts] when `null`.
  final SvgFonts? fonts;

  /// Whether the picture is drawn as a bitmap rasterized once per size and
  /// pixel ratio, as text glyphs are (see [SvgRasterCache]), instead of as
  /// vectors each frame. A picture a filter blurs, as a badge's text
  /// shadow, is drawn from a bitmap either way, so its blur is worked out
  /// once.
  final bool rasterize;

  /// Whether `<image>` elements that name a picture by a URL other than
  /// `data:` load it, resolved against where the document came from (the
  /// file's folder, the asset's, the URL's; see [SvgLoader.fetchResource]).
  ///
  /// Off by default, as Chrome draws an SVG shown by an `<img>` or as a
  /// CSS background: it reads only `data:` URLs and fetches nothing else.
  /// On, the picture loads them as an SVG inline in a page does. Pictures
  /// nested in the document by `<image>` read `data:` URLs alone either
  /// way, so documents that embed each other cannot loop.
  final bool externalImages;

  /// The fonts of pictures that name none. A host that sets text as a
  /// browser does gives its own here.
  static SvgFonts defaultFonts = SvgFonts.platform;

  /// Text of at least this many characters is parsed on another isolate
  /// (see [SvgImage.parseInBackground]), so a large file does not hold up
  /// the frames while it is parsed and styled; the picture shows once it
  /// is ready, as one loaded from an asset does, and smaller pictures are
  /// parsed in place and shown in the first frame. `null` parses every
  /// picture in place; 0 parses every picture not yet kept elsewhere.
  static int? backgroundParseThreshold = 32 * 1024;

  /// Empties the caches of parsed documents and recorded pictures.
  static void clearCaches() {
    SvgCache.shared.clear();
    SvgPictureCache.shared.clear();
    SvgRasterCache.shared.clear();
    _FluffySvgState._loaded.clear();
  }

  @override
  State<FluffySvg> createState() => _FluffySvgState();
}

class _FluffySvgState extends State<FluffySvg> {
  /// Text loaded by the loaders that wait, by their keys, so a picture
  /// shown again (an icon scrolled back into a list) is drawn at once.
  static final Map<Object, String> _loaded = {};
  static const int _maxLoaded = 256;

  SvgImage? _image;
  Color? _tint;
  Object? _error;
  StackTrace? _stackTrace;
  int _generation = 0;
  AssetBundle? _bundle;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_image == null && _error == null) _load();
  }

  @override
  void didUpdateWidget(FluffySvg oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed =
        oldWidget.loader.cacheKey != widget.loader.cacheKey ||
        oldWidget.currentColor != widget.currentColor ||
        oldWidget.externalImages != widget.externalImages ||
        !identical(oldWidget.fonts, widget.fonts);
    if (changed) _load();
  }

  void _load() {
    final generation = ++_generation;
    final loader = widget.loader;
    final bundle = DefaultAssetBundle.of(context);
    _bundle = bundle;
    final ready = loader.immediate ?? _loaded[loader.cacheKey];
    if (ready != null) {
      _parse(ready);
      return;
    }
    loader
        .load(bundle)
        .then(
          (text) {
            if (!mounted || generation != _generation) return;
            _loaded.remove(loader.cacheKey);
            _loaded[loader.cacheKey] = text;
            if (_loaded.length > _maxLoaded) _loaded.remove(_loaded.keys.first);
            setState(() => _parse(text));
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!mounted || generation != _generation) return;
            setState(() {
              _image = null;
              _error = error;
              _stackTrace = stackTrace;
            });
          },
        );
  }

  void _parse(String text) {
    final fonts = widget.fonts ?? FluffySvg.defaultFonts;
    final base = switch (widget.externalImages) {
      true => widget.loader.cacheKey,
      false => null,
    };
    final threshold = FluffySvg.backgroundParseThreshold;
    final inBackground =
        threshold != null &&
        text.length >= threshold &&
        !SvgCache.shared.holds(text, fonts: fonts, base: base);
    if (inBackground) {
      unawaited(_parseInBackground(text, fonts, base));
      return;
    }
    var image = SvgCache.shared.parse(text, fonts: fonts, base: base);
    final color = widget.currentColor;
    final recolored =
        color != null && image != null && !image.usesOnlyCurrentColor;
    if (recolored) {
      image = SvgCache.shared.parse(
        text,
        fonts: fonts,
        currentColor: color.toARGB32(),
        base: base,
      );
    }
    _show(image);
  }

  /// Parses [text] on another isolate; the picture shown before, if any,
  /// stays until it is ready.
  Future<void> _parseInBackground(
    String text,
    SvgFonts fonts,
    Object? base,
  ) async {
    final generation = _generation;
    bool current() => mounted && generation == _generation;
    try {
      var image = await SvgCache.shared.parseInBackground(
        text,
        fonts: fonts,
        base: base,
      );
      if (!current()) return;
      final color = widget.currentColor;
      final recolored =
          color != null && image != null && !image.usesOnlyCurrentColor;
      if (recolored) {
        image = await SvgCache.shared.parseInBackground(
          text,
          fonts: fonts,
          currentColor: color.toARGB32(),
          base: base,
        );
        if (!current()) return;
      }
      setState(() => _show(image));
    } on Object catch (error, stackTrace) {
      if (!current()) return;
      setState(() {
        _image = null;
        _error = error;
        _stackTrace = stackTrace;
      });
    }
  }

  void _show(SvgImage? image) {
    _tint = null;
    // A picture painted only in currentColor is tinted as it is drawn: one
    // bitmap serves every color.
    if (widget.currentColor case final color?
        when image != null && image.usesOnlyCurrentColor) {
      _tint = color;
    }
    _image = image;
    if (image != null && image.hasImages) _loadImages(image);
    _error = switch (image) {
      null => const FormatException('The text holds no <svg> element'),
      _ => null,
    };
    _stackTrace = null;
  }

  /// Makes the pictures [image] shows; the picture redraws itself as they
  /// arrive (see [RenderSvgPicture]).
  void _loadImages(SvgImage image) {
    final loader = widget.loader;
    final bundle = _bundle;
    final fetch = switch ((widget.externalImages, bundle)) {
      (true, final from?) => (String href) => loader.fetchResource(href, from),
      _ => null,
    };
    unawaited(image.loadImages(fetch: fetch));
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) {
      final error = _error;
      final fallback = switch ((
        error,
        widget.errorBuilder,
        widget.placeholderBuilder,
      )) {
        (final failure?, final builder?, _) => builder(
          context,
          failure,
          _stackTrace,
        ),
        (null, _, final builder?) => builder(context),
        _ => null,
      };
      return SizedBox(
        width: widget.width,
        height: widget.height,
        child: fallback,
      );
    }
    final picture = _SvgPicture(
      image: image,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      alignment: widget.alignment,
      matchTextDirection: widget.matchTextDirection,
      colorFilter: widget.colorFilter,
      tint: _tint,
      rasterize: widget.rasterize,
    );
    if (widget.excludeFromSemantics) return picture;
    return Semantics(
      container: widget.semanticsLabel != null,
      image: true,
      label: widget.semanticsLabel ?? '',
      child: picture,
    );
  }
}

class _SvgPicture extends LeafRenderObjectWidget {
  const _SvgPicture({
    required this.image,
    required this.width,
    required this.height,
    required this.fit,
    required this.alignment,
    required this.matchTextDirection,
    required this.colorFilter,
    required this.tint,
    required this.rasterize,
  });

  final SvgImage image;
  final double? width;
  final double? height;
  final BoxFit fit;
  final AlignmentGeometry alignment;
  final bool matchTextDirection;
  final ColorFilter? colorFilter;
  final Color? tint;
  final bool rasterize;

  static double _ratio(BuildContext context) =>
      MediaQuery.maybeDevicePixelRatioOf(context) ??
      View.maybeOf(context)?.devicePixelRatio ??
      1;

  @override
  RenderSvgPicture createRenderObject(BuildContext context) => RenderSvgPicture(
    image: image,
    width: width,
    height: height,
    fit: fit,
    alignment: alignment,
    textDirection: Directionality.maybeOf(context),
    matchTextDirection: matchTextDirection,
    colorFilter: colorFilter,
    tint: tint,
    rasterize: rasterize,
    devicePixelRatio: _ratio(context),
  );

  @override
  void updateRenderObject(BuildContext context, RenderSvgPicture renderObject) {
    renderObject
      ..image = image
      ..width = width
      ..height = height
      ..fit = fit
      ..alignment = alignment
      ..textDirection = Directionality.maybeOf(context)
      ..matchTextDirection = matchTextDirection
      ..colorFilter = colorFilter
      ..tint = tint
      ..rasterize = rasterize
      ..devicePixelRatio = _ratio(context);
  }
}
