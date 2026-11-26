import 'package:fluffy_svg/src/text/text.dart';
import 'package:flutter/widgets.dart';

/// Defaults for the [FluffySvg] widgets that do not set their own, given to
/// a subtree by [DefaultSvgSettings].
@immutable
final class SvgSettings {
  /// Settings; the defaults are what a [FluffySvg] uses with none above it.
  const SvgSettings({
    this.fonts = SvgFonts.platform,
    this.currentColor,
    this.backgroundParseThreshold = defaultBackgroundParseThreshold,
  });

  /// The size of text, in characters, from which a picture is parsed on
  /// another isolate by default.
  static const int defaultBackgroundParseThreshold = 32 * 1024;

  /// The fonts `<text>` is set in.
  final SvgFonts fonts;

  /// The color `currentColor` reads where a document sets no `color`;
  /// black when `null`, as Chrome draws an SVG shown by an `<img>`.
  final Color? currentColor;

  /// Text of at least this many characters is parsed and styled on another
  /// isolate, so a large file does not hold up frames; the picture shows
  /// once it is ready. Smaller pictures are parsed in place and drawn in
  /// the first frame. `null` parses every picture in place; 0 parses every
  /// picture not already cached on another isolate.
  final int? backgroundParseThreshold;

  @override
  bool operator ==(Object other) =>
      other is SvgSettings &&
      other.fonts == fonts &&
      other.currentColor == currentColor &&
      other.backgroundParseThreshold == backgroundParseThreshold;

  @override
  int get hashCode =>
      Object.hash(fonts, currentColor, backgroundParseThreshold);
}

/// Gives [settings] to the [FluffySvg] widgets below it, as
/// `DefaultTextStyle` gives a text style: a widget's own `fonts` and
/// `currentColor` win over them.
class DefaultSvgSettings extends InheritedWidget {
  /// Gives [settings] to [child] and the widgets below it.
  const DefaultSvgSettings({
    super.key,
    required this.settings,
    required super.child,
  });

  /// The settings given.
  final SvgSettings settings;

  /// The settings of the closest [DefaultSvgSettings] above [context], or
  /// the defaults; [context] rebuilds when they change.
  static SvgSettings of(BuildContext context) => switch (context
      .dependOnInheritedWidgetOfExactType<DefaultSvgSettings>()) {
    final found? => found.settings,
    null => const SvgSettings(),
  };

  /// The settings above [context], as [of] finds them, without making
  /// [context] depend on them.
  static SvgSettings read(BuildContext context) =>
      switch (context.getInheritedWidgetOfExactType<DefaultSvgSettings>()) {
        final found? => found.settings,
        null => const SvgSettings(),
      };

  @override
  bool updateShouldNotify(DefaultSvgSettings oldWidget) =>
      settings != oldWidget.settings;
}
