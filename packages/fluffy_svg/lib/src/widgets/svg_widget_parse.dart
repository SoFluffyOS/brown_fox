import 'dart:async';
import 'dart:ui';

import 'package:fluffy_svg/src/document/document.dart';
import 'package:fluffy_svg/src/text/text.dart';

/// The picture of [text] as a `FluffySvg` shows it, from [SvgCache.shared]:
/// at once when it is kept or smaller than [threshold] characters, else
/// parsed on another isolate. [currentColor] is the color `currentColor`
/// reads; a picture painted in it alone is parsed without it, as the widget
/// tints it when drawn. [base] tells apart documents whose relative
/// `<image>` references name files beside them.
FutureOr<SvgImage?> svgWidgetPicture(
  String text, {
  required SvgFonts fonts,
  required Color? currentColor,
  required Object? base,
  required int? threshold,
}) {
  final cache = SvgCache.shared;
  final inBackground =
      threshold != null &&
      text.length >= threshold &&
      !cache.holds(text, fonts: fonts, base: base);
  if (inBackground) {
    return _inBackground(
      text,
      fonts: fonts,
      currentColor: currentColor,
      base: base,
    );
  }
  final image = cache.parse(text, fonts: fonts, base: base);
  return switch ((image, currentColor)) {
    (final plain?, final color?) when !plain.usesOnlyCurrentColor =>
      cache.parse(
        text,
        fonts: fonts,
        currentColor: color.toARGB32(),
        base: base,
      ),
    _ => image,
  };
}

Future<SvgImage?> _inBackground(
  String text, {
  required SvgFonts fonts,
  required Color? currentColor,
  required Object? base,
}) async {
  final cache = SvgCache.shared;
  final image = await cache.parseInBackground(text, fonts: fonts, base: base);
  return switch ((image, currentColor)) {
    (final plain?, final color?) when !plain.usesOnlyCurrentColor =>
      cache.parseInBackground(
        text,
        fonts: fonts,
        currentColor: color.toARGB32(),
        base: base,
      ),
    _ => image,
  };
}
