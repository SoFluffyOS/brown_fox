import 'package:fluffy_css/src/values/css_value.dart';
import 'package:fluffy_css/src/values/keywords.dart';

/// How a property's value is written.
enum Grammar {
  keyword,
  length,
  lengthNonNegative,
  lengthAuto,
  lengthNone,
  borderWidth,
  number,
  nonNegativeNumber,
  integerAuto,
  opacity,
  color,
  fontSize,
  fontWeight,
  lineHeight,
  letterSpacing,
  family,
  decorationLine,
  flexBasis,
}

/// One longhand property: its grammar, inheritance and initial value.
final class PropertyInfo {
  const PropertyInfo(
    this.name,
    this.grammar, {
    required this.inherited,
    required this.affectsLayout,
    required this.initial,
    this.keywords,
  });

  final String name;
  final Grammar grammar;
  final bool inherited;

  /// Whether a change can move or resize boxes; otherwise it only repaints.
  final bool affectsLayout;
  final CssValue initial;
  final Set<int>? keywords;
}

/// Longhand property ids, indexes into every computed style lane.
abstract final class Prop {
  static const int display = 0;
  static const int position = 1;
  static const int top = 2;
  static const int right = 3;
  static const int bottom = 4;
  static const int left = 5;
  static const int zIndex = 6;
  static const int visibility = 7;
  static const int opacity = 8;
  static const int overflowX = 9;
  static const int overflowY = 10;
  static const int color = 11;
  static const int backgroundColor = 12;
  static const int fontSize = 13;
  static const int fontWeight = 14;
  static const int fontStyle = 15;
  static const int fontFamily = 16;
  static const int lineHeight = 17;
  static const int textAlign = 18;
  static const int textDecorationLine = 19;
  static const int textTransform = 20;
  static const int letterSpacing = 21;
  static const int whiteSpace = 22;
  static const int verticalAlign = 23;
  static const int cursor = 24;
  static const int listStyleType = 25;
  static const int marginTop = 26;
  static const int marginRight = 27;
  static const int marginBottom = 28;
  static const int marginLeft = 29;
  static const int paddingTop = 30;
  static const int paddingRight = 31;
  static const int paddingBottom = 32;
  static const int paddingLeft = 33;
  static const int borderTopWidth = 34;
  static const int borderRightWidth = 35;
  static const int borderBottomWidth = 36;
  static const int borderLeftWidth = 37;
  static const int borderTopStyle = 38;
  static const int borderRightStyle = 39;
  static const int borderBottomStyle = 40;
  static const int borderLeftStyle = 41;
  static const int borderTopColor = 42;
  static const int borderRightColor = 43;
  static const int borderBottomColor = 44;
  static const int borderLeftColor = 45;
  static const int borderTopLeftRadius = 46;
  static const int borderTopRightRadius = 47;
  static const int borderBottomRightRadius = 48;
  static const int borderBottomLeftRadius = 49;
  static const int width = 50;
  static const int height = 51;
  static const int minWidth = 52;
  static const int minHeight = 53;
  static const int maxWidth = 54;
  static const int maxHeight = 55;
  static const int boxSizing = 56;
  static const int flexDirection = 57;
  static const int flexWrap = 58;
  static const int justifyContent = 59;
  static const int alignItems = 60;
  static const int alignSelf = 61;
  static const int alignContent = 62;
  static const int flexGrow = 63;
  static const int flexShrink = 64;
  static const int flexBasis = 65;
  static const int order = 66;
  static const int rowGap = 67;
  static const int columnGap = 68;
  static const int pointerEvents = 69;
  static const int textOverflow = 70;

  static const int borderSpacing = 71;
  static const int borderCollapse = 72;
  static const int float = 73;
  static const int clear = 74;

  static const int count = 75;
}

