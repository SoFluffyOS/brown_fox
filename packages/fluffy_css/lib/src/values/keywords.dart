import 'package:fluffy_core/fluffy_core.dart';

/// Keyword values, one id per word across every property, so a computed
/// keyword is a single integer compared against these constants.
abstract final class Kw {
  static const int none = 1;
  static const int block = 2;
  static const int inline = 3;
  static const int inlineBlock = 4;
  static const int flex = 5;
  static const int inlineFlex = 6;
  static const int listItem = 7;
  static const int table = 8;
  static const int tableRow = 9;
  static const int tableCell = 10;
  static const int grid = 11;
  static const int inlineGrid = 12;
  static const int contents = 13;
  static const int staticPosition = 14;
  static const int relative = 15;
  static const int absolute = 16;
  static const int fixed = 17;
  static const int sticky = 18;
  static const int visible = 19;
  static const int hidden = 20;
  static const int collapse = 21;
  static const int scroll = 22;
  static const int auto = 23;
  static const int clip = 24;
  static const int normal = 25;
  static const int italic = 26;
  static const int oblique = 27;
  static const int left = 28;
  static const int right = 29;
  static const int center = 30;
  static const int justify = 31;
  static const int start = 32;
  static const int end = 33;
  static const int uppercase = 34;
  static const int lowercase = 35;
  static const int capitalize = 36;
  static const int nowrap = 37;
  static const int pre = 38;
  static const int preWrap = 39;
  static const int preLine = 40;
  static const int breakSpaces = 41;
  static const int solid = 42;
  static const int dashed = 43;
  static const int dotted = 44;
  static const int doubleLine = 45;
  static const int contentBox = 46;
  static const int borderBox = 47;
  static const int row = 48;
  static const int rowReverse = 49;
  static const int column = 50;
  static const int columnReverse = 51;
  static const int wrap = 52;
  static const int wrapReverse = 53;
  static const int flexStart = 54;
  static const int flexEnd = 55;
  static const int spaceBetween = 56;
  static const int spaceAround = 57;
  static const int spaceEvenly = 58;
  static const int stretch = 59;
  static const int baseline = 60;
  static const int selfStart = 61;
  static const int selfEnd = 62;
  static const int defaultCursor = 63;
  static const int pointer = 64;
  static const int text = 65;
  static const int move = 66;
  static const int notAllowed = 67;
  static const int grab = 68;
  static const int crosshair = 69;
  static const int help = 70;
  static const int wait = 71;
  static const int disc = 72;
  static const int circle = 73;
  static const int square = 74;
  static const int decimal = 75;
  static const int lowerAlpha = 76;
  static const int upperAlpha = 77;
  static const int lowerRoman = 78;
  static const int upperRoman = 79;
  static const int top = 80;
  static const int middle = 81;
  static const int bottom = 82;
  static const int subscript = 83;
  static const int superscript = 84;
  static const int textTop = 85;
  static const int textBottom = 86;
  static const int ellipsis = 87;
  static const int underline = 88;
  static const int lineThrough = 89;
  static const int overline = 90;
  static const int bold = 91;
  static const int bolder = 92;
  static const int lighter = 93;
  static const int xxSmall = 94;
  static const int xSmall = 95;
  static const int small = 96;
  static const int medium = 97;
  static const int large = 98;
  static const int xLarge = 99;
  static const int xxLarge = 100;
  static const int larger = 101;
  static const int smaller = 102;

  static const int separate = 103;
  static const int groove = 104;
  static const int ridge = 105;
  static const int inset = 106;
  static const int outset = 107;
  static const int both = 108;
  static const int breakAll = 109;
  static const int keepAll = 110;
  static const int breakWord = 111;
  static const int anywhere = 112;
  static const int fill = 113;
  static const int cover = 114;
  static const int contain = 115;
  static const int scaleDown = 116;
  static const int inside = 117;
  static const int outside = 118;
  static const int butt = 119;
  static const int roundCap = 120;
  static const int miter = 121;
  static const int bevel = 122;
  static const int nonzero = 123;
  static const int evenodd = 124;
  static const int disclosureOpen = 125;
  static const int disclosureClosed = 126;
  static const int size = 127;
  static const int inlineSize = 128;
  static const int smallCaps = 129;
  static const int allSmallCaps = 130;
  static const int minContent = 131;
  static const int maxContent = 132;
  static const int fitContent = 133;
  static const int flowRoot = 134;
  static const int grabbing = 135;
  static const int zoomIn = 136;
  static const int zoomOut = 137;
  static const int progress = 138;
  static const int cell = 139;
  static const int copy = 140;
  static const int alias = 141;
  static const int contextMenu = 142;
  static const int noDrop = 143;
  static const int allScroll = 144;
  static const int colResize = 145;
  static const int rowResize = 146;
  static const int nResize = 147;
  static const int eResize = 148;
  static const int sResize = 149;
  static const int wResize = 150;
  static const int neResize = 151;
  static const int nwResize = 152;
  static const int seResize = 153;
  static const int swResize = 154;
  static const int ewResize = 155;
  static const int nsResize = 156;
  static const int neswResize = 157;
  static const int nwseResize = 158;
  static const int verticalText = 159;
  static const int all = 160;
  static const int smooth = 161;
  static const int webkitCenter = 162;
  static const int webkitLeft = 163;
  static const int webkitRight = 164;

