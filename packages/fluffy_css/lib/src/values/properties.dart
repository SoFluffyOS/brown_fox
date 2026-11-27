import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/values/css_value.dart';
import 'package:fluffy_css/src/values/keywords.dart';
import 'package:fluffy_css/src/values/text_indent_mode.dart';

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

  /// A whole number.
  integer,
  integerAuto,

  /// `none` or a whole number of at least one.
  integerNone,
  opacity,
  color,
  fontSize,
  fontWeight,
  lineHeight,
  letterSpacing,

  /// A non-negative number of space widths, or a non-negative length.
  tabSize,
  family,
  decorationLine,

  /// `normal`, or the schemes a page supports, kept as normalized text.
  colorScheme,
  flexBasis,

  /// `none`, a color, `currentcolor` or a `url()` reference, for SVG.
  paint,

  /// A length that may also be a bare number, in SVG user units.
  svgLength,

  /// Kept as the trimmed source text, read by whatever uses the property.
  raw,

  /// One of the property's keywords, or a length such as
  /// `vertical-align: -2px`.
  keywordOrLength,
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
  static const int gridTemplateColumns = 75;
  static const int gridTemplateRows = 76;
  static const int gridTemplateAreas = 77;
  static const int gridAutoColumns = 78;
  static const int gridAutoRows = 79;
  static const int gridAutoFlow = 80;
  static const int gridColumnStart = 81;
  static const int gridColumnEnd = 82;
  static const int gridRowStart = 83;
  static const int gridRowEnd = 84;
  static const int justifyItems = 85;
  static const int justifySelf = 86;
  static const int boxShadow = 87;
  static const int backgroundImage = 88;
  static const int backgroundPosition = 89;
  static const int backgroundSize = 90;
  static const int backgroundRepeat = 91;
  static const int transform = 92;
  static const int content = 93;
  static const int textIndent = 94;
  static const int textShadow = 95;
  static const int aspectRatio = 96;
  static const int objectFit = 97;
  static const int wordBreak = 98;
  static const int overflowWrap = 99;
  static const int outlineWidth = 100;
  static const int outlineStyle = 101;
  static const int outlineColor = 102;
  static const int outlineOffset = 103;
  static const int textDecorationColor = 104;
  static const int listStylePosition = 105;
  static const int transformOrigin = 106;
  static const int filter = 107;
  static const int fill = 108;
  static const int stroke = 109;
  static const int strokeWidth = 110;
  static const int strokeLinecap = 111;
  static const int strokeLinejoin = 112;
  static const int strokeMiterlimit = 113;
  static const int strokeDasharray = 114;
  static const int strokeDashoffset = 115;
  static const int fillOpacity = 116;
  static const int strokeOpacity = 117;
  static const int fillRule = 118;
  static const int clipRule = 119;
  static const int stopColor = 120;
  static const int stopOpacity = 121;
  static const int textAnchor = 122;
  static const int clipPath = 123;
  static const int maskImage = 124;
  static const int maskPosition = 125;
  static const int maskSize = 126;
  static const int maskRepeat = 127;
  static const int animationName = 128;
  static const int animationDuration = 129;
  static const int animationTimingFunction = 130;
  static const int animationDelay = 131;
  static const int animationIterationCount = 132;
  static const int animationDirection = 133;
  static const int animationFillMode = 134;
  static const int animationPlayState = 135;
  static const int transitionProperty = 136;
  static const int transitionDuration = 137;
  static const int transitionTimingFunction = 138;
  static const int transitionDelay = 139;
  static const int backgroundClip = 140;
  static const int backdropFilter = 141;
  static const int borderImage = 142;

  static const int containerType = 143;
  static const int containerName = 144;

  static const int fontVariantCaps = 145;

  static const int counterReset = 146;
  static const int counterIncrement = 147;
  static const int counterSet = 148;

  static const int userSelect = 149;

  static const int columnCount = 150;
  static const int columnWidth = 151;

  static const int translate = 152;
  static const int rotate = 153;
  static const int scale = 154;

  static const int scrollBehavior = 155;

  static const int clip = 156;

  /// Anchor positioning: the names an element is an anchor by, the anchor a
  /// positioned box takes by default, the area around it the box goes in,
  /// and the positions it tries when it overflows.
  static const int anchorName = 157;
  static const int positionAnchor = 158;
  static const int positionArea = 159;
  static const int positionTryFallbacks = 160;

  static const int objectPosition = 161;

  /// The direction lines run and stack in, and how glyphs stand in
  /// vertical lines.
  static const int writingMode = 162;
  static const int textOrientation = 163;

  /// The order an anchored box tries its fallbacks in, and when it is
  /// hidden for its anchor or its own overflow.
  static const int positionTryOrder = 164;
  static const int positionVisibility = 165;

  /// The axes of a variable font set by hand: `normal` or a list of tags
  /// with numbers, kept as written.
  static const int fontVariationSettings = 166;

  /// Whether lines wrap, which `white-space` sets too, and how their breaks
  /// are chosen.
  static const int textWrapMode = 167;
  static const int textWrapStyle = 168;

  static const int colorScheme = 169;

  /// What makes a box a stacking context of its own besides `z-index`,
  /// `opacity` and the transforms: `isolation: isolate`, a blend mode, a
  /// promise to change such a property and paint or layout containment.
  static const int isolation = 170;
  static const int mixBlendMode = 171;
  static const int willChange = 172;
  static const int contain = 173;

  /// How each background image blends with the layers under it and the
  /// background colour.
  static const int backgroundBlendMode = 174;

  /// Whether the text of a box in vertical lines is set across in the
  /// room of one upright glyph: `none` or `all`.
  static const int textCombineUpright = 175;

  /// The direction of text in a line, `ltr` or `rtl`, which the
  /// flow-relative properties and `text-align: start` and `end` follow.
  static const int direction = 176;

  /// How the text of an element takes part in the bidirectional ordering of
  /// its paragraph: `normal`, `embed`, `bidi-override`, `isolate`,
  /// `isolate-override` or `plaintext`.
  static const int unicodeBidi = 177;

  /// The room added to each word separator, a length or a percentage of the
  /// font size.
  static const int wordSpacing = 178;

  /// The width of a tab stop, a number of space widths or a length.
  static const int tabSize = 179;

  /// Which gestures a touch may start in the browser: `auto`, `none`,
  /// `manipulation`, or `pan-x`, `pan-y` and `pinch-zoom`, kept as text.
  static const int touchAction = 180;

  /// The point the children's perspective is seen from, kept as text like
  /// `transform-origin`.
  static const int perspectiveOrigin = 181;

  /// How far the viewer stands from the plane of the children: a length,
  /// or `none`.
  static const int perspective = 182;

  /// Whether the children share the box's 3D space (`preserve-3d`) or are
  /// drawn flat into its plane (`flat`).
  static const int transformStyle = 183;

  /// Whether the box shows when turned away from the viewer.
  static const int backfaceVisibility = 184;

  /// Scroll-driven animations: the timeline each animation follows and the
  /// part of it the animation runs over, the scroll and view timelines an
  /// element names, and the names an element makes visible to its subtree.
  static const int animationTimeline = 185;
  static const int animationRangeStart = 186;
  static const int animationRangeEnd = 187;
  static const int scrollTimelineName = 188;
  static const int scrollTimelineAxis = 189;
  static const int viewTimelineName = 190;
  static const int viewTimelineAxis = 191;
  static const int viewTimelineInset = 192;
  static const int timelineScope = 193;

  /// The `hanging` and `each-line` keywords of `text-indent`, as
  /// [TextIndentMode] bits: a longhand of its own that pages cannot name.
  static const int textIndentMode = 194;

  /// 1 on an absolutely positioned box that was inline-level before it was
  /// made a block, which keeps its static position on the line it is met
  /// on: a longhand of its own that pages cannot name.
  static const int inlineOrigin = 195;

  /// How fullwidth CJK punctuation is trimmed: beside other marks by
  /// default, at line starts too, or not at all.
  static const int textSpacingTrim = 196;

  /// How a form control is drawn: as the platform draws it, or as a plain
  /// box when `none`.
  static const int appearance = 197;

  /// The markers drawn at the first, middle and last vertices of an SVG
  /// shape.
  static const int markerStart = 198;
  static const int markerMid = 199;
  static const int markerEnd = 200;

  /// The color and opacity `<feFlood>` and `<feDropShadow>` paint.
  static const int floodColor = 201;
  static const int floodOpacity = 202;

  /// Which baseline of SVG text stands on its `y`.
  static const int dominantBaseline = 203;
  static const int alignmentBaseline = 204;
  static const int baselineShift = 205;

  /// The order fill, stroke and markers of an SVG shape are painted in.
  static const int paintOrder = 206;

  /// The color the light of SVG lighting filters has.
  static const int lightingColor = 207;

  /// `non-scaling-stroke` keeps an SVG stroke's width on screen.
  static const int vectorEffect = 208;

  /// The color space SVG filter primitives work in.
  static const int colorInterpolationFilters = 209;

  /// Whether a scroll container keeps room for its scrollbar while it has
  /// nothing to scroll: `auto`, `stable` or `stable both-edges`.
  static const int scrollbarGutter = 210;

  /// How thick a scrollbar is: `auto`, `thin` or `none`.
  static const int scrollbarWidth = 211;

  /// The OpenType features turned on or off by hand: `normal` or a list of
  /// tags with values, kept as computed (by tag, each once, `1` left out).
  static const int fontFeatureSettings = 212;

  /// Whether a table with a width of its own takes its column widths from
  /// its first row alone (`fixed`) or from all of its content (`auto`).
  static const int tableLayout = 213;

  /// The alternate glyphs text asks for, kept as written: `normal`, or
  /// functions such as `styleset(name)` that `@font-feature-values` rules
  /// give numbers.
  static const int fontVariantAlternates = 214;

  /// 1 on a `display: contents` element whose children are the items of a
  /// flex or grid container, so they are made blocks as its own children
  /// are: a longhand of its own that pages cannot name.
  static const int contentsItems = 215;

  /// How a picture is scaled: smoothly (`auto`), or keeping hard pixel
  /// edges (`pixelated`, `crisp-edges`, SVG's `optimizeSpeed`).
  static const int imageRendering = 216;

  /// The box `transform-origin` and the percentages of an SVG element's
  /// transform refer to: its viewport (`view-box`) or its own bounding box
  /// (`fill-box`, `stroke-box`).
  static const int transformBox = 217;

  /// How a text decoration line is drawn: `solid`, `double`, `dotted`,
  /// `dashed` or `wavy`.
  static const int textDecorationStyle = 218;

  /// How thick a decoration line is: `auto`, `from-font`, or a length or a
  /// percentage of the font size.
  static const int textDecorationThickness = 219;

  /// How far an underline stands from where the font places it.
  static const int textUnderlineOffset = 220;

  /// `auto`, or `under`: an underline below the text's descenders.
  static const int textUnderlinePosition = 221;

  /// Whether underlines and overlines break around the glyphs they cross.
  static const int textDecorationSkipInk = 222;

  /// How an inline box broken over lines is decorated: as one box cut into
  /// pieces (`slice`), or each piece as a whole box (`clone`).
  static const int boxDecorationBreak = 223;

  /// The vertical radii of the corners, `auto` where a corner is a circle
  /// whose vertical radius is its horizontal one: longhands of their own
  /// that pages cannot name, set by the radius properties.
  static const int borderTopLeftRadiusY = 224;
  static const int borderTopRightRadiusY = 225;
  static const int borderBottomRightRadiusY = 226;
  static const int borderBottomLeftRadiusY = 227;

  /// Whether a table's caption stands above it (`top`) or below (`bottom`).
  static const int captionSide = 228;

  /// Whether text sets a variable font's optical size axis to its font
  /// size (`auto`) or leaves it to the font (`none`).
  static const int fontOpticalSizing = 229;

  /// The colour the user agent draws the checked parts of checkboxes,
  /// radio buttons, ranges and progress bars in, or `auto` for its own.
  static const int accentColor = 230;

  /// Which ways the user may resize the box, which shows a resizer in its
  /// corner when it is not `none`.
  static const int resize = 231;

  /// The vertical border spacing of a table, `auto` where it is the
  /// horizontal one: a longhand of its own that pages cannot name, set by
  /// `border-spacing`.
  static const int borderSpacingY = 232;

  /// 1 on an `<img>` whose `display` is `inline`, which is laid out as an
  /// inline block: a broken one in a line shows its `alt` text whatever
  /// size it is given, as Chrome shows it, where one made an inline block
  /// keeps its box. A longhand of its own that pages cannot name.
  static const int replacedInline = 233;

  /// 1 on a box whose `display` is `table-caption`, laid out as a block:
  /// in a table it stands outside the grid, as wide as the table, and only
  /// its min-content width widens the table. A longhand of its own that
  /// pages cannot name.
  static const int tableCaption = 234;

  /// Which of `width` (1) and `height` (2) the page sets to `auto`, which
  /// in Chrome sets aside the size a picture's `width` and `height`
  /// attributes give, as a presentational hint does: a longhand of its own
  /// that pages cannot name.
  static const int autoSizes = 235;

  /// The lines `-webkit-line-clamp` cuts a `-webkit-box` laid out
  /// vertically to, 0 when it cuts none: a longhand of its own that pages
  /// cannot name.
  static const int lineClamp = 236;

  /// `-webkit-line-clamp`: `none` or the lines a vertical `-webkit-box`
  /// shows.
  static const int webkitLineClamp = 237;

  /// `-webkit-box-orient`: `horizontal` or `vertical`.
  static const int webkitBoxOrient = 238;

  /// `quotes`: the marks `open-quote` and `close-quote` write, as written.
  static const int quotes = 239;

  /// `-webkit-locale`: the language of the text, `auto` or a quoted tag,
  /// which an element's `lang` attribute gives it; it picks the fonts of
  /// generic families and fallback, and how text is shaped.
  static const int webkitLocale = 240;

  /// `background-attachment`: per layer, `scroll`, `fixed` (placed against
  /// the viewport) or `local`, as written.
  static const int backgroundAttachment = 241;

  /// Which of a box's background, border and corners a page's own rules
  /// set, as [AuthorDecoration] bits: Chrome draws a form control the page
  /// decorated so by its CSS rather than as the platform does. A longhand
  /// of its own that pages cannot name.
  static const int authorDecoration = 242;

  /// `-webkit-text-fill-color`: the color glyphs are filled with, the text
  /// color (`currentcolor`) unless set; it inherits apart from `color`.
  static const int textFillColor = 243;

  /// `break-inside`: whether a box may be split between columns or pages,
  /// `auto`, or `avoid`, `avoid-column`, `avoid-page`, `avoid-region`, as
  /// written; `page-break-inside` sets it too.
  static const int breakInside = 244;

  /// `scroll-padding-*` and `scroll-margin-*`: how far in from a scroll
  /// container's edges, and out from a box's, scrolling to it stops. Kept
  /// for `@supports` and the cascade; no scrolling here reads them.
  static const int scrollPaddingTop = 245;
  static const int scrollPaddingRight = 246;
  static const int scrollPaddingBottom = 247;
  static const int scrollPaddingLeft = 248;
  static const int scrollMarginTop = 249;
  static const int scrollMarginRight = 250;
  static const int scrollMarginBottom = 251;
  static const int scrollMarginLeft = 252;

  /// The figures text asks for, kept as written: `normal`, or keywords
  /// such as `tabular-nums` that turn on OpenType features.
  static const int fontVariantNumeric = 253;

  /// The ligatures text asks for, kept as written: `normal`, `none`, or
  /// keywords such as `no-common-ligatures` that turn OpenType features on
  /// or off.
  static const int fontVariantLigatures = 254;

  /// Whether text is kerned, kept as written: `auto`, `normal`, which turns
  /// the OpenType kerning on, or `none`, which turns it off.
  static const int fontKerning = 255;

  /// The box each background image layer is placed against, a comma list
  /// as written: `padding-box`, the initial one, `border-box` or
  /// `content-box`.
  static const int backgroundOrigin = 256;

  /// The picture a list item's marker shows, kept as written: `none` or
  /// an image.
  static const int listStyleImage = 257;

  /// Whether a box's contents are drawn and sized: `visible`, `auto` or
  /// `hidden`, which skips them and contains the box's size.
  static const int contentVisibility = 258;

  /// The width and the height a box that contains its size takes as if
  /// its content were that size: `none` or a length.
  static const int containIntrinsicWidth = 259;
  static const int containIntrinsicHeight = 260;

  /// How strictly lines break: `auto`, `loose`, `normal`, `strict`, or
  /// `anywhere`, which breaks between any two characters.
  static const int lineBreak = 261;

  /// Chrome's old flexible box, `display: -webkit-box`: where its boxes
  /// stand along it (`start`, `end`, `center`, `justify`) and across it
  /// (`start`, `end`, `center`, `baseline`, `stretch`), whether they run
  /// reversed, and each box's share of the room left or missing and its
  /// place in the order.
  static const int webkitBoxPack = 262;
  static const int webkitBoxAlign = 263;
  static const int webkitBoxDirection = 264;
  static const int webkitBoxFlex = 265;
  static const int webkitBoxOrdinalGroup = 266;

  /// What the browser may make up for a font that lacks a face, kept as
  /// written: `none`, or `weight`, `style`, `small-caps` and `position`.
  /// Unset, all of them.
  static const int fontSynthesis = 267;

  /// How a multi-column box shares its content out: `balance`, evenly, or
  /// `auto`, filling each column in turn to the box's height.
  static const int columnFill = 268;

  /// The box each mask layer is placed against and the one it is clipped
  /// to, and how it combines with the layers under it, comma lists as
  /// written; unset, the border box and `add`.
  static const int maskOrigin = 269;
  static const int maskClip = 270;
  static const int maskComposite = 271;

  /// A bit for each side, top first, whose inset, outset, groove or ridge
  /// border has `currentcolor` for its color: Chrome shades such a side
  /// from rgb(238, 238, 238), not from the color, which the side still
  /// computes to. A longhand of its own that pages cannot name.
  static const int borderDefaultShade = 272;

  /// The fewest lines of a paragraph left at the foot of a column and taken
  /// to the head of the next where it breaks between them.
  static const int orphans = 273;
  static const int widows = 274;

  /// `all` for a box that stands across a multi-column container's columns
  /// between rows of them; `none`.
  static const int columnSpan = 275;

  /// The rule drawn between two columns of a multi-column container that
  /// both hold content: its width, style and color, as a border side's.
  static const int columnRuleWidth = 276;
  static const int columnRuleStyle = 277;
  static const int columnRuleColor = 278;

  /// How the last line of a paragraph and each line a forced break ends
  /// are aligned: `auto` (as `text-align`, `justify` taken as `start`),
  /// `start`, `end`, `left`, `right`, `center` or `justify`.
  static const int textAlignLast = 279;

  /// Whether words break at their soft hyphens (`manual`, `auto`) or not
  /// at all (`none`).
  static const int hyphens = 280;

  /// How far a border image's area reaches past the border box on each
  /// side: lengths, or numbers of border widths.
  static const int borderImageOutset = 281;

  /// How text is drawn: `geometricPrecision` asks for glyphs at their
  /// exact outlines, unhinted.
  static const int textRendering = 282;

  /// How SVG shapes are drawn: `crispEdges` and `optimizeSpeed` without
  /// anti-aliasing.
  static const int shapeRendering = 283;

  static const int count = 284;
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
        Kw.tableRowGroup,
        Kw.tableHeaderGroup,
        Kw.tableFooterGroup,
        Kw.tableCell,
        Kw.tableCaption,
        Kw.grid,
        Kw.inlineGrid,
        Kw.inlineTable,
        Kw.contents,
        Kw.flowRoot,
        Kw.webkitBox,
        Kw.webkitInlineBox,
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
      initial: CssValue(ValueKind.length, px: 16, number: 4),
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
      keywords: {
        Kw.left,
        Kw.right,
        Kw.center,
        Kw.justify,
        Kw.start,
        Kw.end,
        Kw.webkitCenter,
        Kw.webkitLeft,
        Kw.webkitRight,
        Kw.matchParent,
      },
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
      initial: CssValue.keyword(Kw.normal),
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
      Grammar.keywordOrLength,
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
        Kw.grabbing,
        Kw.zoomIn,
        Kw.zoomOut,
        Kw.progress,
        Kw.cell,
        Kw.copy,
        Kw.alias,
        Kw.contextMenu,
        Kw.noDrop,
        Kw.allScroll,
        Kw.colResize,
        Kw.rowResize,
        Kw.nResize,
        Kw.eResize,
        Kw.sResize,
        Kw.wResize,
        Kw.neResize,
        Kw.nwResize,
        Kw.seResize,
        Kw.swResize,
        Kw.ewResize,
        Kw.nsResize,
        Kw.neswResize,
        Kw.nwseResize,
        Kw.verticalText,
        Kw.none,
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
        Kw.decimalLeadingZero,
        Kw.lowerLatin,
        Kw.upperLatin,
        Kw.lowerGreek,
        Kw.none,
        Kw.disclosureOpen,
        Kw.disclosureClosed,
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
      initial: CssValue.keyword(Kw.normal),
      keywords: {
        Kw.normal,
        Kw.stretch,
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
      initial: CssValue.keyword(Kw.normal),
      keywords: {
        Kw.normal,
        Kw.stretch,
        Kw.flexStart,
        Kw.flexEnd,
        Kw.center,
        Kw.baseline,
        Kw.lastBaseline,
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
        Kw.normal,
        Kw.stretch,
        Kw.flexStart,
        Kw.flexEnd,
        Kw.center,
        Kw.anchorCenter,
        Kw.baseline,
        Kw.lastBaseline,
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
      initial: CssValue.keyword(Kw.normal),
      keywords: {
        Kw.normal,
        Kw.baseline,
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
      Grammar.integer,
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
      initial: CssValue.normal,
      keywords: null,
    ),
    PropertyInfo(
      'column-gap',
      Grammar.lengthNonNegative,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.normal,
      keywords: null,
    ),
    PropertyInfo(
      'pointer-events',
      Grammar.keyword,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.auto),
      keywords: {
        Kw.auto,
        Kw.none,
        Kw.visiblePainted,
        Kw.visibleFill,
        Kw.visibleStroke,
        Kw.visible,
        Kw.painted,
        Kw.fill,
        Kw.stroke,
        Kw.all,
      },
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
      keywords: {Kw.none, Kw.left, Kw.right, Kw.inlineStart, Kw.inlineEnd},
    ),
    PropertyInfo(
      'clear',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.none),
      keywords: {
        Kw.none,
        Kw.left,
        Kw.right,
        Kw.both,
        Kw.inlineStart,
        Kw.inlineEnd,
      },
    ),
    PropertyInfo(
      'grid-template-columns',
      Grammar.raw,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'grid-template-rows',
      Grammar.raw,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'grid-template-areas',
      Grammar.raw,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'grid-auto-columns',
      Grammar.raw,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'grid-auto-rows',
      Grammar.raw,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'grid-auto-flow',
      Grammar.raw,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'grid-column-start',
      Grammar.raw,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'grid-column-end',
      Grammar.raw,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'grid-row-start',
      Grammar.raw,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'grid-row-end',
      Grammar.raw,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'justify-items',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.normal),
      keywords: {
        Kw.normal,
        Kw.stretch,
        Kw.flexStart,
        Kw.flexEnd,
        Kw.center,
        Kw.baseline,
        Kw.lastBaseline,
        Kw.start,
        Kw.end,
        Kw.selfStart,
        Kw.selfEnd,
        Kw.left,
        Kw.right,
        Kw.auto,
      },
    ),
    PropertyInfo(
      'justify-self',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.auto),
      keywords: {
        Kw.normal,
        Kw.stretch,
        Kw.flexStart,
        Kw.flexEnd,
        Kw.center,
        Kw.anchorCenter,
        Kw.baseline,
        Kw.lastBaseline,
        Kw.start,
        Kw.end,
        Kw.selfStart,
        Kw.selfEnd,
        Kw.left,
        Kw.right,
        Kw.auto,
      },
    ),
    PropertyInfo(
      'box-shadow',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'background-image',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'background-position',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'background-size',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'background-repeat',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'transform',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'content',
      Grammar.raw,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'text-indent',
      Grammar.length,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'text-shadow',
      Grammar.raw,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'aspect-ratio',
      Grammar.raw,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'object-fit',
      Grammar.keyword,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.fill),
      keywords: {Kw.fill, Kw.contain, Kw.cover, Kw.none, Kw.scaleDown},
    ),
    PropertyInfo(
      'word-break',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.normal),
      keywords: {Kw.normal, Kw.breakAll, Kw.keepAll, Kw.breakWord},
    ),
    PropertyInfo(
      'overflow-wrap',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.normal),
      keywords: {Kw.normal, Kw.breakWord, Kw.anywhere},
    ),
    PropertyInfo(
      'outline-width',
      Grammar.borderWidth,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.px(3),
      keywords: null,
    ),
    PropertyInfo(
      'outline-style',
      Grammar.keyword,
      inherited: false,
      affectsLayout: false,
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
      'outline-color',
      Grammar.color,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.currentColor,
      keywords: null,
    ),
    PropertyInfo(
      'outline-offset',
      Grammar.length,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'text-decoration-color',
      Grammar.color,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.currentColor,
      keywords: null,
    ),
    PropertyInfo(
      'list-style-position',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.outside),
      keywords: {Kw.inside, Kw.outside},
    ),
    PropertyInfo(
      'transform-origin',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'filter',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'fill',
      Grammar.paint,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.color(0xFF000000),
      keywords: null,
    ),
    PropertyInfo(
      'stroke',
      Grammar.paint,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'stroke-width',
      Grammar.svgLength,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.px(1),
      keywords: null,
    ),
    PropertyInfo(
      'stroke-linecap',
      Grammar.keyword,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.butt),
      keywords: {Kw.butt, Kw.roundCap, Kw.square},
    ),
    PropertyInfo(
      'stroke-linejoin',
      Grammar.keyword,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.miter),
      keywords: {Kw.miter, Kw.roundCap, Kw.bevel},
    ),
    PropertyInfo(
      'stroke-miterlimit',
      Grammar.number,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.number(4),
      keywords: null,
    ),
    PropertyInfo(
      'stroke-dasharray',
      Grammar.raw,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'stroke-dashoffset',
      Grammar.svgLength,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'fill-opacity',
      Grammar.opacity,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.number(1),
      keywords: null,
    ),
    PropertyInfo(
      'stroke-opacity',
      Grammar.opacity,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.number(1),
      keywords: null,
    ),
    PropertyInfo(
      'fill-rule',
      Grammar.keyword,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.nonzero),
      keywords: {Kw.nonzero, Kw.evenodd},
    ),
    PropertyInfo(
      'clip-rule',
      Grammar.keyword,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.nonzero),
      keywords: {Kw.nonzero, Kw.evenodd},
    ),
    PropertyInfo(
      'stop-color',
      Grammar.color,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.color(0xFF000000),
      keywords: null,
    ),
    PropertyInfo(
      'stop-opacity',
      Grammar.opacity,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.number(1),
      keywords: null,
    ),
    PropertyInfo(
      'text-anchor',
      Grammar.keyword,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.start),
      keywords: {Kw.start, Kw.middle, Kw.end},
    ),
    PropertyInfo(
      'clip-path',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'mask-image',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'mask-position',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'mask-size',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'mask-repeat',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'animation-name',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'animation-duration',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'animation-timing-function',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'animation-delay',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'animation-iteration-count',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'animation-direction',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'animation-fill-mode',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'animation-play-state',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'transition-property',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'transition-duration',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'transition-timing-function',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'transition-delay',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'background-clip',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'backdrop-filter',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'border-image',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'container-type',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.normal),
      keywords: {Kw.normal, Kw.size, Kw.inlineSize},
    ),
    PropertyInfo(
      'container-name',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'font-variant-caps',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.normal),
      keywords: {Kw.normal, Kw.smallCaps, Kw.allSmallCaps},
    ),
    PropertyInfo(
      'counter-reset',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'counter-increment',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'counter-set',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    // Inherited, so an element reads what its ancestors chose, as the used
    // value of `auto` does.
    PropertyInfo(
      'user-select',
      Grammar.keyword,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.auto),
      keywords: {Kw.auto, Kw.none, Kw.text, Kw.all, Kw.contain},
    ),
    PropertyInfo(
      'column-count',
      Grammar.integerAuto,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'column-width',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.auto,
      keywords: null,
    ),
    // The individual transforms, applied before `transform` in this order.
    PropertyInfo(
      'translate',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'rotate',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'scale',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'scroll-behavior',
      Grammar.keyword,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.auto),
      keywords: {Kw.auto, Kw.smooth},
    ),
    PropertyInfo(
      'clip',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'anchor-name',
      Grammar.raw,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'position-anchor',
      Grammar.raw,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'position-area',
      Grammar.raw,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'position-try-fallbacks',
      Grammar.raw,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'object-position',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'writing-mode',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.horizontalTb),
      keywords: {
        Kw.horizontalTb,
        Kw.verticalRl,
        Kw.verticalLr,
        Kw.sidewaysRl,
        Kw.sidewaysLr,
      },
    ),
    PropertyInfo(
      'text-orientation',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.mixed),
      keywords: {Kw.mixed, Kw.upright, Kw.sideways},
    ),
    PropertyInfo(
      'position-try-order',
      Grammar.raw,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.normal,
      keywords: null,
    ),
    PropertyInfo(
      'position-visibility',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.normal,
      keywords: null,
    ),
    PropertyInfo(
      'font-variation-settings',
      Grammar.raw,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.normal,
      keywords: null,
    ),
    PropertyInfo(
      'text-wrap-mode',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.wrap),
      keywords: {Kw.wrap, Kw.nowrap},
    ),
    PropertyInfo(
      'text-wrap-style',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.auto),
      keywords: {Kw.auto, Kw.balance, Kw.pretty, Kw.stable},
    ),
    PropertyInfo(
      'color-scheme',
      Grammar.colorScheme,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.normal,
      keywords: null,
    ),
    PropertyInfo(
      'isolation',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'mix-blend-mode',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.normal,
      keywords: null,
    ),
    PropertyInfo(
      'will-change',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'contain',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'background-blend-mode',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.normal,
      keywords: null,
    ),
    PropertyInfo(
      'text-combine-upright',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.none),
      keywords: {Kw.none, Kw.all},
    ),
    PropertyInfo(
      'direction',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.ltr),
      keywords: {Kw.ltr, Kw.rtl},
    ),
    PropertyInfo(
      'unicode-bidi',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.normal),
      keywords: {
        Kw.normal,
        Kw.embed,
        Kw.bidiOverride,
        Kw.isolate,
        Kw.isolateOverride,
        Kw.plaintext,
      },
    ),
    PropertyInfo(
      'word-spacing',
      Grammar.letterSpacing,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'tab-size',
      Grammar.tabSize,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.number(8),
      keywords: null,
    ),
    PropertyInfo(
      'touch-action',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'perspective-origin',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'perspective',
      Grammar.lengthNone,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'transform-style',
      Grammar.keyword,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.flat),
      keywords: {Kw.flat, Kw.preserve3d},
    ),
    PropertyInfo(
      'backface-visibility',
      Grammar.keyword,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.visible),
      keywords: {Kw.visible, Kw.hidden},
    ),
    PropertyInfo(
      'animation-timeline',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'animation-range-start',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'animation-range-end',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'scroll-timeline-name',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'scroll-timeline-axis',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'view-timeline-name',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'view-timeline-axis',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'view-timeline-inset',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'timeline-scope',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      TextIndentMode.property,
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.flags(0),
      keywords: null,
    ),
    PropertyInfo(
      '-internal-inline-origin',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.flags(0),
      keywords: null,
    ),
    PropertyInfo(
      'text-spacing-trim',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.normal),
      keywords: {Kw.normal, Kw.spaceAll, Kw.spaceFirst, Kw.trimStart},
    ),
    PropertyInfo(
      'appearance',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.none),
      keywords: {
        Kw.none,
        Kw.auto,
        Kw.textfield,
        Kw.menulistButton,
        Kw.menulist,
        Kw.button,
        Kw.checkbox,
        Kw.radio,
        Kw.listbox,
        Kw.searchfield,
        Kw.textareaAppearance,
        Kw.meter,
        Kw.progressBar,
        Kw.pushButton,
        Kw.squareButton,
        Kw.sliderHorizontal,
        Kw.baseSelect,
      },
    ),
    PropertyInfo(
      'marker-start',
      Grammar.raw,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'marker-mid',
      Grammar.raw,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'marker-end',
      Grammar.raw,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'flood-color',
      Grammar.color,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.color(0xFF000000),
      keywords: null,
    ),
    PropertyInfo(
      'flood-opacity',
      Grammar.opacity,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.number(1),
      keywords: null,
    ),
    PropertyInfo(
      'dominant-baseline',
      Grammar.raw,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'alignment-baseline',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'baseline-shift',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'paint-order',
      Grammar.raw,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'lighting-color',
      Grammar.color,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.color(0xFFFFFFFF),
      keywords: null,
    ),
    PropertyInfo(
      'vector-effect',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'color-interpolation-filters',
      Grammar.raw,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'scrollbar-gutter',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.auto),
      keywords: {Kw.auto, Kw.stable, Kw.stableBothEdges},
    ),
    PropertyInfo(
      'scrollbar-width',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.auto),
      keywords: {Kw.auto, Kw.thin, Kw.none},
    ),
    PropertyInfo(
      'font-feature-settings',
      Grammar.raw,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.normal,
      keywords: null,
    ),
    PropertyInfo(
      'table-layout',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.auto),
      keywords: {Kw.auto, Kw.fixed},
    ),
    PropertyInfo(
      'font-variant-alternates',
      Grammar.raw,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.normal,
      keywords: null,
    ),
    PropertyInfo(
      '-internal-contents-items',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.flags(0),
      keywords: null,
    ),
    PropertyInfo(
      'image-rendering',
      Grammar.raw,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'transform-box',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'text-decoration-style',
      Grammar.keyword,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.solid),
      keywords: {Kw.solid, Kw.doubleLine, Kw.dotted, Kw.dashed, Kw.wavy},
    ),
    PropertyInfo(
      'text-decoration-thickness',
      Grammar.keywordOrLength,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.auto),
      keywords: {Kw.auto, Kw.fromFont},
    ),
    PropertyInfo(
      'text-underline-offset',
      Grammar.keywordOrLength,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.auto),
      keywords: {Kw.auto},
    ),
    PropertyInfo(
      'text-underline-position',
      Grammar.keyword,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.auto),
      keywords: {Kw.auto, Kw.under, Kw.fromFont},
    ),
    PropertyInfo(
      'text-decoration-skip-ink',
      Grammar.keyword,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.auto),
      keywords: {Kw.auto, Kw.none, Kw.all},
    ),
    PropertyInfo(
      'box-decoration-break',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.slice),
      keywords: {Kw.slice, Kw.clone},
    ),
    PropertyInfo(
      '-internal-border-top-left-radius-y',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.auto,
    ),
    PropertyInfo(
      '-internal-border-top-right-radius-y',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.auto,
    ),
    PropertyInfo(
      '-internal-border-bottom-right-radius-y',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.auto,
    ),
    PropertyInfo(
      '-internal-border-bottom-left-radius-y',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.auto,
    ),
    PropertyInfo(
      'caption-side',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.top),
      keywords: {Kw.top, Kw.bottom},
    ),
    PropertyInfo(
      'font-optical-sizing',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.auto),
      keywords: {Kw.auto, Kw.none},
    ),
    PropertyInfo(
      'accent-color',
      Grammar.color,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.auto),
      keywords: {Kw.auto},
    ),
    PropertyInfo(
      'resize',
      Grammar.keyword,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.none),
      keywords: {
        Kw.none,
        Kw.both,
        Kw.horizontal,
        Kw.vertical,
        Kw.block,
        Kw.inline,
        Kw.auto,
      },
    ),
    PropertyInfo(
      '-internal-border-spacing-y',
      Grammar.lengthAuto,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.auto,
    ),
    PropertyInfo(
      '-internal-replaced-inline',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.flags(0),
      keywords: null,
    ),
    PropertyInfo(
      '-internal-table-caption',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.flags(0),
      keywords: null,
    ),
    PropertyInfo(
      '-internal-auto-sizes',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.flags(0),
      keywords: null,
    ),
    PropertyInfo(
      '-internal-line-clamp',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.flags(0),
      keywords: null,
    ),
    PropertyInfo(
      '-webkit-line-clamp',
      Grammar.integerNone,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
    ),
    PropertyInfo(
      '-webkit-box-orient',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.horizontal),
      keywords: {Kw.horizontal, Kw.vertical},
    ),
    PropertyInfo(
      'quotes',
      Grammar.raw,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.auto),
      keywords: null,
    ),
    PropertyInfo(
      '-webkit-locale',
      Grammar.raw,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.auto),
      keywords: null,
    ),
    PropertyInfo(
      'background-attachment',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.keyword(Kw.scroll),
      keywords: null,
    ),
    PropertyInfo(
      '-internal-author-decoration',
      Grammar.keyword,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.flags(0),
      keywords: null,
    ),
    PropertyInfo(
      '-webkit-text-fill-color',
      Grammar.color,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.currentColor,
      keywords: null,
    ),
    PropertyInfo(
      'break-inside',
      Grammar.raw,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.auto),
      keywords: null,
    ),
    PropertyInfo(
      'scroll-padding-top',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'scroll-padding-right',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'scroll-padding-bottom',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'scroll-padding-left',
      Grammar.lengthAuto,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'scroll-margin-top',
      Grammar.length,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'scroll-margin-right',
      Grammar.length,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'scroll-margin-bottom',
      Grammar.length,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'scroll-margin-left',
      Grammar.length,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.px(0),
      keywords: null,
    ),
    PropertyInfo(
      'font-variant-numeric',
      Grammar.raw,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.normal,
      keywords: null,
    ),
    PropertyInfo(
      'font-variant-ligatures',
      Grammar.raw,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.normal,
      keywords: null,
    ),
    PropertyInfo(
      'font-kerning',
      Grammar.raw,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.auto,
      keywords: null,
    ),
    PropertyInfo(
      'background-origin',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'list-style-image',
      Grammar.raw,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'content-visibility',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.visible),
      keywords: {Kw.visible, Kw.auto, Kw.hidden},
    ),
    PropertyInfo(
      'contain-intrinsic-width',
      Grammar.lengthNone,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'contain-intrinsic-height',
      Grammar.lengthNone,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'line-break',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.auto),
      keywords: {Kw.auto, Kw.loose, Kw.normal, Kw.strict, Kw.anywhere},
    ),
    PropertyInfo(
      '-webkit-box-pack',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.start),
      keywords: {Kw.start, Kw.end, Kw.center, Kw.justify},
    ),
    PropertyInfo(
      '-webkit-box-align',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.stretch),
      keywords: {Kw.start, Kw.end, Kw.center, Kw.baseline, Kw.stretch},
    ),
    PropertyInfo(
      '-webkit-box-direction',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.normal),
      keywords: {Kw.normal, Kw.reverse},
    ),
    PropertyInfo(
      '-webkit-box-flex',
      Grammar.nonNegativeNumber,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.number(0),
      keywords: null,
    ),
    PropertyInfo(
      '-webkit-box-ordinal-group',
      Grammar.integer,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.number(1),
      keywords: null,
    ),
    PropertyInfo(
      'font-synthesis',
      Grammar.raw,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'column-fill',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.balance),
      keywords: {Kw.balance, Kw.balanceAll, Kw.auto},
    ),
    PropertyInfo(
      'mask-origin',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'mask-clip',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'mask-composite',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      '-internal-border-default-shade',
      Grammar.keyword,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.flags(0),
      keywords: null,
    ),
    PropertyInfo(
      'orphans',
      Grammar.integer,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.number(2),
      keywords: null,
    ),
    PropertyInfo(
      'widows',
      Grammar.integer,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.number(2),
      keywords: null,
    ),
    PropertyInfo(
      'column-span',
      Grammar.keyword,
      inherited: false,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.none),
      keywords: {Kw.none, Kw.all},
    ),
    PropertyInfo(
      'column-rule-width',
      Grammar.borderWidth,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.px(3),
      keywords: null,
    ),
    PropertyInfo(
      'column-rule-style',
      Grammar.keyword,
      inherited: false,
      affectsLayout: false,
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
      'column-rule-color',
      Grammar.color,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.currentColor,
      keywords: null,
    ),
    PropertyInfo(
      'text-align-last',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.auto),
      keywords: {
        Kw.auto,
        Kw.start,
        Kw.end,
        Kw.left,
        Kw.right,
        Kw.center,
        Kw.justify,
      },
    ),
    PropertyInfo(
      'hyphens',
      Grammar.keyword,
      inherited: true,
      affectsLayout: true,
      initial: CssValue.keyword(Kw.manual),
      keywords: {Kw.none, Kw.manual, Kw.auto},
    ),
    PropertyInfo(
      'border-image-outset',
      Grammar.raw,
      inherited: false,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'text-rendering',
      Grammar.raw,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
    PropertyInfo(
      'shape-rendering',
      Grammar.raw,
      inherited: true,
      affectsLayout: false,
      initial: CssValue.none,
      keywords: null,
    ),
  ];

  static final AtomTable _byName = AtomTable.only([
    for (final info in infos) info.name,
  ]);

  /// The id of the longhand named [name], or `-1`.
  static int idOf(String name) => _byName.lookup(name);
}
