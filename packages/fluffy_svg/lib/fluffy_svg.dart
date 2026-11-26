/// SVG for Flutter without a WebView, drawn as Chrome draws it.
///
/// Show a picture with [FluffySvg] (`FluffySvg.asset`, `.file`, `.network`,
/// `.memory`, `.string`), set defaults for a subtree with
/// [DefaultSvgSettings], ready a picture ahead of time with [precacheSvg],
/// or draw one on a canvas with [SvgImage].
///
/// `package:fluffy_svg/engine.dart` holds the renderer's internals for
/// embedding it in an HTML engine; it is not covered by semantic versioning.
library;

export 'package:fluffy_svg/src/document/document.dart'
    show SvgFetcher, SvgImage;
export 'package:fluffy_svg/src/parser/parser.dart' show decodeSvgBytes;
export 'package:fluffy_svg/src/text/text.dart' show PlatformSvgFonts, SvgFonts;
export 'package:fluffy_svg/src/widgets/widgets.dart'
    show
        DefaultSvgSettings,
        FluffySvg,
        SvgAssetLoader,
        SvgBytesLoader,
        SvgErrorBuilder,
        SvgFileLoader,
        SvgLoader,
        SvgNetworkLoader,
        SvgPlaceholderBuilder,
        SvgSettings,
        SvgStringLoader,
        precacheSvg;