  /// `writing-mode` and `text-orientation`.
  static const int horizontalTb = 165;
  static const int verticalRl = 166;
  static const int verticalLr = 167;
  static const int sidewaysRl = 168;
  static const int sidewaysLr = 169;
  static const int mixed = 170;
  static const int upright = 171;
  static const int sideways = 172;

  /// Self-alignment that centres an anchored box on its anchor.
  static const int anchorCenter = 173;

  /// How `text-wrap-style` chooses where lines break.
  static const int balance = 174;
  static const int pretty = 175;
  static const int stable = 176;

  /// `direction`.
  static const int ltr = 177;
  static const int rtl = 178;

  /// `unicode-bidi`.
  static const int embed = 179;
  static const int bidiOverride = 180;
  static const int isolate = 181;
  static const int isolateOverride = 182;
  static const int plaintext = 183;

  /// `pointer-events` for SVG shapes; the camel-case spellings are written by
  /// [nameOf].
  static const int visiblePainted = 184;
  static const int visibleFill = 185;
  static const int visibleStroke = 186;
  static const int painted = 187;
  static const int stroke = 188;

  /// The table row groups. Layout treats a group as `contents`
  /// ([ComputedStyle.display] answers that); `getComputedStyle` still
  /// reports the group as written.
  static const int tableRowGroup = 189;
  static const int tableHeaderGroup = 190;
  static const int tableFooterGroup = 191;
  static const int content = 192;

  /// `transform-style` values.
  static const int flat = 193;
  static const int preserve3d = 194;

  /// `text-spacing-trim` values besides `normal`.
  static const int spaceAll = 195;
  static const int spaceFirst = 196;
  static const int trimStart = 197;

  /// `appearance` values besides `none` and `auto`.
  static const int textfield = 198;
  static const int menulistButton = 199;
  static const int menulist = 200;
  static const int button = 201;
  static const int checkbox = 202;
  static const int radio = 203;
  static const int listbox = 204;
  static const int searchfield = 205;
  static const int textareaAppearance = 206;
  static const int meter = 207;
  static const int progressBar = 208;
  static const int pushButton = 209;
  static const int squareButton = 210;
  static const int sliderHorizontal = 211;
  static const int baseSelect = 212;

  /// A table that stands in a line, as an inline block does.
  static const int inlineTable = 213;

  /// `scrollbar-width: thin`.
  static const int thin = 214;

  /// `scrollbar-gutter: stable both-edges`, read as one keyword.
  static const int stableBothEdges = 215;

  /// `text-decoration-style: wavy`.
  static const int wavy = 216;

  /// `text-decoration-thickness: from-font`.
  static const int fromFont = 217;

  /// `text-underline-position: under`.
  static const int under = 218;

  /// `box-decoration-break: slice` and `clone`.
  static const int slice = 219;
  static const int clone = 220;

  /// `resize: horizontal` and `vertical`.
  static const int horizontal = 221;
  static const int vertical = 222;

  /// `display: table-caption`, made a block with
  /// `Prop.tableCaption` set once computed.
  static const int tableCaption = 223;

  /// `display: -webkit-box` and `-webkit-inline-box`, laid out as a block
  /// and an inline block, or, clamping lines, as `flow-root` and
  /// `inline-block` once computed.
  static const int webkitBox = 224;
  static const int webkitInlineBox = 225;

  /// `text-align: -webkit-match-parent`, the parent's alignment with its
  /// `start` or `end` turned to the side its direction puts it on, once
  /// computed.
  static const int matchParent = 226;

