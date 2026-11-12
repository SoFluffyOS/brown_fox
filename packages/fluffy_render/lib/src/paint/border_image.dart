import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';

enum _Repeat { stretch, repeat, round, space }

/// A parsed `border-image`: the image, how it is sliced and how its edges fill.
final class _BorderImage {
  _BorderImage(this.source, {required this.gradient});

  /// The image's URL, or the text of the gradient that is the image.
  final String source;

  /// Whether [source] is a gradient function rather than a URL.
  final bool gradient;
  List<String> slice = const ['100%'];
  bool fill = false;

  /// `border-image-width` per side as a multiple of the border width or a
  /// length (a percentage of the border image area, a `calc()` too), or
  /// `null` to use the border widths.
  List<(double?, CssValue?)>? widths;
  _Repeat horizontal = _Repeat.stretch;
  _Repeat vertical = _Repeat.stretch;
}

/// Paints `border-image` with an image or a gradient source, in nine slices.
final class BorderImagePainter {
  BorderImagePainter(this.atoms);

  final AtomTable atoms;
  final Map<int, _BorderImage?> _cache = {};
  final ui.Paint _paint = ui.Paint()..filterQuality = ui.FilterQuality.medium;

  /// The URL of the image of [style]'s `border-image`, or `null` when it has
  /// none or names something other than an image file.
  String? urlOf(ComputedStyle style) => switch (_parsed(style)) {
    final spec? when !spec.gradient => spec.source,
    _ => null,
  };

  /// The text of the gradient that is [style]'s `border-image`, such as
  /// `linear-gradient(red, blue)`, or `null` when it is none. A gradient has
  /// no size of its own: it is drawn as large as the border box.
  String? gradientOf(ComputedStyle style) => switch (_parsed(style)) {
    final spec? when spec.gradient => spec.source,
    _ => null,
  };

  static double _plainPx(CssValue length) => length.px;

  /// Draws the image into the border area of [border], whose sides are
  /// [widths] as top, right, bottom and left. The image has [scale] of its
  /// pixels to each CSS pixel of the picture it is, which the slice numbers
  /// count in. Returns whether it drew.
  bool paint(
    ui.Canvas canvas,
    ComputedStyle style,
    ui.Rect border,
    List<double> widths,
    ui.Image? image, {
    double scale = 1,
    double Function(CssValue length) px = _plainPx,
  }) {
    final spec = _parsed(style);
    if (spec == null || image == null) return false;
    final iw = image.width.toDouble();
    final ih = image.height.toDouble();
    final slices = _slices(spec.slice, iw, ih, scale);
    final sides = _sides(spec, widths, border, px);
    final left = sides[3];
    final right = sides[1];
    final top = sides[0];
    final bottom = sides[2];
    final innerW = border.width - left - right;
    final innerH = border.height - top - bottom;
    final sliceTop = slices[0];
    final sliceRight = slices[1];
    final sliceBottom = slices[2];
    final sliceLeft = slices[3];
    final midSrcW = iw - sliceLeft - sliceRight;
    final midSrcH = ih - sliceTop - sliceBottom;

    void blit(ui.Rect src, ui.Rect dst) {
      if (src.width <= 0 || src.height <= 0) return;
      if (dst.width <= 0 || dst.height <= 0) return;
      canvas.drawImageRect(image, src, dst, _paint);
    }

    final x0 = border.left;
    final y0 = border.top;
    final x1 = border.left + left;
    final y1 = border.top + top;
    final x2 = border.right - right;
    final y2 = border.bottom - bottom;
    blit(
      ui.Rect.fromLTWH(0, 0, sliceLeft, sliceTop),
      ui.Rect.fromLTRB(x0, y0, x1, y1),
    );
    blit(
      ui.Rect.fromLTWH(iw - sliceRight, 0, sliceRight, sliceTop),
      ui.Rect.fromLTRB(x2, y0, border.right, y1),
    );
    blit(
      ui.Rect.fromLTWH(0, ih - sliceBottom, sliceLeft, sliceBottom),
      ui.Rect.fromLTRB(x0, y2, x1, border.bottom),
    );
    blit(
      ui.Rect.fromLTWH(
        iw - sliceRight,
        ih - sliceBottom,
        sliceRight,
        sliceBottom,
      ),
      ui.Rect.fromLTRB(x2, y2, border.right, border.bottom),
    );
    canvas
      ..save()
      ..clipRect(border);
    // Top and bottom edges run along x, scaled to the border's thickness.
    _edge(
      canvas,
      image,
      ui.Rect.fromLTWH(sliceLeft, 0, midSrcW, sliceTop),
      ui.Rect.fromLTRB(x1, y0, x2, y1),
      spec.horizontal,
      true,
      _paint,
    );
    _edge(
      canvas,
      image,
      ui.Rect.fromLTWH(sliceLeft, ih - sliceBottom, midSrcW, sliceBottom),
      ui.Rect.fromLTRB(x1, y2, x2, border.bottom),
      spec.horizontal,
      true,
      _paint,
    );
    _edge(
      canvas,
      image,
      ui.Rect.fromLTWH(0, sliceTop, sliceLeft, midSrcH),
      ui.Rect.fromLTRB(x0, y1, x1, y2),
      spec.vertical,
      false,
      _paint,
    );
    _edge(
      canvas,
      image,
      ui.Rect.fromLTWH(iw - sliceRight, sliceTop, sliceRight, midSrcH),
      ui.Rect.fromLTRB(x2, y1, border.right, y2),
      spec.vertical,
      false,
      _paint,
    );
    if (spec.fill && innerW > 0 && innerH > 0) {
      blit(
        ui.Rect.fromLTWH(sliceLeft, sliceTop, midSrcW, midSrcH),
        ui.Rect.fromLTRB(x1, y1, x2, y2),
      );
    }
    canvas.restore();
    return true;
  }

