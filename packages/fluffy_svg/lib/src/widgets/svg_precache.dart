import 'dart:async';

import 'package:fluffy_svg/src/text/text.dart';
import 'package:fluffy_svg/src/widgets/svg_loader.dart';
import 'package:fluffy_svg/src/widgets/svg_settings.dart';
import 'package:fluffy_svg/src/widgets/svg_source_cache.dart';
import 'package:fluffy_svg/src/widgets/svg_widget_parse.dart';
import 'package:flutter/widgets.dart';

/// Loads and parses the picture of [loader] ahead of time, as
/// `precacheImage` readies a bitmap, so a `FluffySvg` that shows it later
/// draws it in its first frame.
///
/// The asset bundle and the [SvgSettings] come from [context]; [fonts],
/// [currentColor] and [externalImages] should match the widget's, as a
/// picture parsed with others is cached apart. The future completes when
/// the picture is ready, and never with an error: a failure goes to
/// [onError], or to `FlutterError.reportError` without one.
Future<void> precacheSvg(
  SvgLoader loader,
  BuildContext context, {
  SvgFonts? fonts,
  Color? currentColor,
  bool externalImages = false,
  void Function(Object error, StackTrace? stackTrace)? onError,
}) async {
  final bundle = DefaultAssetBundle.of(context);
  final settings = DefaultSvgSettings.read(context);
  try {
    final text = switch (loader.immediate) {
      final ready? => ready,
      null => await SvgSourceCache.shared.load(loader, bundle),
    };
    final image = await svgWidgetPicture(
      text,
      fonts: fonts ?? settings.fonts,
      currentColor: currentColor ?? settings.currentColor,
      base: switch (externalImages) {
        true => loader.cacheKey,
        false => null,
      },
      threshold: settings.backgroundParseThreshold,
    );
    if (image == null) {
      throw const FormatException('The text holds no <svg> element');
    }
  } on Object catch (error, stackTrace) {
    if (onError case final report?) {
      report(error, stackTrace);
      return;
    }
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'fluffy_svg',
        context: ErrorDescription('while precaching an SVG picture'),
      ),
    );
  }
}