abstract final class PropertyTable {
  static const List<PropertyInfo> infos = [
    PropertyInfo(
      'display',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.inline),
      keywords: {
        Kw.none,
        Kw.block,
        Kw.inline,
        Kw.inlineBlock,
        Kw.flex,
        Kw.inlineFlex,
        Kw.listItem,
        Kw.table,
        Kw.tableRow,
        Kw.tableCell,
        Kw.grid,
        Kw.inlineGrid,
        Kw.contents,
      },
    ),
    PropertyInfo(
      'position',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.staticPosition),
      keywords: {
        Kw.staticPosition,
        Kw.relative,
        Kw.absolute,
        Kw.fixed,
        Kw.sticky,
      },
    ),
    PropertyInfo(
      'top',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'right',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'bottom',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'left',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'z-index',
      Grammar.integerAuto,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'visibility',
      Grammar.keyword,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.visible),
      keywords: {Kw.visible, Kw.hidden, Kw.collapse},
    ),
    PropertyInfo(
      'opacity',
      Grammar.opacity,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.number(1),
      keywords: null,
    ),
    PropertyInfo(
      'overflow-x',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.visible),
      keywords: {Kw.visible, Kw.hidden, Kw.scroll, Kw.auto, Kw.clip},
    ),
    PropertyInfo(
      'overflow-y',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.visible),
      keywords: {Kw.visible, Kw.hidden, Kw.scroll, Kw.auto, Kw.clip},
    ),
    PropertyInfo(
      'color',
      Grammar.color,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.color(0xFF000000),
      keywords: null,
    ),
    PropertyInfo(
      'background-color',
      Grammar.color,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.color(0x00000000),
      keywords: null,
    ),
    PropertyInfo(
      'font-size',
      Grammar.fontSize,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.px(16),
      keywords: null,
    ),
    PropertyInfo(
      'font-weight',
      Grammar.fontWeight,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.number(400),
      keywords: null,
    ),
    PropertyInfo(
      'font-style',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.normal),
      keywords: {Kw.normal, Kw.italic, Kw.oblique},
    ),
    PropertyInfo(
      'font-family',
      Grammar.family,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.normal,
      keywords: null,
    ),
    PropertyInfo(
      'line-height',
      Grammar.lineHeight,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.normal,
      keywords: null,
    ),
    PropertyInfo(
      'text-align',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.start),
      keywords: {Kw.left, Kw.right, Kw.center, Kw.justify, Kw.start, Kw.end},
    ),
    PropertyInfo(
      'text-decoration-line',
      Grammar.decorationLine,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.flags(0),
      keywords: null,
    ),
    PropertyInfo(
      'text-transform',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.none),
      keywords: {Kw.none, Kw.uppercase, Kw.lowercase, Kw.capitalize},
    ),
    PropertyInfo(
      'letter-spacing',
      Grammar.letterSpacing,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'white-space',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.normal),
      keywords: {
        Kw.normal,
        Kw.nowrap,
        Kw.pre,
        Kw.preWrap,
        Kw.preLine,
        Kw.breakSpaces,
      },
    ),
    PropertyInfo(
      'vertical-align',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.baseline),
      keywords: {
        Kw.baseline,
        Kw.top,
        Kw.middle,
        Kw.bottom,
        Kw.subscript,
        Kw.superscript,
        Kw.textTop,
        Kw.textBottom,
      },
    ),
    PropertyInfo(
      'cursor',
      Grammar.keyword,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.auto),
      keywords: {
        Kw.auto,
        Kw.defaultCursor,
        Kw.pointer,
        Kw.text,
        Kw.move,
        Kw.notAllowed,
        Kw.grab,
        Kw.crosshair,
        Kw.help,
        Kw.wait,
      },
    ),
    PropertyInfo(
      'list-style-type',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.disc),
      keywords: {
        Kw.disc,
        Kw.circle,
        Kw.square,
        Kw.decimal,
        Kw.lowerAlpha,
        Kw.upperAlpha,
        Kw.lowerRoman,
        Kw.upperRoman,
        Kw.none,
      },
    ),
    PropertyInfo(
      'margin-top',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'margin-right',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'margin-bottom',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'margin-left',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'padding-top',
      Grammar.lengthNonNegative,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'padding-right',
      Grammar.lengthNonNegative,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'padding-bottom',
      Grammar.lengthNonNegative,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'padding-left',
      Grammar.lengthNonNegative,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'border-top-width',
      Grammar.borderWidth,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.px(3),
      keywords: null,
    ),
    PropertyInfo(
      'border-right-width',
      Grammar.borderWidth,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.px(3),
      keywords: null,
    ),
    PropertyInfo(
      'border-bottom-width',
      Grammar.borderWidth,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.px(3),
      keywords: null,
    ),
    PropertyInfo(
      'border-left-width',
      Grammar.borderWidth,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.px(3),
      keywords: null,
    ),
    PropertyInfo(
      'border-top-style',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.none),
      keywords: {
        Kw.none,
        Kw.hidden,
        Kw.solid,
        Kw.dashed,
        Kw.dotted,
        Kw.doubleLine,
        Kw.groove,
        Kw.ridge,
        Kw.inset,
        Kw.outset,
      },
    ),
    PropertyInfo(
      'border-right-style',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.none),
      keywords: {
        Kw.none,
        Kw.hidden,
        Kw.solid,
        Kw.dashed,
        Kw.dotted,
        Kw.doubleLine,
        Kw.groove,
        Kw.ridge,
        Kw.inset,
        Kw.outset,
      },
    ),
    PropertyInfo(
      'border-bottom-style',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.none),
      keywords: {
        Kw.none,
        Kw.hidden,
        Kw.solid,
        Kw.dashed,
        Kw.dotted,
        Kw.doubleLine,
        Kw.groove,
        Kw.ridge,
        Kw.inset,
        Kw.outset,
      },
    ),
    PropertyInfo(
      'border-left-style',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.none),
      keywords: {
        Kw.none,
        Kw.hidden,
        Kw.solid,
        Kw.dashed,
        Kw.dotted,
        Kw.doubleLine,
        Kw.groove,
        Kw.ridge,
        Kw.inset,
        Kw.outset,
      },
    ),
    PropertyInfo(
      'border-top-color',
      Grammar.color,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.currentColor,
      keywords: null,
    ),
    PropertyInfo(
      'border-right-color',
      Grammar.color,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.currentColor,
      keywords: null,
    ),
    PropertyInfo(
      'border-bottom-color',
      Grammar.color,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.currentColor,
      keywords: null,
    ),
    PropertyInfo(
      'border-left-color',
      Grammar.color,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.currentColor,
      keywords: null,
    ),
    PropertyInfo(
      'border-top-left-radius',
      Grammar.lengthNonNegative,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'border-top-right-radius',
      Grammar.lengthNonNegative,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'border-bottom-right-radius',
      Grammar.lengthNonNegative,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'border-bottom-left-radius',
      Grammar.lengthNonNegative,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'width',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'height',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'min-width',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'min-height',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'max-width',
      Grammar.lengthNone,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'max-height',
      Grammar.lengthNone,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'box-sizing',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.contentBox),
      keywords: {Kw.contentBox, Kw.borderBox},
    ),
    PropertyInfo(
      'flex-direction',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.row),
      keywords: {Kw.row, Kw.rowReverse, Kw.column, Kw.columnReverse},
    ),
    PropertyInfo(
      'flex-wrap',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.nowrap),
      keywords: {Kw.nowrap, Kw.wrap, Kw.wrapReverse},
    ),
    PropertyInfo(
      'justify-content',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.flexStart),
      keywords: {
        Kw.flexStart,
        Kw.flexEnd,
        Kw.center,
        Kw.spaceBetween,
        Kw.spaceAround,
        Kw.spaceEvenly,
        Kw.start,
        Kw.end,
        Kw.left,
        Kw.right,
      },
    ),
    PropertyInfo(
      'align-items',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.stretch),
      keywords: {
        Kw.stretch,
        Kw.flexStart,
        Kw.flexEnd,
        Kw.center,
        Kw.baseline,
        Kw.start,
        Kw.end,
        Kw.selfStart,
        Kw.selfEnd,
      },
    ),
    PropertyInfo(
      'align-self',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.auto),
      keywords: {
        Kw.auto,
        Kw.stretch,
        Kw.flexStart,
        Kw.flexEnd,
        Kw.center,
        Kw.baseline,
        Kw.start,
        Kw.end,
        Kw.selfStart,
        Kw.selfEnd,
      },
    ),
    PropertyInfo(
      'align-content',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.stretch),
      keywords: {
        Kw.stretch,
        Kw.flexStart,
        Kw.flexEnd,
        Kw.center,
        Kw.spaceBetween,
        Kw.spaceAround,
        Kw.spaceEvenly,
        Kw.start,
        Kw.end,
      },
    ),
    PropertyInfo(
      'flex-grow',
      Grammar.nonNegativeNumber,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.number(0),
      keywords: null,
    ),
    PropertyInfo(
      'flex-shrink',
      Grammar.nonNegativeNumber,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.number(1),
      keywords: null,
    ),
    PropertyInfo(
      'flex-basis',
      Grammar.flexBasis,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'order',
      Grammar.number,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.number(0),
      keywords: null,
    ),
    PropertyInfo(
      'row-gap',
      Grammar.lengthNonNegative,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'column-gap',
      Grammar.lengthNonNegative,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'pointer-events',
      Grammar.keyword,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.auto),
      keywords: {Kw.auto, Kw.none},
    ),
    PropertyInfo(
      'text-overflow',
      Grammar.keyword,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.clip),
      keywords: {Kw.clip, Kw.ellipsis},
    ),
    PropertyInfo(
      'border-spacing',
      Grammar.lengthNonNegative,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.px(0),
    ),
    PropertyInfo(
      'border-collapse',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.separate),
      keywords: {Kw.separate, Kw.collapse},
    ),
    PropertyInfo(
      'float',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.none),
      keywords: {Kw.none, Kw.left, Kw.right},
    ),
    PropertyInfo(
      'clear',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.none),
      keywords: {Kw.none, Kw.left, Kw.right, Kw.both},
    ),
  ];

  static final Map<String, int> _byName = {
    for (var id = 0; id < infos.length; id++) infos[id].name: id,
  };

  /// The id of the longhand named [name], or `-1`.
  static int idOf(String name) => _byName[name] ?? -1;
}