  /// Fills [dst] with [src]; along the edge the slice is stretched, or tiled
  /// at the border's thickness and centred.
  void _edge(
    ui.Canvas canvas,
    ui.Image image,
    ui.Rect src,
    ui.Rect dst,
    _Repeat repeat,
    bool alongX,
    ui.Paint paint,
  ) {
    if (src.width <= 0 || src.height <= 0) return;
    if (dst.width <= 0 || dst.height <= 0) return;
    if (repeat == _Repeat.stretch) {
      canvas.drawImageRect(image, src, dst, paint);
      return;
    }
    final scale = switch (alongX) {
      true => dst.height / src.height,
      false => dst.width / src.width,
    };
    final tile = switch (alongX) {
      true => src.width * scale,
      false => src.height * scale,
    };
    final length = switch (alongX) {
      true => dst.width,
      false => dst.height,
    };
    if (tile <= 0) return;
    var size = tile;
    var count = (length / tile).ceil();
    var gap = 0.0;
    switch (repeat) {
      case _Repeat.round:
        count = math.max(1, (length / tile).round());
        size = length / count;
      case _Repeat.space:
        count = (length / tile).floor();
        if (count < 1) return;
        gap = switch (count > 1) {
          true => (length - count * tile) / (count - 1),
          false => 0.0,
        };
      case _:
        break;
    }
    if (count > 600) {
      canvas.drawImageRect(image, src, dst, paint);
      return;
    }
    final used = count * size + (count - 1) * gap;
    var cursor = (length - used) / 2;
    canvas
      ..save()
      ..clipRect(dst);
    for (var index = 0; index < count; index++) {
      final target = switch (alongX) {
        true => ui.Rect.fromLTWH(dst.left + cursor, dst.top, size, dst.height),
        false => ui.Rect.fromLTWH(dst.left, dst.top + cursor, dst.width, size),
      };
      canvas.drawImageRect(image, src, target, paint);
      cursor += size + gap;
    }
    canvas.restore();
  }

  static final RegExp _gradientStart = RegExp(
    r'^(-webkit-)?(repeating-)?(linear|radial|conic)-gradient\(',
    caseSensitive: false,
  );

  /// The index of the parenthesis that closes the one at [open] in [text],
  /// or -1 when none does.
  static int _closing(String text, int open) {
    var depth = 0;
    for (var index = open; index < text.length; index++) {
      switch (text.codeUnitAt(index)) {
        case 0x28:
          depth++;
        case 0x29:
          depth--;
          if (depth == 0) return index;
      }
    }
    return -1;
  }

  /// How far the area of [style]'s border image reaches past the border
  /// box, top, right, bottom and left, from `border-image-outset`: a number
  /// counts that many of the border's [widths] on its side, and a length is
  /// worked out by [px].
  List<double> outsetsOf(
    ComputedStyle style,
    List<double> widths,
    double Function(CssValue length) px,
  ) {
    final atom = style.rawAtom(Prop.borderImageOutset);
    if (atom < 0) return const [0, 0, 0, 0];
    final parsed = _outsets[atom] ??= _parseOutsets(atoms.resolve(atom));
    if (parsed.isEmpty) return const [0, 0, 0, 0];
    final list = switch (parsed.length) {
      1 => [parsed[0], parsed[0], parsed[0], parsed[0]],
      2 => [parsed[0], parsed[1], parsed[0], parsed[1]],
      3 => [parsed[0], parsed[1], parsed[2], parsed[1]],
      _ => parsed.take(4).toList(),
    };
    return [
      for (var side = 0; side < 4; side++)
        switch (list[side]) {
          (final number?, _) => number * widths[side],
          (_, final length?) => px(length),
          _ => 0.0,
        },
    ];
  }

  final Map<int, List<(double?, CssValue?)>> _outsets = {};

  static List<(double?, CssValue?)> _parseOutsets(String text) {
    final parsed = <(double?, CssValue?)>[];
    for (final word in ValueParser.tokens(text)) {
      final number = double.tryParse(word);
      if (number != null) {
        parsed.add((number, null));
        continue;
      }
      if (ValueParser.length(word) case final length?) {
        parsed.add((null, length));
      }
    }
    return parsed;
  }