  /// `line-break: loose` and `strict`.
  static const int loose = 227;
  static const int strict = 228;

  /// `-webkit-box-direction: reverse`.
  static const int reverse = 229;

  /// `column-fill: balance-all`.
  static const int balanceAll = 230;

  /// `hyphens: manual`: words break at their soft hyphens alone.
  static const int manual = 231;

  /// `last baseline` in the self-alignment properties: aligned by the
  /// baseline of the last line.
  static const int lastBaseline = 232;

  /// `list-style-type` counter styles past the first eight.
  static const int decimalLeadingZero = 233;
  static const int lowerLatin = 234;
  static const int upperLatin = 235;
  static const int lowerGreek = 236;

  /// `float` and `clear` toward the start or the end of the line, the side
  /// the parent's direction puts them on; the cascade turns them into
  /// [left] and [right].
  static const int inlineStart = 237;
  static const int inlineEnd = 238;

  /// The keyword spelled [name], or `null`.
  static int? named(String name) {
    final index = _index.lookup(name);
    if (index < 0) return null;
    return _ids[index];
  }

  static final AtomTable _index = AtomTable.only(byName.keys.toList());
  static final List<int> _ids = byName.values.toList();

  /// Keyword id by CSS spelling.
  static const Map<String, int> byName = {
    'flat': flat,
    'preserve-3d': preserve3d,
    'ltr': ltr,
    'rtl': rtl,
    'embed': embed,
    'bidi-override': bidiOverride,
    'isolate': isolate,
    'isolate-override': isolateOverride,
    'plaintext': plaintext,
    'visiblepainted': visiblePainted,
    'visiblefill': visibleFill,
    'visiblestroke': visibleStroke,
    'painted': painted,
    'stroke': stroke,
    'none': none,
    'block': block,
    'inline': inline,
    'inline-block': inlineBlock,
    'flex': flex,
    'inline-flex': inlineFlex,
    'list-item': listItem,
    'table': table,
    'table-row': tableRow,
    'table-row-group': tableRowGroup,
    'table-header-group': tableHeaderGroup,
    'table-footer-group': tableFooterGroup,
    'table-cell': tableCell,
    'table-caption': tableCaption,
    '-webkit-box': webkitBox,
    '-webkit-inline-box': webkitInlineBox,
    'grid': grid,
    'inline-grid': inlineGrid,
    'contents': contents,
    'static': staticPosition,
    'relative': relative,
    'absolute': absolute,
    'fixed': fixed,
    'sticky': sticky,
    'visible': visible,
    'hidden': hidden,
    'collapse': collapse,
    'scroll': scroll,
    'auto': auto,
    'clip': clip,
    'normal': normal,
    'italic': italic,
    'oblique': oblique,
    'left': left,
    'right': right,
    'center': center,
    'justify': justify,
    'start': start,
    'end': end,
    'uppercase': uppercase,
    'lowercase': lowercase,
    'capitalize': capitalize,
    'nowrap': nowrap,
    'pre': pre,
    'pre-wrap': preWrap,
    'pre-line': preLine,
    'break-spaces': breakSpaces,
    'solid': solid,
    'dashed': dashed,
    'dotted': dotted,
    'double': doubleLine,
    'groove': groove,
    'ridge': ridge,
    'inset': inset,
    'outset': outset,
    'both': both,
    'break-all': breakAll,
    'keep-all': keepAll,
    'break-word': breakWord,
    'anywhere': anywhere,
    'fill': fill,
    'cover': cover,
    'contain': contain,
    'scale-down': scaleDown,
    'inside': inside,
    'outside': outside,
    'butt': butt,
    'round': roundCap,
    'miter': miter,
    'bevel': bevel,
    'nonzero': nonzero,
    'evenodd': evenodd,
    'disclosure-open': disclosureOpen,
    'disclosure-closed': disclosureClosed,
    'content-box': contentBox,
    'border-box': borderBox,
    'row': row,
    'row-reverse': rowReverse,
    'column': column,
    'column-reverse': columnReverse,
    'wrap': wrap,
    'wrap-reverse': wrapReverse,
    'flex-start': flexStart,
    'flex-end': flexEnd,
    'space-between': spaceBetween,
    'space-around': spaceAround,
    'space-evenly': spaceEvenly,
    'stretch': stretch,
    'baseline': baseline,
    'self-start': selfStart,
    'self-end': selfEnd,
    'default': defaultCursor,
    'pointer': pointer,
    'text': text,
    'move': move,
    'not-allowed': notAllowed,
    'grab': grab,
    'crosshair': crosshair,
    'help': help,
    'wait': wait,
    'disc': disc,
    'circle': circle,
    'square': square,
    'decimal': decimal,
    'lower-alpha': lowerAlpha,
    'upper-alpha': upperAlpha,
    'lower-roman': lowerRoman,
    'upper-roman': upperRoman,
    'decimal-leading-zero': decimalLeadingZero,
    'lower-latin': lowerLatin,
    'upper-latin': upperLatin,
    'lower-greek': lowerGreek,
    'top': top,
    'middle': middle,
    'bottom': bottom,
    'sub': subscript,
    'super': superscript,
    'text-top': textTop,
    'text-bottom': textBottom,
    'ellipsis': ellipsis,
    'underline': underline,
    'line-through': lineThrough,
    'overline': overline,
    'bold': bold,
    'bolder': bolder,
    'lighter': lighter,
    'xx-small': xxSmall,
    'x-small': xSmall,
    'small': small,
    'medium': medium,
    'large': large,
    'x-large': xLarge,
    'xx-large': xxLarge,
    'separate': separate,
    'larger': larger,
    'smaller': smaller,
    'size': size,
    'inline-size': inlineSize,
    'small-caps': smallCaps,
    'all-small-caps': allSmallCaps,
    'min-content': minContent,
    'max-content': maxContent,
    'fit-content': fitContent,
    'content': content,
    'flow-root': flowRoot,
    'grabbing': grabbing,
    'zoom-in': zoomIn,
    'zoom-out': zoomOut,
    'progress': progress,
    'cell': cell,
    'copy': copy,
    'alias': alias,
    'context-menu': contextMenu,
    'no-drop': noDrop,
    'all-scroll': allScroll,
    'col-resize': colResize,
    'row-resize': rowResize,
    'n-resize': nResize,
    'e-resize': eResize,
    's-resize': sResize,
    'w-resize': wResize,
    'ne-resize': neResize,
    'nw-resize': nwResize,
    'se-resize': seResize,
    'sw-resize': swResize,
    'ew-resize': ewResize,
    'ns-resize': nsResize,
    'nesw-resize': neswResize,
    'nwse-resize': nwseResize,
    'vertical-text': verticalText,
    'all': all,
    'smooth': smooth,
    '-webkit-center': webkitCenter,
    '-webkit-left': webkitLeft,
    '-webkit-right': webkitRight,
    'horizontal-tb': horizontalTb,
    'vertical-rl': verticalRl,
    'vertical-lr': verticalLr,
    'sideways-rl': sidewaysRl,
    'sideways-lr': sidewaysLr,
    'mixed': mixed,
    'upright': upright,
    'sideways': sideways,
    'anchor-center': anchorCenter,
    'balance': balance,
    'pretty': pretty,
    'stable': stable,
    'manual': manual,
    'last-baseline': lastBaseline,
    'space-all': spaceAll,
    'space-first': spaceFirst,
    'trim-start': trimStart,
    'textfield': textfield,
    'menulist-button': menulistButton,
    'menulist': menulist,
    'button': button,
    'checkbox': checkbox,
    'radio': radio,
    'listbox': listbox,
    'searchfield': searchfield,
    'textarea': textareaAppearance,
    'meter': meter,
    'progress-bar': progressBar,
    'push-button': pushButton,
    'square-button': squareButton,
    'slider-horizontal': sliderHorizontal,
    'base-select': baseSelect,
    'thin': thin,
    'stable-both-edges': stableBothEdges,
    'inline-table': inlineTable,
    'wavy': wavy,
    'from-font': fromFont,
    'under': under,
    'slice': slice,
    'clone': clone,
    'horizontal': horizontal,
    'vertical': vertical,
    '-webkit-match-parent': matchParent,
    'loose': loose,
    'strict': strict,
    'reverse': reverse,
    'balance-all': balanceAll,
    'inline-start': inlineStart,
    'inline-end': inlineEnd,
  };

  static String nameOf(int keyword) {
    for (final entry in byName.entries) {
      if (entry.value == keyword) return _written[entry.key] ?? entry.key;
    }
    return '';
  }

  static const Map<String, String> _written = {
    'visiblepainted': 'visiblePainted',
    'visiblefill': 'visibleFill',
    'visiblestroke': 'visibleStroke',
    'stable-both-edges': 'stable both-edges',
    'last-baseline': 'last baseline',
  };
}
