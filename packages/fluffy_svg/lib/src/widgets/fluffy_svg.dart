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
  /// vectors each frame.
  final bool rasterize;

  /// The fonts of pictures that name none. A host that sets text as a
  /// browser does gives its own here.
  static SvgFonts defaultFonts = SvgFonts.platform;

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
        !identical(oldWidget.fonts, widget.fonts);
    if (changed) _load();
  }

  void _load() {
    final generation = ++_generation;
    final loader = widget.loader;
    final ready = loader.immediate ?? _loaded[loader.cacheKey];
    if (ready != null) {
      _parse(ready);
      return;
    }
    final bundle = DefaultAssetBundle.of(context);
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
    var image = SvgCache.shared.parse(text, fonts: fonts);
    _tint = null;
    if (widget.currentColor case final color? when image != null) {
      // A picture painted only in currentColor is tinted as it is drawn:
      // one bitmap serves every color.
      if (image.usesOnlyCurrentColor) {
        _tint = color;
      } else {
        image = SvgCache.shared.parse(
          text,
          fonts: fonts,
          currentColor: color.toARGB32(),
        );
      }
    }
    _image = image;
    if (image != null && image.hasImages) _loadImages(image);
    _error = switch (image) {
      null => const FormatException('The text holds no <svg> element'),
      _ => null,
    };
    _stackTrace = null;
  }

  void _loadImages(SvgImage image) {
    image.loadImages().then((decoded) {
      if (!decoded) return;
      SvgPictureCache.shared.evict(image);
      SvgRasterCache.shared.evict(image);
      if (mounted && identical(_image, image)) setState(() {});
    });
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
