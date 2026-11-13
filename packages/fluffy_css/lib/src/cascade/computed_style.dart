import 'dart:typed_data';

import 'package:fluffy_css/src/values/values.dart';

/// The resolved value of every property for one element. Immutable and
/// shared: elements with equal styles point at the same instance through the
/// [StylePool]. A length is stored as `percent` of a basis plus `px`.
final class ComputedStyle {
  ComputedStyle(
    this._kinds,
    this._first,
    this._second,
    this.hash,
    this.layoutKey,
  );

  final Uint8List _kinds;
  final Float64List _first;
  final Float64List _second;

  /// Hash of every value, the pool's lookup key.
  final int hash;

  /// Hash of the layout-affecting values only: when two styles share it,
  /// swapping one for the other needs a repaint but no layout.
  final int layoutKey;

  int kindOf(int prop) => _kinds[prop];

  /// The keyword id, number, ARGB color, atom or flags of [prop].
  double numberOf(int prop) => _first[prop];

  /// The percentage part of a length; `1` for a `min()`, `max()` or
  /// `clamp()` that depends on a percentage, so checks for "is a percentage"
  /// hold.
  double percentOf(int prop) => switch (_second[prop] == MathRegistry.marker) {
    true => 1,
    false => _first[prop],
  };

  /// The pixel part of a length.
  double pxOf(int prop) => switch (_second[prop] == MathRegistry.marker) {
    true => 0,
    false => _second[prop],
  };

  int keywordOf(int prop) => _first[prop].toInt();

  /// Whether the alignment keyword of [prop] is `safe`: a box that would
  /// overflow its area stands at its start instead.
  bool isSafe(int prop) =>
      _kinds[prop] == ValueKind.keyword && _second[prop] != 0;

  /// The atom holding the source text of a raw property such as
  /// `grid-template-columns`, or `-1` when it was never set.
  int rawAtom(int prop) => switch (_kinds[prop] == ValueKind.atom) {
    true => _first[prop].toInt(),
    false => -1,
  };

  bool isAuto(int prop) => _kinds[prop] == ValueKind.auto;

  bool isNone(int prop) => _kinds[prop] == ValueKind.none;

  /// Resolves a length against [basis], or [fallback] for `auto` and `none`.
  double lengthOf(int prop, double basis, {double fallback = 0}) {
    if (_kinds[prop] != ValueKind.length) return fallback;
    final second = _second[prop];
    if (second == MathRegistry.marker) {
      return MathRegistry.evaluate(_first[prop].toInt(), basis);
    }
    return _first[prop] * basis / 100 + second;
  }

  /// The display layout lays the box out by: a table row group is laid out
  /// as `contents`, its rows sit in the table, and a `-webkit-box` as a
  /// flex container.
  int get display => switch (keywordOf(Prop.display)) {
    Kw.tableRowGroup ||
    Kw.tableHeaderGroup ||
    Kw.tableFooterGroup => Kw.contents,
    Kw.webkitBox => Kw.flex,
    Kw.webkitInlineBox => Kw.inlineFlex,
    final other => other,
  };

  /// The lines a vertical `-webkit-box` is cut to, 0 when it cuts none.
  int get lineClamp => numberOf(Prop.lineClamp).toInt();

  /// The display as written, row groups included.
  int get specifiedDisplay => keywordOf(Prop.display);

  bool get isDisplayNone => display == Kw.none;

  /// Whether `width` and `height` size the border box: `box-sizing:
  /// border-box`. A `<table>` does so through the user agent sheet; a box
  /// set to `display: table` sizes its content box, as in Chrome.
  bool get sizesBorderBox => boxSizing == Kw.borderBox;

  int get position => keywordOf(Prop.position);

  int get color => _first[Prop.color].toInt();

  int get backgroundColor => _first[Prop.backgroundColor].toInt();

  double get fontSize => _second[Prop.fontSize];