  List<double> _slices(
    List<String> tokens,
    double iw,
    double ih,
    double scale,
  ) {
    double one(String token, double basis) {
      final lower = token.toLowerCase();
      if (lower.endsWith('%')) {
        final number = double.tryParse(lower.substring(0, lower.length - 1));
        return (number ?? 0) / 100 * basis;
      }
      return math.min(basis, (double.tryParse(lower) ?? 0) * scale);
    }

    final values = switch (tokens.length) {
      1 => [tokens[0], tokens[0], tokens[0], tokens[0]],
      2 => [tokens[0], tokens[1], tokens[0], tokens[1]],
      3 => [tokens[0], tokens[1], tokens[2], tokens[1]],
      _ => tokens.take(4).toList(),
    };
    return [
      one(values[0], ih),
      one(values[1], iw),
      one(values[2], ih),
      one(values[3], iw),
    ];
  }

  /// The widths of the border image's sides in [area]: a number counts the
  /// border's [widths], a percentage is of the area's width (left, right) or
  /// height (top, bottom), and [px] works out the rest of a length. Sides
  /// that together pass the area are scaled down to meet, as css-backgrounds
  /// says.
  List<double> _sides(
    _BorderImage spec,
    List<double> widths,
    ui.Rect area,
    double Function(CssValue length) px,
  ) {
    final custom = spec.widths;
    if (custom == null) return widths;
    final list = switch (custom.length) {
      1 => [custom[0], custom[0], custom[0], custom[0]],
      2 => [custom[0], custom[1], custom[0], custom[1]],
      3 => [custom[0], custom[1], custom[2], custom[1]],
      _ => custom.take(4).toList(),
    };
    final sides = [
      for (var side = 0; side < 4; side++)
        math.max(0.0, switch (list[side]) {
          (final number?, _) => number * widths[side],
          (_, final length?) => _lengthIn(
            length,
            switch (side.isEven) {
              true => area.height,
              false => area.width,
            },
            px,
          ),
          _ => 0.0,
        }),
    ];
    var fit = 1.0;
    final across = sides[1] + sides[3];
    final down = sides[0] + sides[2];
    if (across > area.width) fit = math.min(fit, area.width / across);
    if (down > area.height) fit = math.min(fit, area.height / down);
    if (fit == 1) return sides;
    return [for (final side in sides) side * fit];
  }

  static double _lengthIn(
    CssValue length,
    double basis,
    double Function(CssValue length) px,
  ) => switch (length.math) {
    final expression? => expression.evaluate(basis),
    null => length.percent * basis / 100 + px(length),
  };

  _BorderImage? _parsed(ComputedStyle style) {
    final atom = style.rawAtom(Prop.borderImage);
    if (atom < 0) return null;
    if (_cache.containsKey(atom)) return _cache[atom];
    return _cache[atom] = _parse(atoms.resolve(atom).trim());
  }

  _BorderImage? _parse(String text) {
    final int close;
    final _BorderImage spec;
    if (text.toLowerCase().startsWith('url(')) {
      close = text.indexOf(')');
      if (close < 0) return null;
      var inner = text.substring(4, close).trim();
      if (inner.length >= 2 &&
          (inner.startsWith('"') || inner.startsWith("'"))) {
        inner = inner.substring(1, inner.length - 1);
      }
      spec = _BorderImage(inner, gradient: false);
    } else if (_gradientStart.hasMatch(text)) {
      close = _closing(text, text.indexOf('('));
      if (close < 0) return null;
      spec = _BorderImage(text.substring(0, close + 1), gradient: true);
    } else {
      return null;
    }
    // Split at the top level only: a `calc()` keeps its spaces and its
    // division slashes.
    final rest = ValueParser.tokens(text.substring(close + 1));
    final groups = <List<String>>[[]];
    final repeats = <_Repeat>[];
    for (final word in rest) {
      final lower = word.toLowerCase();
      if (lower == '/') {
        groups.add([]);
        continue;
      }
      switch (lower) {
        case 'stretch':
          repeats.add(_Repeat.stretch);
        case 'repeat':
          repeats.add(_Repeat.repeat);
        case 'round':
          repeats.add(_Repeat.round);
        case 'space':
          repeats.add(_Repeat.space);
        case 'fill':
          spec.fill = true;
        case _:
          groups.last.add(lower);
      }
    }
    if (groups[0].isNotEmpty) spec.slice = groups[0];
    if (groups.length > 1 && groups[1].isNotEmpty) {
      final parsed = <(double?, CssValue?)>[];
      for (final word in groups[1]) {
        final number = double.tryParse(word);
        if (number != null) {
          parsed.add((number, null));
          continue;
        }
        if (ValueParser.length(word) case final length?) {
          parsed.add((null, length));
        }
      }
      if (parsed.isNotEmpty) spec.widths = parsed;
    }
    if (repeats.isNotEmpty) {
      spec.horizontal = repeats.first;
      spec.vertical = repeats.last;
    }
    return spec;
  }
}
