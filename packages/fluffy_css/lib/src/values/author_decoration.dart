import 'package:fluffy_css/src/values/properties.dart';

/// The bits of [Prop.authorDecoration]: which parts of a box's decoration a
/// rule of the page, its inline style or a presentational hint set, rather
/// than the user-agent sheet alone, whatever value it set them to.
abstract final class AuthorDecoration {
  /// `background-color` or `background-image`.
  static const int background = 1;

  /// A side's width, style or color, or `border-image`.
  static const int border = 2;

  /// A corner's radius.
  static const int radius = 4;

  /// The bit setting [prop] gives, or 0.
  static int bitOf(int prop) => switch (prop) {
    Prop.backgroundColor || Prop.backgroundImage => background,
    Prop.borderTopWidth ||
    Prop.borderRightWidth ||
    Prop.borderBottomWidth ||
    Prop.borderLeftWidth ||
    Prop.borderTopStyle ||
    Prop.borderRightStyle ||
    Prop.borderBottomStyle ||
    Prop.borderLeftStyle ||
    Prop.borderTopColor ||
    Prop.borderRightColor ||
    Prop.borderBottomColor ||
    Prop.borderLeftColor ||
    Prop.borderImage => border,
    Prop.borderTopLeftRadius ||
    Prop.borderTopRightRadius ||
    Prop.borderBottomRightRadius ||
    Prop.borderBottomLeftRadius ||
    Prop.borderTopLeftRadiusY ||
    Prop.borderTopRightRadiusY ||
    Prop.borderBottomRightRadiusY ||
    Prop.borderBottomLeftRadiusY => radius,
    _ => 0,
  };
}