  double get fontWeight => _first[Prop.fontWeight];

  bool get isItalic => keywordOf(Prop.fontStyle) != Kw.normal;

  /// Font family atom, or `-1` for the default.
  int get fontFamilyAtom => switch (_kinds[Prop.fontFamily] == ValueKind.atom) {
    true => _first[Prop.fontFamily].toInt(),
    false => -1,
  };

  /// Line height in pixels for text of this style.
  double get lineHeightPx => switch (_kinds[Prop.lineHeight]) {
    ValueKind.number => _first[Prop.lineHeight] * fontSize,
    ValueKind.length => _second[Prop.lineHeight],
    _ => fontSize * 1.2,
  };

  /// Whether the inherited values that place text, its font, spacing,
  /// wrapping and alignment, are those of [other], so a block's lines do
  /// not change between the two.
  bool sameTextLayout(ComputedStyle other) {
    if (identical(this, other)) return true;
    for (final prop in _textLayoutProps) {
      if (_kinds[prop] != other._kinds[prop] ||
          _first[prop] != other._first[prop] ||
          _second[prop] != other._second[prop]) {
        return false;
      }
    }
    return true;
  }

  /// Whether text in [other] is laid out and drawn as in this style: the
  /// same lines, glyphs, colour, decoration and shadows.
  bool drawsTextLike(ComputedStyle other) {
    if (identical(this, other)) return true;
    for (final prop in _textPaintProps) {
      if (_kinds[prop] != other._kinds[prop] ||
          _first[prop] != other._first[prop] ||
          _second[prop] != other._second[prop]) {
        return false;
      }
    }
    // The text of an inline box fades with its opacity.
    final fadesText =
        opacity != other.opacity &&
        (display == Kw.inline || other.display == Kw.inline);
    if (fadesText) return false;
    return sameTextLayout(other);
  }

  /// Whether text decorated by a box in [other] is decorated as by a box
  /// in this style.
  bool decoratesLike(ComputedStyle other) {
    for (final prop in _decorationProps) {
      if (_kinds[prop] != other._kinds[prop] ||
          _first[prop] != other._first[prop] ||
          _second[prop] != other._second[prop]) {
        return false;
      }
    }
    return color == other.color;
  }

  static const List<int> _decorationProps = [
    Prop.textDecorationLine,
    Prop.textDecorationColor,
    Prop.textDecorationStyle,
    Prop.textDecorationThickness,
    Prop.textUnderlineOffset,
    Prop.textUnderlinePosition,
    Prop.textDecorationSkipInk,
  ];

  static const List<int> _textPaintProps = [
    Prop.color,
    Prop.visibility,
    Prop.backgroundClip,
    Prop.textDecorationLine,
    Prop.textDecorationColor,
    Prop.textDecorationStyle,
    Prop.textDecorationThickness,
    Prop.textUnderlineOffset,
    Prop.textUnderlinePosition,
    Prop.textDecorationSkipInk,
    Prop.textShadow,
  ];

  static final List<int> _textLayoutProps = [
    for (var prop = 0; prop < Prop.count; prop++)
      if (PropertyTable.infos[prop].inherited &&
          PropertyTable.infos[prop].affectsLayout)
        prop,
  ];

  /// `text-align`, `start` and `end` taken to the sides the direction
  /// gives them.
  int get textAlign {
    final align = keywordOf(Prop.textAlign);
    if (keywordOf(Prop.direction) != Kw.rtl) return align;
    // Lines from the right start at the right.
    return switch (align) {
      Kw.start => Kw.right,
      Kw.end => Kw.left,
      _ => align,
    };
  }

