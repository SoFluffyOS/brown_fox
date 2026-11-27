import 'dart:async';

import 'package:fluffy_svg/src/document/document.dart';
import 'package:fluffy_svg/src/text/text.dart';
import 'package:fluffy_svg/src/widgets/render_svg_picture.dart';
import 'package:fluffy_svg/src/widgets/svg_loader.dart';
import 'package:fluffy_svg/src/widgets/svg_picture_cache.dart';
import 'package:fluffy_svg/src/widgets/svg_raster_cache.dart';
import 'package:fluffy_svg/src/widgets/svg_settings.dart';
import 'package:fluffy_svg/src/widgets/svg_source_cache.dart';
import 'package:fluffy_svg/src/widgets/svg_widget_parse.dart';
import 'package:flutter/foundation.dart';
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

  /// The `color` of the root, which `currentColor` in the document reads;
  /// that of [DefaultSvgSettings] when `null`, black without one.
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

  /// The fonts text is set in; those of [DefaultSvgSettings] when `null`.
  final SvgFonts? fonts;

  /// Whether the picture is drawn as a bitmap rasterized once per size and
  /// pixel ratio, as text glyphs are, instead of as vectors each frame. A
  /// picture a filter blurs, as a badge's text shadow, is drawn from a
  /// bitmap either way, so its blur is worked out once.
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

  /// Empties the caches of loaded text, parsed documents and the pictures
  /// and bitmaps drawn from them.
  static void clearCaches() {
    SvgSourceCache.shared.clear();
    SvgCache.shared.clear();
    SvgPictureCache.shared.clear();
    SvgRasterCache.shared.clear();
    SvgImageEmbeds.clearShared();
  }

  /// Readies the process for its first picture, which otherwise pays for
  /// the code and tables of the parser, the cascade and the renderer
  /// meeting their first document: draws a small built-in picture, about
  /// a millisecond of the calling isolate once, so the first picture shown
  /// costs about what later ones do. Call it at a moment of your choosing,
  /// such as before `runApp` or after the first frame; text, whose fonts
  /// the pictures name, is still set up by the first that shows some.
  static void warmUp() => warmUpSvg();

  @override
  State<FluffySvg> createState() => _FluffySvgState();
}

/// What a picture is loaded and parsed from: a change to any part loads it
/// again.
typedef _Source = (
  Object key,
  AssetBundle bundle,
  SvgFonts fonts,
  Color? currentColor,
  bool externalImages,
);

class _FluffySvgState extends State<FluffySvg> {
  SvgImage? _image;
  Color? _tint;
  Object? _error;
  StackTrace? _stackTrace;
  int _generation = 0;
  SvgSettings _settings = const SvgSettings();
  AssetBundle? _bundle;
  _Source? _source;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _settings = DefaultSvgSettings.of(context);
    _bundle = DefaultAssetBundle.of(context);
    _loadIfChanged();
  }

  @override
  void didUpdateWidget(FluffySvg oldWidget) {
    super.didUpdateWidget(oldWidget);
    _loadIfChanged();
  }

  @override
  void reassemble() {
    super.reassemble();
    // A hot reload may have changed the asset or file: read it again.
    final bundle = _bundle;
    if (bundle == null || widget.loader.immediate != null) return;
    SvgSourceCache.shared.evict(widget.loader, bundle);
    _load(bundle);
  }

  void _loadIfChanged() {
    final bundle = _bundle;
    if (bundle == null) return;
    final source = (
      widget.loader.cacheKey,
      bundle,
      widget.fonts ?? _settings.fonts,
      widget.currentColor ?? _settings.currentColor,
      widget.externalImages,
    );
    if (source == _source) return;
    _source = source;
    _load(bundle);
  }

  void _load(AssetBundle bundle) {
    final generation = ++_generation;
    final loader = widget.loader;
    final ready =
        loader.immediate ?? SvgSourceCache.shared.textOf(loader, bundle);
    if (ready != null) {
      _parse(ready);
      return;
    }
    SvgSourceCache.shared
        .load(loader, bundle)
        .then(
          (text) {
            if (!mounted || generation != _generation) return;
            setState(() => _parse(text));
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!mounted || generation != _generation) return;
            setState(() => _fail(error, stackTrace));
          },
        );
  }

  void _parse(String text) {
    final picture = svgWidgetPicture(
      text,
      fonts: widget.fonts ?? _settings.fonts,
      currentColor: widget.currentColor ?? _settings.currentColor,
      base: switch (widget.externalImages) {
        true => widget.loader.cacheKey,
        false => null,
      },
      threshold: _settings.backgroundParseThreshold,
    );
    switch (picture) {
      case final Future<SvgImage?> pending:
        unawaited(_arrive(pending));
      case final SvgImage? image:
        _show(image);
    }
  }

  /// Shows the picture parsed on another isolate; the picture shown before,
  /// if any, stays until it is ready.
  Future<void> _arrive(Future<SvgImage?> pending) async {
    final generation = _generation;
    bool current() => mounted && generation == _generation;
    try {
      final image = await pending;
      if (!current()) return;
      setState(() => _show(image));
    } on Object catch (error, stackTrace) {
      if (!current()) return;
      setState(() => _fail(error, stackTrace));
    }
  }

  void _show(SvgImage? image) {
    if (image == null) {
      _fail(const FormatException('The text holds no <svg> element'), null);
      return;
    }
    _tint = null;
    // A picture painted only in currentColor is tinted as it is drawn: one
    // bitmap serves every color.
    if (widget.currentColor ?? _settings.currentColor case final color?
        when image.usesOnlyCurrentColor) {
      _tint = color;
    }
    _image = image;
    if (image.hasImages) _loadImages(image);
    _error = null;
    _stackTrace = null;
  }

  /// Drops the picture for [error]; without an error builder to show it,
  /// it is reported as `Image` reports a picture it cannot load.
  void _fail(Object error, StackTrace? stackTrace) {
    _image = null;
    _error = error;
    _stackTrace = stackTrace;
    if (widget.errorBuilder != null) return;
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'fluffy_svg',
        context: ErrorDescription('while loading an SVG picture'),
        informationCollector: () => [
          DiagnosticsProperty<SvgLoader>('Loader', widget.loader),
        ],
      ),
    );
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
    final picture = switch (_image) {
      final image? => _SvgPicture(
        image: image,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        alignment: widget.alignment,
        matchTextDirection: widget.matchTextDirection,
        colorFilter: widget.colorFilter,
        tint: _tint,
        rasterize: widget.rasterize,
      ),
      null => SizedBox(
        width: widget.width,
        height: widget.height,
        child: _fallback(context),
      ),
    };
    if (widget.excludeFromSemantics) return picture;
    return Semantics(
      container: widget.semanticsLabel != null,
      image: true,
      label: widget.semanticsLabel ?? '',
      child: picture,
    );
  }

  Widget? _fallback(BuildContext context) =>
      switch ((_error, widget.errorBuilder, widget.placeholderBuilder)) {
        (final failure?, final builder?, _) => builder(
          context,
          failure,
          _stackTrace,
        ),
        (null, _, final builder?) => builder(context),
        _ => null,
      };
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