  /// `white-space` as `text-wrap-mode` leaves it: a later `text-wrap`
  /// turns wrapping on or off without touching how spaces collapse.
  int get whiteSpace {
    final declared = keywordOf(Prop.whiteSpace);
    return switch ((declared, keywordOf(Prop.textWrapMode))) {
      (Kw.normal || Kw.preLine, Kw.nowrap) => Kw.nowrap,
      (Kw.preWrap || Kw.breakSpaces, Kw.nowrap) => Kw.pre,
      (Kw.nowrap, Kw.wrap) => Kw.normal,
      (Kw.pre, Kw.wrap) => Kw.preWrap,
      _ => declared,
    };
  }

  /// Whether lines are broken to even lengths, as `text-wrap: balance`
  /// asks.
  bool get balancesLines => keywordOf(Prop.textWrapStyle) == Kw.balance;

  int get decorationLine => _first[Prop.textDecorationLine].toInt();

  int get textTransform => keywordOf(Prop.textTransform);

  /// `normal`, `small-caps` or `all-small-caps`.
  int get fontVariantCaps => keywordOf(Prop.fontVariantCaps);

  /// The room added after each character, a percentage taken of the font
  /// size.
  double get letterSpacing => lengthOf(Prop.letterSpacing, fontSize);

  /// The room added to each word separator, a percentage taken of the font
  /// size.
  double get wordSpacing => lengthOf(Prop.wordSpacing, fontSize);

  /// The width of a tab stop: `tab-size` as a number of [spaceWidth]s, or
  /// as the length it is.
  double tabWidth(double spaceWidth) => switch (_kinds[Prop.tabSize]) {
    ValueKind.number => _first[Prop.tabSize] * spaceWidth,
    _ => lengthOf(Prop.tabSize, fontSize),
  };

  double get opacity => _first[Prop.opacity];

  bool get isVisible => keywordOf(Prop.visibility) == Kw.visible;

  int get overflowX => keywordOf(Prop.overflowX);

  int get overflowY => keywordOf(Prop.overflowY);

  bool get clipsContent => overflowX != Kw.visible || overflowY != Kw.visible;

  /// Whether this box is a scroll container: it scrolls on either axis, or
  /// hides what overflows it there, which `overflow: clip` does not make it.
  bool get isScrollContainer => _scrolls(overflowX) || _scrolls(overflowY);

  static bool _scrolls(int overflow) =>
      overflow == Kw.hidden || overflow == Kw.scroll || overflow == Kw.auto;

  int get boxSizing => keywordOf(Prop.boxSizing);

  /// Whether this element is out of normal flow.
  bool get isOutOfFlow => position == Kw.absolute || position == Kw.fixed;

  /// `Kw.left`, `Kw.right` or `Kw.none` for `float`.
  int get floatSide => keywordOf(Prop.float);

  /// Whether this element floats; an out-of-flow box never does.
  bool get isFloat => floatSide != Kw.none && !isOutOfFlow;

  /// `Kw.left`, `Kw.right`, `Kw.both` or `Kw.none` for `clear`.
  int get clearSide => keywordOf(Prop.clear);

  /// The writing mode: `Kw.horizontalTb`, or one of the vertical ones.
  int get writingMode => keywordOf(Prop.writingMode);

  /// Whether lines run vertically.
  bool get writesVertically => writingMode != Kw.horizontalTb;

  /// Copies the lanes of the style into [kinds], [first] and [second], each
  /// lane `prop` taken from lane `from[prop]`, for a style that reads the
  /// same values under other names.
  void copyLanes(
    Uint8List kinds,
    Float64List first,
    Float64List second,
    List<int> from,
  ) {
    for (var prop = 0; prop < Prop.count; prop++) {
      final source = from[prop];
      kinds[prop] = _kinds[source];
      first[prop] = _first[source];
      second[prop] = _second[source];
    }
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ComputedStyle) return false;
    if (hash != other.hash) return false;
    for (var prop = 0; prop < Prop.count; prop++) {
      if (_kinds[prop] != other._kinds[prop] ||
          _first[prop] != other._first[prop] ||
          _second[prop] != other._second[prop]) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => hash;
}
