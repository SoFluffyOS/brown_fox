import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_svg/src/geometry/geometry.dart';
import 'package:fluffy_svg/src/render/svg_names.dart';
import 'package:fluffy_svg/src/render/svg_shape_cache.dart';
import 'package:fluffy_svg/src/render/svg_text_decorations.dart';
import 'package:fluffy_svg/src/text/text.dart';

/// A length in a unit `baseline-shift` takes.
final RegExp _knownLength = RegExp(
  r'^[+-]?(\d+\.?\d*|\.\d+)(px|mm|cm|in|pt|pc|em|ex|q)$',
);

/// What the text layout needs from the renderer drawing it.
abstract interface class SvgTextHost {
  DocumentArena get arena;
  SvgTextStyler? get text;

  /// The style of [node] where it is drawn.
  ComputedStyle styleOf(int node);

  /// The fill or stroke paint of [style] for [prop] over [bounds], or
  /// `null` when it paints nothing.
  ui.Paint? paintFor(
    ComputedStyle style,
    int prop,
    double opacity,
    ui.Rect bounds,
  );

  /// [raw], a length, in user units against [basis] for percentages.
  double parseLength(String raw, double basis);

  /// [raw], a length, in user units against [basis] for percentages, its
  /// font-relative units of the font of [element].
  double lengthIn(String raw, double basis, int element);

  /// The path the `<textPath>` [textPath] lays its characters along, in
  /// the user space of its text, or `null` when it names none.
  ui.Path? textPathOf(int textPath);

  /// The `pathLength` of the path [textPath] names, which its
  /// `startOffset` is measured in, or `null`.
  double? authorLengthOf(int textPath);

  double get viewportWidth;
  double get viewportHeight;

  /// Whether [element], a `<tspan>` or `<textPath>`, draws its characters
  /// through a clip, mask, filter, opacity or blend mode of its own.
  bool hasEffects(int element);

  /// Draws what [draw] paints through the clip, mask, filter, opacity and
  /// blend mode of [element].
  void drawWithEffects(
    ui.Canvas canvas,
    int element,
    void Function(ui.Canvas canvas) draw,
  );
}

/// One character of a `<text>`: where it is, which element styles it and
/// which elements' position lists address it.
final class _Glyph {
  _Glyph(this.text, this.element);

  final String text;

  /// The innermost element holding the character.
  final int element;

  double? x;
  double? y;
  double dx = 0;
  double dy = 0;
  double rotate = 0;
  bool rotated = false;

  /// Where it is drawn, its baseline origin, before the anchor shift.
  double left = 0;
  double top = 0;
  double advance = 0;

  /// Extra room after it from `textLength`, and the horizontal scale of
  /// its glyph from `lengthAdjust="spacingAndGlyphs"`.
  double spacing = 0;
  double scale = 1;

  /// Whether it starts a text chunk, which `text-anchor` aligns.
  bool startsChunk = false;

  /// How far its place on the one line the text is set on before `x` and
  /// paths place its chunks lies past [left]: `textLength` measures there.
  double lineShift = 0;

  /// How far `baseline-shift` raises it.
  double shift = 0;

  /// The `<textPath>` it is laid along, if any, and whether it falls off
  /// the end of that path, where it is not drawn.
  int path = DocumentArena.noNode;
  bool hidden = false;

  /// In vertical text, whether it stands upright, as CJK characters do,
  /// rather than turned on its side, and its width across the line.
  bool vertical = false;
  bool upright = false;
  double width = 0;

  /// The ascent and descent of its font, which the box of the text spans.
  double ascent = 0;
  double descent = 0;

  /// Where the paragraph of its unit draws it, from that paragraph's left,
  /// and whether it goes on the character before it, as a combining mark
  /// does, taking no place of its own.
  double inkLeft = 0;
  bool middle = false;

  /// Whether its unit's paragraph sets it right to left.
  bool rtl = false;

  /// At the start of a text chunk, the point `text-anchor` aligns the chunk
  /// to: its `x`, moved by its `dx`.
  double anchor = 0;

  /// This character, laid out alike, held by [owner].
  _Glyph copyFor(int owner) => _Glyph(text, owner)
    ..x = x
    ..y = y
    ..dx = dx
    ..dy = dy
    ..rotate = rotate
    ..rotated = rotated
    ..left = left
    ..top = top
    ..advance = advance
    ..spacing = spacing
    ..scale = scale
    ..startsChunk = startsChunk
    ..lineShift = lineShift
    ..shift = shift
    ..path = path
    ..hidden = hidden
    ..vertical = vertical
    ..upright = upright
    ..width = width
    ..ascent = ascent
    ..descent = descent
    ..inkLeft = inkLeft
    ..middle = middle
    ..rtl = rtl
    ..anchor = anchor;
}

/// A run of glyphs drawn as one paragraph: alone, or, in a [unit] set as a
/// whole, as the characters of that unit's paragraph it inks.
final class _Run {
  _Run(this.glyphs, this.element, [this.unit]);

  final List<_Glyph> glyphs;
  final int element;
  final _Unit? unit;

  late final String text = glyphs.map((glyph) => glyph.text).join();
}

/// Characters shaped together, from a character placed at an `x` or `y` of
/// its own, or the start of a `<textPath>`, to the next. A complex unit
/// (right-to-left, joined or combining characters) is set as one paragraph,
/// across the elements it spans, as Chrome shapes a line before it moves
/// each character where its positions put it.
final class _Unit {
  _Unit(this.glyphs);

  final List<_Glyph> glyphs;
  bool complex = false;

  /// Its string and where each glyph's character starts in it, after the
  /// bidi controls [prefix] puts before them.
  String text = '';
  final List<int> offsets = [];
  String prefix = '';
  String suffix = '';
  ui.TextDirection direction = ui.TextDirection.ltr;

  /// The stretches of [text] each element styles, in order.
  final List<_Span> spans = [];

  double get width {
    var total = 0.0;
    for (final glyph in glyphs) {
      total += glyph.advance;
    }
    return total;
  }
}

/// A stretch of a unit's text, from [start] to [end], in the style of
/// [element].
typedef _Span = ({int start, int end, int element});

/// Where a run is drawn: the map from its own space to user space, where
/// its paragraph stands in that space, and how far before its first
/// character's origin the paragraph starts.
typedef _Placement = ({Float64List matrix, ui.Offset at, double lead});

/// Where the `text-decoration` lines of a run go: the map from the space
/// of its line to user space, its extent and baseline there, and the
/// ascent of its font.
typedef _Band = ({
  Float64List matrix,
  double left,
  double right,
  double baseline,
  double ascent,
});

/// Lays out and draws an SVG `<text>` element as Chrome does: white space
/// collapsed, `<tspan>` styles, absolute and relative positions per
/// character (`x`, `y`, `dx`, `dy`, `rotate`), text chunks aligned by
/// `text-anchor`, `textLength` with `lengthAdjust`, `dominant-baseline`,
/// letter spacing, and fill and stroke with any paint.
final class SvgTextLayout {
  SvgTextLayout(this.host);

  final SvgTextHost host;

  /// Runs of characters shaped for their advances since the process
  /// started; for tests.
  static int shaped = 0;

  /// Paragraphs built to draw runs since the process started; for tests.
  static int paragraphsBuilt = 0;

  /// Forgets the text shaped for every picture (see [SvgShapeCache]), as
  /// when the fonts it was set in changed.
  static void forgetShapes() {
    SvgShapeCache.clear();
    _plainLayouts.clear();
  }

  /// Layouts of plain texts, a `<text>` holding characters alone, set in
  /// fonts that do not change, kept for every picture that sets the same
  /// characters at the same positions in the same style: badges set the
  /// same few words again and again. Least recently used first out.
  static final _PlainLayouts _plainLayouts = _PlainLayouts();
  static const int _keptPlainLayouts = 256;

  DocumentArena get _arena => host.arena;
  late final AtomTable _atoms = _arena.atoms;
  late final SvgNames _names = SvgNames.of(_atoms);

  static final RegExp _breaksAndTabs = RegExp('[\n\r\t]');
  static final RegExp _breaks = RegExp('[\n\r]');

  /// Draws the `<text>` element [node] in [style]; with [solid], filled
  /// with it alone, as a clip path covers.
  void draw(
    ui.Canvas canvas,
    int node,
    ComputedStyle style, {
    ui.Paint? solid,
  }) {
    final styler = host.text;
    if (styler == null) return;
    final laid = _layout(node, styler);
    if (laid == null) return;
    final (glyphs, runs) = laid;
    final bounds = _bounds(glyphs, style);
    if (bounds == null) return;
    // A clip path draws the shapes of the characters alone.
    var plain = true;
    for (
      var index = 0;
      solid == null && plain && index < runs.length;
      index++
    ) {
      plain = !_hasEffectsUnder(runs[index].element, node);
    }
    if (plain) {
      for (final run in runs) {
        _drawRun(canvas, run, styler, bounds, solid);
      }
      return;
    }
    _drawWithin(canvas, node, runs, styler, bounds);
  }

  /// Whether an element from [element] up to [root], [root] left out,
  /// draws through effects of its own.
  bool _hasEffectsUnder(int element, int root) {
    var cursor = element;
    while (cursor != DocumentArena.noNode && cursor != root) {
      if (host.hasEffects(cursor)) return true;
      cursor = _arena.parentIdx[cursor];
    }
    return false;
  }

  /// The child of [element] that holds [node], or [element] itself when
  /// [node] is it.
  int _childToward(int node, int element) {
    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      final parent = _arena.parentIdx[cursor];
      if (cursor == element || parent == element) return cursor;
      cursor = parent;
    }
    return element;
  }

  /// Draws [runs], the characters [element] holds, each element below it
  /// through its own effects, as Chrome draws a `<tspan>` with a filter,
  /// mask, clip or opacity.
  void _drawWithin(
    ui.Canvas canvas,
    int element,
    List<_Run> runs,
    SvgTextStyler styler,
    ui.Rect bounds,
  ) {
    var start = 0;
    while (start < runs.length) {
      final child = _childToward(runs[start].element, element);
      var end = start + 1;
      while (end < runs.length &&
          _childToward(runs[end].element, element) == child) {
        end++;
      }
      final group = runs.sublist(start, end);
      start = end;
      if (child == element) {
        for (final run in group) {
          _drawRun(canvas, run, styler, bounds, null);
        }
        continue;
      }
      if (!host.hasEffects(child)) {
        _drawWithin(canvas, child, group, styler, bounds);
        continue;
      }
      host.drawWithEffects(
        canvas,
        child,
        (target) => _drawWithin(target, child, group, styler, bounds),
      );
    }
  }

  /// The box of the characters [element], inside the `<text>` [text],
  /// holds, `null` when it shows none.
  ui.Rect? boundsWithin(
    int text,
    ComputedStyle style,
    int element, {
    double scale = 1,
  }) {
    final styler = host.text;
    if (styler == null) return null;
    final laid = _layout(text, styler);
    if (laid == null) return null;
    final inside = [
      for (final glyph in laid.$1)
        if (_holds(element, glyph.element)) glyph,
    ];
    if (inside.isEmpty) return null;
    return _bounds(inside, style, scale: scale);
  }

  /// Whether [element] is [node] or holds it.
  bool _holds(int element, int node) {
    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      if (cursor == element) return true;
      cursor = _arena.parentIdx[cursor];
    }
    return false;
  }

  /// The box the `<text>` element [node] covers, `null` when it shows no
  /// character.
  ui.Rect? bounds(int node, ComputedStyle style, {double scale = 1}) {
    final styler = host.text;
    if (styler == null) return null;
    final laid = _layout(node, styler);
    if (laid == null) return null;
    return _bounds(laid.$1, style, scale: scale);
  }

  /// Texts laid out during one drawing of the document, which reads the
  /// box of a text for its paint and filter region and then draws it: the
  /// same text in the same style and viewport is laid out once. Kept only
  /// while [keepsLayouts], as script may change the document between
  /// drawings.
  final Map<(int, ComputedStyle, double, double), (List<_Glyph>, List<_Run>)?>
  _laid = {};

  /// Whether layouts are kept (see [_laid]); turning it off forgets them.
  bool get keepsLayouts => _keepsLayouts;
  set keepsLayouts(bool keeps) {
    _keepsLayouts = keeps;
    if (!keeps) _laid.clear();
  }

  var _keepsLayouts = false;

  /// Layouts of text since the process started; for tests.
  static int laidOut = 0;

  (List<_Glyph>, List<_Run>)? _layout(int node, SvgTextStyler styler) {
    if (!_keepsLayouts) return _layoutAnew(node, styler);
    final key = (
      node,
      host.styleOf(node),
      host.viewportWidth,
      host.viewportHeight,
    );
    if (_laid.containsKey(key)) return _laid[key];
    return _laid[key] = _layoutAnew(node, styler);
  }

  (List<_Glyph>, List<_Run>)? _layoutAnew(int node, SvgTextStyler styler) {
    final key = switch (styler) {
      SvgSettledStyler() => _plainKey(node, styler),
      _ => null,
    };
    if (key == null) return _laidOut(node, styler);
    if (_plainLayouts.find(key) case final known?) {
      if (known.isEmpty) return null;
      final glyphs = [for (final glyph in known) glyph.copyFor(node)];
      return (glyphs, _runs(glyphs));
    }
    final laid = _laidOut(node, styler);
    _plainLayouts.keep(key, switch (laid) {
      null => const [],
      (final glyphs, _) => [for (final glyph in glyphs) glyph.copyFor(node)],
    }, _keptPlainLayouts);
    return laid;
  }

  /// What the layout of the plain `<text>` [node] depends on, or `null`
  /// when it holds more than characters set across a line in Latin script,
  /// or its style reads names of the document's own.
  _PlainKey? _plainKey(int node, SvgTextStyler styler) {
    final style = host.styleOf(node);
    final vertical = switch (style.keywordOf(Prop.writingMode)) {
      Kw.verticalRl || Kw.verticalLr || Kw.sidewaysRl || Kw.sidewaysLr => true,
      _ => false,
    };
    final across =
        !vertical &&
        style.keywordOf(Prop.direction) != Kw.rtl &&
        style.keywordOf(Prop.unicodeBidi) != Kw.bidiOverride &&
        style.rawAtom(Prop.baselineShift) < 0;
    if (!across) return null;
    final text = StringBuffer();
    var child = _arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      if (_arena.tagAtom[child] != Atoms.text) return null;
      text.write(_arena.textOf(child));
      child = _arena.nextSiblingIdx[child];
    }
    final characters = text.toString();
    for (var index = 0; index < characters.length; index++) {
      if (characters.codeUnitAt(index) >= 0x300) return null;
    }
    String? attribute(int name) => _arena.attribute(node, name);
    return _PlainKey(
      characters,
      attribute(_names.x),
      attribute(_names.y),
      attribute(_names.dx),
      attribute(_names.dy),
      attribute(_names.rotate),
      attribute(_names.textLength),
      attribute(_names.lengthAdjust),
      preserves: _preserves(node),
      style: style,
      textStyle: SvgShapeCache.idOf(styler.textStyle(style, color: 0xFF000000)),
      viewportWidth: host.viewportWidth,
      viewportHeight: host.viewportHeight,
    );
  }

  (List<_Glyph>, List<_Run>)? _laidOut(int node, SvgTextStyler styler) {
    laidOut++;
    final glyphs = <_Glyph>[];
    final owners = <(int, int, int)>[];
    _collect(node, glyphs, owners, preserve: _preserves(node));
    _trim(glyphs, node);
    if (glyphs.isEmpty) return null;
    // Trimming may have dropped the last characters an element held.
    for (var index = 0; index < owners.length; index++) {
      final (element, start, end) = owners[index];
      owners[index] = (
        element,
        math.min(start, glyphs.length),
        math.min(end, glyphs.length),
      );
    }
    _addressPositions(node, glyphs, owners);
    _markClusters(glyphs, host.styleOf(node));
    // Vertical text runs down its line: laid out as across one, with x and
    // y, dx and dy swapped, and turned back.
    final rootStyle = host.styleOf(node);
    final vertical = switch (rootStyle.keywordOf(Prop.writingMode)) {
      Kw.verticalRl || Kw.verticalLr || Kw.sidewaysRl || Kw.sidewaysLr => true,
      _ => false,
    };
    // Advances come from shaping the characters of a unit together, as
    // Chrome shapes them, kerning included, wherever `dx`, `dy` and
    // `rotate` then put them; drawn, a run ends where any character is
    // placed or turned.
    final units = _units(glyphs, vertical: vertical);
    for (final unit in units) {
      final complex = switch (vertical) {
        true => _isComplexDown(unit, rootStyle),
        false => _isComplex(unit, rootStyle),
      };
      if (complex) {
        _measureComplex(unit, rootStyle, styler);
        continue;
      }
      for (final run in _runs(unit.glyphs, shifts: false)) {
        final runStyle = host.styleOf(run.element);
        styler.prepareText(run.text, runStyle);
        _measure(run, runStyle, styler);
      }
    }
    final shifts = <int, double>{};
    for (final glyph in glyphs) {
      glyph.shift = shifts[glyph.element] ??= _shiftUnder(glyph.element, node);
    }
    if (vertical) _toVertical(glyphs);
    for (final unit in units) {
      if (unit.complex) continue;
      var inline = 0.0;
      for (final glyph in unit.glyphs) {
        glyph.inkLeft = inline;
        inline += glyph.advance;
      }
    }
    _place(units, vertical: vertical);
    _applyTextLengths(node, glyphs, owners);
    final runs = [
      for (final unit in units)
        ...switch (unit.complex) {
          true => _fragments(unit),
          false => _runs(unit.glyphs),
        },
    ];
    _anchor(glyphs);
    if (vertical) {
      for (final glyph in glyphs) {
        final inline = glyph.left;
        glyph
          ..left = glyph.top
          ..top = inline;
      }
    }
    _alongPaths(glyphs);
    return (glyphs, runs);
  }

  /// Shapes [unit] as one paragraph, across its elements and in the
  /// direction of its line, and gives each character the advance and place
  /// its cluster has there: a character inside a cluster, as a combining
  /// mark is, goes with the one it starts with.
  void _measureComplex(
    _Unit unit,
    ComputedStyle rootStyle,
    SvgTextStyler styler,
  ) {
    unit
      ..complex = true
      ..direction = switch (rootStyle.keywordOf(Prop.direction)) {
        Kw.rtl => ui.TextDirection.rtl,
        _ => ui.TextDirection.ltr,
      };
    if (rootStyle.keywordOf(Prop.unicodeBidi) == Kw.bidiOverride) {
      unit
        ..prefix = switch (unit.direction) {
          ui.TextDirection.rtl => '\u202E',
          ui.TextDirection.ltr => '\u202D',
        }
        ..suffix = '\u202C';
    }
    final text = StringBuffer();
    var spanStart = 0;
    var element = unit.glyphs.first.element;
    for (final glyph in unit.glyphs) {
      if (glyph.element != element) {
        unit.spans.add((start: spanStart, end: text.length, element: element));
        spanStart = text.length;
        element = glyph.element;
      }
      unit.offsets.add(text.length);
      text.write(glyph.text);
    }
    unit.text = text.toString();
    unit.spans.add((start: spanStart, end: unit.text.length, element: element));
    final extents = <int, (double, double)>{};
    for (final span in unit.spans) {
      final style = host.styleOf(span.element);
      final part = unit.text.substring(span.start, span.end);
      styler.prepareText(part, style);
      extents[span.element] ??= _extentOf(part, style, styler);
    }
    shaped++;
    final paragraph = _unitParagraph(unit, styler);
    final lead = unit.prefix.length;
    var left = 0.0;
    for (final (index, glyph) in unit.glyphs.indexed) {
      final offset = unit.offsets[index] + lead;
      final (ascent, descent) = extents[glyph.element] ?? (0.0, 0.0);
      glyph
        ..ascent = ascent
        ..descent = descent;
      final info = paragraph.getGlyphInfoAt(offset);
      if (info == null) {
        glyph
          ..inkLeft = left
          ..advance = 0;
        continue;
      }
      final bounds = info.graphemeClusterLayoutBounds;
      final middle = info.graphemeClusterCodeUnitRange.start < offset;
      left = bounds.left;
      glyph
        ..inkLeft = left
        ..middle = middle
        ..rtl = info.writingDirection == ui.TextDirection.rtl
        ..advance = switch (middle) {
          true => 0,
          false => bounds.width,
        };
    }
    paragraph.dispose();
  }

  /// Marks the characters inside a cluster, as a combining mark is, which
  /// are not moved or turned on their own: they go with the character
  /// their cluster starts with, as in Chrome.
  void _markClusters(List<_Glyph> glyphs, ComputedStyle style) {
    final complex = glyphs.any((glyph) => glyph.text.codeUnitAt(0) >= 0x300);
    if (!complex) return;
    final text = glyphs.map((glyph) => glyph.text).join();
    final paragraph = _paragraph(
      text,
      style,
      ui.TextStyle(fontSize: style.textFontSize),
      faced: false,
    );
    var offset = 0;
    for (final glyph in glyphs) {
      final range = paragraph
          .getGlyphInfoAt(offset)
          ?.graphemeClusterCodeUnitRange;
      offset += glyph.text.length;
      if (range == null || range.start >= offset - glyph.text.length) continue;
      // An `x` or `y` still starts a chunk there, which splits the
      // cluster, as in Chrome.
      glyph
        ..middle = true
        ..dx = 0
        ..dy = 0
        ..rotate = 0
        ..rotated = false;
    }
    paragraph.dispose();
  }

  /// The ascent and descent of the font of [style], set with [text].
  (double, double) _extentOf(
    String text,
    ComputedStyle style,
    SvgTextStyler styler,
  ) {
    if (styler.fontExtent(style) case final font?) {
      return (font.ascent, font.descent);
    }
    final paragraph = _paragraph(
      text,
      style,
      styler.textStyle(style, color: 0xFF000000),
    );
    final metrics = paragraph.computeLineMetrics();
    paragraph.dispose();
    return switch (metrics) {
      [] => (style.textFontSize * 0.9, style.textFontSize * 0.25),
      [final line, ...] => (line.ascent, line.descent),
    };
  }

  /// The paragraph of [unit], its characters from [inkStart] to [inkEnd]
  /// drawn in [ink], the others in nothing, so each keeps the shape it has
  /// among its neighbours; all of them, in black, without an ink range.
  ui.Paragraph _unitParagraph(
    _Unit unit,
    SvgTextStyler styler, {
    int inkStart = 0,
    int? inkEnd,
    ui.Paint? ink,
  }) {
    final end = inkEnd ?? unit.text.length;
    // Set from the left, right-to-left too, so a line of no set width
    // starts at 0.
    final builder = ui.ParagraphBuilder(
      ui.ParagraphStyle(
        textDirection: unit.direction,
        textAlign: ui.TextAlign.left,
        maxLines: 1,
      ),
    );
    final firstStyle = host.styleOf(unit.spans.first.element);
    builder
      ..pushStyle(styler.textStyle(firstStyle, color: 0xFF000000))
      ..addText(unit.prefix);
    for (final span in unit.spans) {
      final style = host.styleOf(span.element);
      builder.pushStyle(styler.textStyle(style, color: 0xFF000000));
      final faces = [
        for (final face in styler.faces(
          unit.text.substring(span.start, span.end),
          style,
        ))
          (
            start: face.start + span.start,
            end: face.end + span.start,
            style: face.style,
          ),
      ];
      final cuts = <int>{
        span.start,
        span.end,
        if (inkStart > span.start && inkStart < span.end) inkStart,
        if (end > span.start && end < span.end) end,
        for (final face in faces) ...[face.start, face.end],
      }.toList()..sort();
      for (var index = 0; index + 1 < cuts.length; index++) {
        final from = cuts[index];
        final to = cuts[index + 1];
        final inked = from >= inkStart && to <= end;
        builder.pushStyle(
          ui.TextStyle(
            foreground: switch (inked) {
              true => ink,
              false => ui.Paint()..color = const ui.Color(0x00000000),
            },
          ),
        );
        final face = faces.where(
          (face) => face.start <= from && to <= face.end,
        );
        if (face.isNotEmpty) builder.pushStyle(face.first.style);
        _addCased(builder, unit.text.substring(from, to), style);
        builder.pop();
        if (face.isNotEmpty) builder.pop();
      }
      builder.pop();
    }
    builder
      ..addText(unit.suffix)
      ..pop();
    return builder.build()
      ..layout(const ui.ParagraphConstraints(width: double.infinity));
  }

  /// Splits [unit], set as a whole, into the runs drawn from its paragraph:
  /// a run ends where the element changes, or a character stands apart
  /// from where the paragraph sets it next to the one before, turned, moved
  /// or spread by `textLength`, or laid along a path.
  List<_Run> _fragments(_Unit unit) {
    final runs = <_Run>[];
    List<_Glyph>? current;
    for (final glyph in unit.glyphs) {
      if (current != null && glyph.middle) {
        current.add(glyph);
        continue;
      }
      final first = current?.first;
      final together =
          first != null &&
          glyph.element == first.element &&
          glyph.path == DocumentArena.noNode &&
          glyph.rotate == 0 &&
          first.rotate == 0 &&
          glyph.scale == first.scale &&
          (glyph.top - first.top).abs() < 1e-6 &&
          (glyph.left -
                      first.left -
                      (glyph.inkLeft - first.inkLeft) * first.scale)
                  .abs() <
              1e-6;
      if (current != null && together) {
        current.add(glyph);
        continue;
      }
      current = [glyph];
      runs.add(_Run(current, glyph.element, unit));
    }
    return runs;
  }

  /// Whether [element] is set down a vertical line.
  bool _vertical(int element) => switch (host
      .styleOf(element)
      .keywordOf(Prop.writingMode)) {
    Kw.verticalRl || Kw.verticalLr || Kw.sidewaysRl || Kw.sidewaysLr => true,
    _ => false,
  };

  /// Splits the characters into units shaped as one (see [_Unit]); down a
  /// [vertical] line holding joined or right-to-left characters, those
  /// standing upright are apart from those turned on their side.
  List<_Unit> _units(List<_Glyph> glyphs, {required bool vertical}) {
    final units = <_Unit>[];
    List<_Glyph>? current;
    // Only text that has characters to set as a whole is split so: other
    // text is measured as it always was.
    final splits =
        vertical &&
        glyphs.any(
          (glyph) =>
              glyph.text.codeUnitAt(0) >= 0x300 &&
              !_standsUpright(glyph.text.runes.first),
        );
    // The last glyph is indexed rather than read with `last`, which on a
    // list of a kind the compiler cannot tell keeps `last` of every typed
    // list in an app.
    for (final glyph in glyphs) {
      final turnsApart =
          splits &&
          current != null &&
          _standsUpright(glyph.text.runes.first) !=
              _standsUpright(current[current.length - 1].text.runes.first);
      final breaks =
          current == null ||
          turnsApart ||
          glyph.x != null ||
          glyph.y != null ||
          glyph.path != current[current.length - 1].path;
      if (breaks) {
        current = [glyph];
        units.add(_Unit(current));
        continue;
      }
      current.add(glyph);
    }
    return units;
  }

  /// Whether [unit] is set as a whole (see [_Unit]): text that is not all
  /// Latin without combining marks, or a line set right to left or with
  /// its order forced.
  bool _isComplex(_Unit unit, ComputedStyle rootStyle) {
    if (rootStyle.keywordOf(Prop.direction) == Kw.rtl) return true;
    // Characters of several elements set alike but for their paint are
    // shaped together, kerned across the elements, as Chrome shapes them.
    final element = unit.glyphs.first.element;
    final style = host.styleOf(element);
    for (final glyph in unit.glyphs) {
      if (glyph.element == element) continue;
      final other = host.styleOf(glyph.element);
      final spacedAlike =
          other.textLetterSpacing == style.textLetterSpacing &&
          other.textWordSpacing == style.textWordSpacing;
      if (spacedAlike) return true;
    }
    if (rootStyle.keywordOf(Prop.unicodeBidi) == Kw.bidiOverride) return true;
    for (final glyph in unit.glyphs) {
      if (glyph.text.codeUnitAt(0) >= 0x300) return true;
    }
    return false;
  }

  /// Whether [unit], down a vertical line, is set as a whole: characters
  /// turned on their side, as across a line, when they are joined or set
  /// right to left; upright ones each stand alone.
  bool _isComplexDown(_Unit unit, ComputedStyle rootStyle) {
    final upright = unit.glyphs.any(
      (glyph) => _standsUpright(glyph.text.runes.first),
    );
    if (upright) return false;
    final forced =
        rootStyle.keywordOf(Prop.direction) == Kw.rtl ||
        rootStyle.keywordOf(Prop.unicodeBidi) == Kw.bidiOverride;
    return forced ||
        unit.glyphs.any((glyph) => glyph.text.codeUnitAt(0) >= 0x300);
  }

  /// Readies [glyphs] to be laid out down a line: each advances by its
  /// width turned on its side, or by its height, an em, standing upright,
  /// and its positions swap axes.
  void _toVertical(List<_Glyph> glyphs) {
    for (final glyph in glyphs) {
      final (x, y, dx, dy) = (glyph.x, glyph.y, glyph.dx, glyph.dy);
      glyph
        ..vertical = true
        ..width = glyph.advance
        ..upright = _standsUpright(glyph.text.runes.first)
        ..x = y
        ..y = x
        ..dx = dy
        ..dy = dx;
      if (glyph.upright) {
        final style = host.styleOf(glyph.element);
        glyph.advance = style.textFontSize + style.textLetterSpacing;
      }
    }
  }

  /// Whether [rune] stands upright in vertical text with
  /// `text-orientation: mixed`: the scripts of East Asia and their full-width
  /// forms do, as their Unicode vertical orientation says.
  static bool _standsUpright(int rune) =>
      (rune >= 0x1100 && rune <= 0x11FF) ||
      (rune >= 0x2E80 && rune <= 0xA4CF) ||
      (rune >= 0xA960 && rune <= 0xA97F) ||
      (rune >= 0xAC00 && rune <= 0xD7FF) ||
      (rune >= 0xF900 && rune <= 0xFAFF) ||
      (rune >= 0xFE10 && rune <= 0xFE1F) ||
      (rune >= 0xFE30 && rune <= 0xFE4F) ||
      (rune >= 0xFF01 && rune <= 0xFF60) ||
      (rune >= 0xFFE0 && rune <= 0xFFE6) ||
      (rune >= 0x1F000 && rune <= 0x1FAFF) ||
      (rune >= 0x20000 && rune <= 0x3FFFD);

  /// How far the `baseline-shift` of [element] and of the elements around
  /// it up to the `<text>` [root] raise its characters: each shift adds to
  /// those of the elements holding it, as in Chrome, which shifts the
  /// `<text>` itself too.
  double _shiftUnder(int element, int root) {
    var total = 0.0;
    var cursor = element;
    while (cursor != DocumentArena.noNode) {
      total += _ownShift(cursor);
      if (cursor == root) break;
      cursor = _arena.parentIdx[cursor];
    }
    return total;
  }

  double _ownShift(int element) {
    final style = host.styleOf(element);
    final atom = style.rawAtom(Prop.baselineShift);
    if (atom < 0) return 0;
    final value = _atoms.resolve(atom).trim().toLowerCase();
    return switch (value) {
      '' || 'baseline' || 'none' || 'inherit' || 'initial' => 0,
      // Half the height of the font, as Chrome raises and lowers them.
      'super' => _fontHeight(style) / 2,
      'sub' => -_fontHeight(style) / 2,
      _ when value.endsWith('%') =>
        (double.tryParse(value.substring(0, value.length - 1)) ?? 0) *
            style.textFontSize /
            100,
      _ => _shiftLength(value, style, element),
    };
  }

  double _shiftLength(String value, ComputedStyle style, int element) {
    final plain = double.tryParse(value);
    if (plain != null) return plain;
    if (!_knownLength.hasMatch(value)) return 0;
    return host.lengthIn(value, style.textFontSize, element);
  }

  /// The ascent and descent of the font of [style] together.
  double _fontHeight(ComputedStyle style) {
    final styler = host.text;
    if (styler == null) return style.textFontSize;
    if (styler.fontExtent(style) case final font?) {
      return font.ascent + font.descent;
    }
    final builder = ui.ParagraphBuilder(
      ui.ParagraphStyle(textDirection: ui.TextDirection.ltr, maxLines: 1),
    )..pushStyle(styler.textStyle(style, color: 0xFF000000));
    builder.addText('x');
    final paragraph = builder.build()
      ..layout(const ui.ParagraphConstraints(width: double.infinity));
    final metrics = paragraph.computeLineMetrics();
    paragraph.dispose();
    if (metrics.isEmpty) return style.textFontSize;
    return metrics.first.ascent + metrics.first.descent;
  }

  /// The box of the whole text, which `objectBoundingBox` paints and
  /// filter regions read: from the first character's start to the last
  /// one's end, and from the ascent to the descent of its font; `null` when
  /// no character shows, as along a path with no length.
  ///
  /// Drawn [scale] times its user units on the screen, a glyph's ascent and
  /// descent are its font's rounded at that size, as Chrome rounds the
  /// metrics of the font it scales for the screen.
  ui.Rect? _bounds(
    List<_Glyph> glyphs,
    ComputedStyle style, {
    double scale = 1,
  }) {
    var left = double.infinity;
    var right = double.negativeInfinity;
    var top = double.infinity;
    var bottom = double.negativeInfinity;
    for (final glyph in glyphs) {
      if (glyph.hidden) continue;
      final size = host.styleOf(glyph.element).textFontSize;
      if (glyph.vertical) {
        left = math.min(left, glyph.left - size / 2);
        right = math.max(right, glyph.left + size / 2);
        top = math.min(top, glyph.top);
        bottom = math.max(bottom, glyph.top + glyph.advance);
        continue;
      }
      final extent = switch (scale == 1) {
        true => null,
        false => host.text?.fontExtentAt(host.styleOf(glyph.element), scale),
      };
      final ascent = extent?.ascent ?? glyph.ascent;
      final descent = extent?.descent ?? glyph.descent;
      // Moved to another baseline, the text is drawn lower or higher, and
      // its box goes with it.
      final glyphStyle = host.styleOf(glyph.element);
      final keyword = _baselineKeyword(glyphStyle);
      final drop = switch (keyword.isEmpty) {
        true => 0.0,
        false => _shiftFor(
          keyword,
          glyphStyle,
          glyph.ascent.roundToDouble(),
          glyph.descent.roundToDouble(),
        ),
      };
      final baseline = glyph.top - glyph.shift + drop;
      left = math.min(left, glyph.left);
      right = math.max(right, glyph.left + glyph.advance);
      top = math.min(top, baseline - ascent);
      bottom = math.max(bottom, baseline + descent);
    }
    final noneShown = left > right;
    if (noneShown) return null;
    return ui.Rect.fromLTRB(left, top, right, bottom);
  }

  bool _preserves(int node) {
    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      if (_arena.attribute(cursor, _names.xmlSpace) case final value?) {
        return value.trim() == 'preserve';
      }
      cursor = _arena.parentIdx[cursor];
    }
    return false;
  }

  /// Adds the characters under [node] in order, noting for each element
  /// the range of characters it holds.
  void _collect(
    int node,
    List<_Glyph> glyphs,
    List<(int, int, int)> owners, {
    required bool preserve,
    int path = DocumentArena.noNode,
  }) {
    final start = glyphs.length;
    var child = _arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      final tag = _arena.tagAtom[child];
      // An element set in another writing mode than the text around it
      // shows nothing, as in Chrome.
      final shown =
          _arena.isElement(child) &&
          !host.styleOf(child).isDisplayNone &&
          _vertical(child) == _vertical(node);
      final keeps = switch (_arena.attribute(child, _names.xmlSpace)) {
        final value? => value.trim() == 'preserve',
        null => preserve,
      };
      // A `<textPath>` lays its characters along the path it names; one
      // naming none, or inside another, shows nothing, as in Chrome, and so
      // does a `<text>` inside another.
      final alongPath =
          shown &&
          tag == _names.textPath &&
          path == DocumentArena.noNode &&
          host.textPathOf(child) != null;
      if (tag == Atoms.text) {
        _addText(
          _arena.textOf(child),
          node,
          glyphs,
          preserve: preserve,
          path: path,
        );
      } else if (shown && (tag == _names.tspan || tag == _names.a)) {
        _collect(child, glyphs, owners, preserve: keeps, path: path);
      } else if (alongPath) {
        _collect(child, glyphs, owners, preserve: keeps, path: child);
      }
      child = _arena.nextSiblingIdx[child];
    }
    owners.add((node, start, glyphs.length));
  }

  void _addText(
    String raw,
    int element,
    List<_Glyph> glyphs, {
    required bool preserve,
    required int path,
  }) {
    final text = switch (preserve) {
      true => raw.replaceAll(_breaksAndTabs, ' '),
      false => raw.replaceAll(_breaks, '').replaceAll('\t', ' '),
    };
    for (final rune in text.runes) {
      final char = String.fromCharCode(rune);
      final collapses =
          !preserve &&
          char == ' ' &&
          (glyphs.isEmpty || glyphs.last.text == ' ');
      if (collapses) continue;
      glyphs.add(_Glyph(char, element)..path = path);
    }
  }

  /// Drops the trailing space of the whole text, as Chrome does without
  /// `xml:space="preserve"`.
  void _trim(List<_Glyph> glyphs, int node) {
    if (_preserves(node)) return;
    while (glyphs.isNotEmpty && glyphs.last.text == ' ') {
      glyphs.removeLast();
    }
  }

  /// The angles of [element]'s `rotate`, a list of plain numbers: one that
  /// is not makes the whole list invalid, as in Chrome.
  List<double>? _angles(int element) {
    final raw = _arena.attribute(element, _names.rotate);
    if (raw == null) return null;
    final values = <double>[];
    for (final part in svgListParts(raw)) {
      if (part.isEmpty) continue;
      final value = double.tryParse(part);
      if (value == null || !value.isFinite) return null;
      values.add(value);
    }
    return switch (values.isEmpty) {
      true => null,
      false => values,
    };
  }

  List<double>? _list(int element, int attribute, double basis) {
    final raw = _arena.attribute(element, attribute);
    if (raw == null) return null;
    final values = [
      for (final part in svgListParts(raw))
        if (part.isNotEmpty) host.lengthIn(part, basis, element),
    ];
    return switch (values.isEmpty) {
      true => null,
      false => values,
    };
  }

  /// Gives each character the `x`, `y`, `dx`, `dy` and `rotate` of the
  /// innermost element that addresses it.
  void _addressPositions(
    int root,
    List<_Glyph> glyphs,
    List<(int, int, int)> owners,
  ) {
    // Owners are listed innermost first; apply outermost first so inner
    // lists win.
    for (final (element, start, end) in owners.reversed) {
      // A `<textPath>` takes no positions of its own.
      if (_arena.tagAtom[element] == _names.textPath) continue;
      final xs = _list(element, _names.x, host.viewportWidth);
      final ys = _list(element, _names.y, host.viewportHeight);
      final dxs = _list(element, _names.dx, host.viewportWidth);
      final dys = _list(element, _names.dy, host.viewportHeight);
      final rotations = _angles(element);
      for (var index = start; index < end; index++) {
        final local = index - start;
        final glyph = glyphs[index];
        if (xs != null && local < xs.length) glyph.x = xs[local];
        if (ys != null && local < ys.length) glyph.y = ys[local];
        if (dxs != null && local < dxs.length) glyph.dx = dxs[local];
        if (dys != null && local < dys.length) glyph.dy = dys[local];
        if (rotations != null) {
          glyph
            ..rotate = rotations[math.min(local, rotations.length - 1)]
            ..rotated = true;
        }
      }
    }
    final first = glyphs.first;
    first.x ??= 0;
    first.y ??= 0;
  }

  /// Splits the characters into runs drawn as one: a run ends where the
  /// element changes or a character is placed or turned on its own.
  List<_Run> _runs(List<_Glyph> glyphs, {bool shifts = true}) {
    final runs = <_Run>[];
    List<_Glyph>? current;
    var element = DocumentArena.noNode;
    for (final glyph in glyphs) {
      final shifted = glyph.dx != 0 || glyph.dy != 0 || glyph.rotate != 0;
      // Characters turned on their side down a vertical line are drawn
      // together, joined as across one; upright ones each on their own.
      final alone =
          glyph.path != DocumentArena.noNode ||
          glyph.upright ||
          (current != null && current[current.length - 1].upright);
      final afterTurned =
          current != null && current[current.length - 1].rotate != 0;
      // A run is drawn with one spacing between its characters, which
      // `textLength` on elements inside others may make uneven.
      final uneven =
          current != null &&
          current[current.length - 1].spacing != current.first.spacing;
      final placed =
          glyph.x != null ||
          glyph.y != null ||
          uneven ||
          (shifts && (shifted || alone || afterTurned));
      final breaks = current == null || placed || glyph.element != element;
      if (breaks) {
        current = [glyph];
        element = glyph.element;
        runs.add(_Run(current, element));
        continue;
      }
      current.add(glyph);
    }
    return runs;
  }

  ui.Paragraph _paragraph(
    String text,
    ComputedStyle style,
    ui.TextStyle textStyle, {
    double extraSpacing = 0,
    ui.Paint? foreground,
    bool faced = true,
  }) {
    final builder = ui.ParagraphBuilder(
      ui.ParagraphStyle(textDirection: ui.TextDirection.ltr, maxLines: 1),
    )..pushStyle(textStyle);
    if (extraSpacing != 0 || foreground != null) {
      builder.pushStyle(
        ui.TextStyle(
          letterSpacing: switch (extraSpacing) {
            0 => null,
            final extra => SvgTextNumbers.spacing(
              style.textLetterSpacing + extra,
            ),
          },
          foreground: foreground,
        ),
      );
    }
    final faces = switch (faced) {
      true => host.text?.faces(text, style) ?? const <SvgFaceStretch>[],
      false => const <SvgFaceStretch>[],
    };
    var done = 0;
    for (final face in faces) {
      if (face.start > done) {
        _addCased(builder, text.substring(done, face.start), style);
      }
      builder.pushStyle(face.style);
      _addCased(builder, text.substring(face.start, face.end), style);
      builder.pop();
      done = face.end;
    }
    if (done < text.length) _addCased(builder, text.substring(done), style);
    return builder.build()
      ..layout(const ui.ParagraphConstraints(width: double.infinity));
  }

  /// Adds [text] in [style]: with `font-variant: small-caps`, in the small
  /// capitals of its font, or, when it has none, letters that would be
  /// lowercase (every letter with `all-small-caps`) as capitals at 0.7 of
  /// the size, as Chrome synthesizes them; a letter whose capital is longer
  /// stays as it is, so each character keeps its place in the text.
  void _addCased(
    ui.ParagraphBuilder builder,
    String text,
    ComputedStyle style,
  ) {
    final caps = style.fontVariantCaps;
    if (caps == Kw.normal) {
      builder.addText(text);
      return;
    }
    if (_hasSmallCaps(style)) {
      builder
        ..pushStyle(
          ui.TextStyle(
            fontFeatures: [
              const ui.FontFeature.enable('smcp'),
              if (caps == Kw.allSmallCaps) const ui.FontFeature.enable('c2sc'),
            ],
          ),
        )
        ..addText(text)
        ..pop();
      return;
    }
    final small = ui.TextStyle(
      fontSize: style.textFontSize * 0.7,
    );
    final piece = StringBuffer();
    var shrinking = false;
    void flush() {
      if (piece.isEmpty) return;
      if (shrinking) builder.pushStyle(small);
      builder.addText(piece.toString());
      if (shrinking) builder.pop();
      piece.clear();
    }

    for (var index = 0; index < text.length; index++) {
      final char = text[index];
      final upper = char.toUpperCase();
      final letter = upper != char.toLowerCase();
      final shrinks =
          letter &&
          upper.length == 1 &&
          (caps == Kw.allSmallCaps || char != upper);
      if (shrinks != shrinking) {
        flush();
        shrinking = shrinks;
      }
      piece.write(switch (shrinks) {
        true => upper,
        false => char,
      });
    }
    flush();
  }

  /// Whether the font of [style] has small capitals: its lowercase letters
  /// set otherwise with its `smcp` feature.
  bool _hasSmallCaps(ComputedStyle style) {
    final styler = host.text;
    if (styler == null) return false;
    final textStyle = styler.textStyle(style, color: 0xFF000000);
    final id = SvgShapeCache.idOf(textStyle);
    if (_smallCaps[id] case final known?) return known;
    double width(List<ui.FontFeature> features) {
      final builder =
          ui.ParagraphBuilder(
              ui.ParagraphStyle(textDirection: ui.TextDirection.ltr),
            )
            ..pushStyle(textStyle)
            ..pushStyle(ui.TextStyle(fontFeatures: features))
            ..addText('abcdefghijklmnopqrstuvwxyz');
      final paragraph = builder.build()
        ..layout(const ui.ParagraphConstraints(width: double.infinity));
      final measured = paragraph.longestLine;
      paragraph.dispose();
      return measured;
    }

    return _smallCaps[id] =
        width(const [ui.FontFeature.enable('smcp')]) != width(const []);
  }

  /// The paint text in [style] is filled with when it is a colour, as the
  /// paragraph it is shaped with can be laid out in.
  ui.Paint? _plainFill(ComputedStyle style) =>
      switch (style.kindOf(Prop.fill)) {
        ValueKind.color || ValueKind.currentColor => host.paintFor(
          style,
          Prop.fill,
          style.numberOf(Prop.fillOpacity),
          ui.Rect.zero,
        ),
        _ => null,
      };

  /// Whether fonts have small capitals, by the number of their text style.
  static final Map<int, bool> _smallCaps = {};

  /// Gives each character of [run] its advance.
  void _measure(_Run run, ComputedStyle style, SvgTextStyler styler) {
    final text = run.text;
    final textStyle = styler.textStyle(style, color: 0xFF000000);
    // Small capitals are not told apart by the text style alone.
    final settled =
        styler is SvgSettledStyler && style.fontVariantCaps == Kw.normal;
    final kept = switch (settled) {
      true => SvgShapeCache.shapeOf(text, textStyle),
      false => null,
    };
    final fill = switch (settled) {
      true => _plainFill(style),
      false => null,
    };
    final shape = kept ?? _shape(text, style, textStyle, run.glyphs, fill);
    if (settled && kept == null) {
      SvgShapeCache.keepShape(text, textStyle, shape);
    }
    final (ascent, descent) = switch (styler.fontExtent(style)) {
      final font? => (font.ascent, font.descent),
      null => (shape.ascent, shape.descent),
    };
    for (final (index, glyph) in run.glyphs.indexed) {
      glyph
        ..ascent = ascent
        ..descent = descent
        ..advance = shape.advances[index];
    }
  }

  /// Shapes [text], the characters of [glyphs], for each one's advance;
  /// with [fill], in that paint, and keeps the paragraph it shaped to fill
  /// the text where it is spaced as its font spaces it (see
  /// [_inkedParagraph]).
  SvgShape _shape(
    String text,
    ComputedStyle style,
    ui.TextStyle textStyle,
    List<_Glyph> glyphs,
    ui.Paint? fill,
  ) {
    shaped++;
    final paragraph = _paragraph(text, style, textStyle, foreground: fill);
    final metrics = paragraph.computeLineMetrics();
    final (ascent, descent) = switch (metrics) {
      [] => (style.textFontSize * 0.9, style.textFontSize * 0.25),
      [final line, ...] => (line.ascent, line.descent),
    };
    final advances = <double>[];
    var offset = 0;
    var left = 0.0;
    for (final glyph in glyphs) {
      final end = offset + glyph.text.length;
      final boxes = paragraph.getBoxesForRange(offset, end);
      final right = switch (boxes.isEmpty) {
        true => left,
        false => boxes.map((box) => box.right).reduce(math.max),
      };
      advances.add(math.max(0, right - left));
      left = math.max(left, right);
      offset = end;
    }
    final shape = (advances: advances, ascent: ascent, descent: descent);
    if (fill == null) {
      paragraph.dispose();
      return shape;
    }
    final key = (
      0.0,
      fill.color.toARGB32(),
      fill.style,
      fill.strokeWidth,
      fill.strokeJoin,
    );
    if (SvgShapeCache.paragraphOf(text, textStyle, key) != null) {
      paragraph.dispose();
      return shape;
    }
    SvgShapeCache.keepParagraph(text, textStyle, key, paragraph);
    return shape;
  }

  /// The paragraph [run] is drawn with in [ink], kept for every picture
  /// when [styler] keeps its fonts; [owned] when the caller disposes it.
  (ui.Paragraph, bool owned) _inkedParagraph(
    _Run run,
    ComputedStyle style,
    SvgTextStyler styler,
    double extraSpacing,
    ui.Paint ink,
  ) {
    final text = run.text;
    final textStyle = styler.textStyle(style, color: 0xFF000000);
    final key = (
      extraSpacing,
      ink.color.toARGB32(),
      ink.style,
      ink.strokeWidth,
      ink.strokeJoin,
    );
    final settled =
        styler is SvgSettledStyler &&
        ink.shader == null &&
        style.fontVariantCaps == Kw.normal;
    if (settled) {
      if (SvgShapeCache.paragraphOf(text, textStyle, key) case final kept?) {
        return (kept, false);
      }
    }
    paragraphsBuilt++;
    final paragraph = _paragraph(
      text,
      style,
      textStyle,
      extraSpacing: extraSpacing,
      foreground: ink,
    );
    if (!settled) return (paragraph, true);
    SvgShapeCache.keepParagraph(text, textStyle, key, paragraph);
    return (paragraph, false);
  }

  /// The paragraph of [unit] that inks the characters of [run] in [ink].
  ui.Paragraph _inRun(
    _Unit unit,
    _Run run,
    SvgTextStyler styler,
    ui.Paint ink,
  ) {
    paragraphsBuilt++;
    final first = unit.glyphs.indexOf(run.glyphs.first);
    final last = run.glyphs.last;
    final lastIndex = unit.glyphs.indexOf(last);
    return _unitParagraph(
      unit,
      styler,
      inkStart: unit.offsets[first],
      inkEnd: unit.offsets[lastIndex] + last.text.length,
      ink: ink,
    );
  }

  /// Puts each unit after the one before, at its own `x` and `y` when it
  /// has them, and each of its characters where its paragraph sets it,
  /// moved by the `dx` and `dy` of every character up to it. What follows
  /// a `<textPath>` goes on from the end of its path, as in Chrome; down a
  /// [vertical] line, the line's `x` and `y` are swapped.
  void _place(List<_Unit> units, {required bool vertical}) {
    var pen = 0.0;
    var shift = 0.0;
    var y = 0.0;
    var path = DocumentArena.noNode;
    // How far the line the text would be set on runs past the pen.
    var lineShift = 0.0;
    _pathBaselines.clear();
    for (final unit in units) {
      final first = unit.glyphs.first;
      // A path's characters start a chunk at its start; across it, `x`
      // is the distance along it and `y` the distance off it.
      if (first.path != path) {
        final left = path;
        path = first.path;
        if (path != DocumentArena.noNode) {
          lineShift += pen + shift;
          pen = 0;
          shift = 0;
          first.startsChunk = true;
          _pathBaselines[path] = y;
        } else if (_endOf(left) case final end?) {
          final before = pen;
          (pen, y) = switch (vertical) {
            true => (end.dy, end.dx),
            false => (end.dx, end.dy),
          };
          lineShift += before + shift - pen;
          shift = 0;
          first.startsChunk = true;
        }
      }
      if (first.x case final absolute?) {
        lineShift += pen + shift - absolute;
        pen = absolute;
        shift = 0;
        first.startsChunk = true;
      }
      for (final glyph in unit.glyphs) {
        if (glyph.y case final absolute? when path == DocumentArena.noNode) {
          y = absolute;
          glyph.startsChunk = true;
        }
        shift += glyph.dx;
        y += glyph.dy;
        glyph
          ..left = pen + glyph.inkLeft + shift
          ..top = y
          ..lineShift = lineShift;
        if (glyph == first) first.anchor = pen + shift;
      }
      pen += unit.width;
    }
  }

  /// The point the path of [textPath] ends at, if it has one.
  ui.Offset? _endOf(int textPath) {
    if (textPath == DocumentArena.noNode) return null;
    final segments = host.textPathOf(textPath)?.computeMetrics().toList();
    if (segments == null || segments.isEmpty) return null;
    final last = segments.last;
    return last.getTangentForOffset(last.length)?.position;
  }

  /// The `y` each `<textPath>` started at, which the distance of its
  /// characters off the path is measured from.
  final Map<int, double> _pathBaselines = {};

  /// Lays the characters of each `<textPath>` along its path, each by the
  /// middle of its advance, turned with the path there; one whose middle
  /// falls off either end is not drawn.
  void _alongPaths(List<_Glyph> glyphs) {
    var path = DocumentArena.noNode;
    List<ui.PathMetric> segments = const [];
    var total = 0.0;
    var start = 0.0;
    for (final glyph in glyphs) {
      if (glyph.path == DocumentArena.noNode) continue;
      if (glyph.path != path) {
        path = glyph.path;
        segments = host.textPathOf(path)?.computeMetrics().toList() ?? const [];
        total = segments.fold(0.0, (sum, segment) => sum + segment.length);
        start = _offsetOf(path, total);
      }
      final width = glyph.advance;
      // Down a vertical line, the line runs along the path and `x` is the
      // distance off it.
      final (inline, cross) = switch (glyph.vertical) {
        true => (glyph.top, glyph.left),
        false => (glyph.left, glyph.top),
      };
      final middle = start + inline + width / 2;
      final tangent = _tangentAt(segments, middle);
      if (tangent == null || middle < 0 || middle > total) {
        glyph.hidden = true;
        continue;
      }
      // Tangent.angle turns the other way, as y grows upwards in it.
      final angle = math.atan2(tangent.vector.dy, tangent.vector.dx);
      if (glyph.vertical) {
        // Turned a quarter back, so the line it stands on, which runs
        // down, runs along the path; its own `rotate` turns it about the
        // middle of its advance.
        final line = angle - math.pi / 2;
        final turned = line + glyph.rotate * math.pi / 180;
        final off = cross - (_pathBaselines[path] ?? 0);
        final origin =
            tangent.position +
            ui.Offset(math.cos(line), math.sin(line)) * off +
            ui.Offset(math.sin(turned), -math.cos(turned)) * (width / 2);
        glyph
          ..left = origin.dx
          ..top = origin.dy
          ..rotate = turned * 180 / math.pi
          ..rotated = true;
        continue;
      }
      final along = ui.Offset(math.cos(angle), math.sin(angle));
      final across = ui.Offset(-along.dy, along.dx);
      final off = cross - (_pathBaselines[path] ?? 0);
      // Its own `rotate` turns it about the middle of its advance too, and
      // its baseline shift raises it as it is turned.
      final turned = angle + glyph.rotate * math.pi / 180;
      final (cos, sin) = (math.cos(turned), math.sin(turned));
      final (startX, startY) = (-width / 2, -glyph.shift);
      final origin =
          tangent.position +
          across * off +
          ui.Offset(startX * cos - startY * sin, startX * sin + startY * cos);
      glyph
        ..left = origin.dx
        ..top = origin.dy
        ..shift = 0
        ..rotate = turned * 180 / math.pi
        ..rotated = true;
    }
  }

  /// Where along a path of length [total] the characters of [textPath]
  /// start: its `startOffset`, a length in the path's own `pathLength`
  /// units when it has one, or a percentage of the path.
  double _offsetOf(int textPath, double total) {
    final raw = _arena.attribute(textPath, _names.startOffset)?.trim();
    if (raw == null || raw.isEmpty) return 0;
    if (raw.endsWith('%')) {
      final percent = double.tryParse(raw.substring(0, raw.length - 1));
      return (percent ?? 0) * total / 100;
    }
    final length = host.lengthIn(raw, total, textPath);
    final author = host.authorLengthOf(textPath);
    return switch (author) {
      final declared? => length * total / declared,
      null => length,
    };
  }

  /// The point and direction [distance] along [segments], the subpaths
  /// one after another.
  static ui.Tangent? _tangentAt(List<ui.PathMetric> segments, double distance) {
    var left = distance;
    for (final (index, segment) in segments.indexed) {
      final last = index == segments.length - 1;
      if (left <= segment.length || last) {
        return segment.getTangentForOffset(left.clamp(0, segment.length));
      }
      left -= segment.length;
    }
    return null;
  }

  /// Stretches or squeezes the characters of each element with a
  /// `textLength` to that length, by the room between them or, with
  /// `lengthAdjust="spacingAndGlyphs"`, by scaling them too. As in Chrome,
  /// which follows SVG 2's algorithm, inner elements come first, the text
  /// is spread as one line, before `x` and `y` place each chunk, and an
  /// inner element with a length of its own moves as one character.
  void _applyTextLengths(
    int root,
    List<_Glyph> glyphs,
    List<(int, int, int)> owners,
  ) {
    // The ranges spread so far, in post-order: each is the resolved
    // descendant of the next range that holds it.
    final spread = <(int, int)>[];
    for (final (element, start, end) in owners) {
      final raw = _arena.attribute(element, _names.textLength);
      if (raw == null || end <= start) continue;
      final length = host.lengthIn(raw, host.viewportWidth, element);
      // Chrome lays out a text of no length as it would be without.
      if (length <= 0) continue;
      final inner = [
        for (final range in spread)
          if (start <= range.$1 && range.$2 <= end && range != (start, end))
            range,
      ];
      spread
        ..removeWhere((range) => inner.contains(range))
        ..add((start, end));
      final line = _lineOf(glyphs, start, end);
      // The extent of its characters, wherever right-to-left text and
      // `dx` put them.
      var low = double.infinity;
      var high = double.negativeInfinity;
      for (var index = start; index < end; index++) {
        final glyph = glyphs[index];
        final at = line[index - start];
        low = math.min(low, at);
        high = math.max(high, at + glyph.advance + glyph.spacing);
      }
      final natural = high - low;
      if (natural <= 0) continue;
      final delta = length - natural;
      final glyphsToo =
          (_arena.attribute(element, _names.lengthAdjust) ?? '').trim() ==
          'spacingAndGlyphs';
      if (glyphsToo) {
        final scale = length / natural;
        for (var index = start; index < end; index++) {
          final glyph = glyphs[index];
          glyph
            ..left = low + (glyph.left - low) * scale
            ..scale = glyph.scale * scale
            ..advance = glyph.advance * scale
            ..spacing = glyph.spacing * scale;
        }
        _moveFollowing(glyphs, end, delta);
        continue;
      }
      // Whether the character at [index] takes a step after it: one of
      // this element's own, or the first of an inner element.
      bool steps(int index) => switch (_rangeAt(inner, index)) {
        (final from, _) => index == from,
        null => true,
      };
      var count = 0;
      for (var index = start; index < end; index++) {
        if (steps(index)) count++;
      }
      final step = switch (count > 1) {
        true => delta / (count - 1),
        false => 0.0,
      };
      var shift = 0.0;
      final shifts = List<double>.filled(end - start, 0);
      for (var index = start; index < end; index++) {
        final glyph = glyphs[index];
        shifts[index - start] = shift;
        if (!steps(index)) continue;
        if (index < end - 1) glyph.spacing += step;
        shift += step;
      }
      _placeOnLine(glyphs, start, end, line, shifts);
      // What follows in the same chunk goes on a step after the last.
      _moveFollowing(glyphs, end, shift);
    }
  }

  /// The range of [ranges] that holds [index], if any.
  static (int, int)? _rangeAt(List<(int, int)> ranges, int index) {
    for (final range in ranges) {
      if (range.$1 <= index && index < range.$2) return range;
    }
    return null;
  }

  /// Where the characters from [start] to [end] stand on the one line the
  /// text is set on before `x` and paths place its chunks, each chunk going
  /// on from the end of the one before.
  static List<double> _lineOf(List<_Glyph> glyphs, int start, int end) => [
    for (var index = start; index < end; index++)
      glyphs[index].left + glyphs[index].lineShift,
  ];

  /// Moves the characters from [start] to [end] by [shifts] along the line
  /// [line] holds them on, each chunk staying where `x` puts its start.
  void _placeOnLine(
    List<_Glyph> glyphs,
    int start,
    int end,
    List<double> line,
    List<double> shifts,
  ) {
    var chunkLine = 0.0;
    var chunkLeft = 0.0;
    var chunked = false;
    for (var index = start; index < end; index++) {
      final glyph = glyphs[index];
      final at = index - start;
      // Right to left, each character is spread further left.
      final along = switch (glyph.rtl) {
        true => -shifts[at],
        false => shifts[at],
      };
      if (index > start && glyph.startsChunk) {
        chunked = true;
        chunkLine = line[at] + along;
        chunkLeft = glyph.left;
      }
      glyph.left = switch (chunked) {
        true => chunkLeft + line[at] + along - chunkLine,
        false => glyph.left + along,
      };
    }
  }

  /// Moves what follows [end] in the same chunk along by [delta].
  static void _moveFollowing(List<_Glyph> glyphs, int end, double delta) {
    for (var index = end; index < glyphs.length; index++) {
      if (glyphs[index].startsChunk) break;
      glyphs[index].left += delta;
    }
  }

  /// Aligns each text chunk by the `text-anchor` of its first character.
  void _anchor(List<_Glyph> glyphs) {
    var start = 0;
    while (start < glyphs.length) {
      var end = start + 1;
      while (end < glyphs.length && !glyphs[end].startsChunk) {
        end++;
      }
      final style = host.styleOf(glyphs[start].element);
      final rightToLeft = style.keywordOf(Prop.direction) == Kw.rtl;
      // Right to left, the chunk starts at its right.
      final anchor = switch ((style.keywordOf(Prop.textAnchor), rightToLeft)) {
        (Kw.end, true) => Kw.start,
        (Kw.middle, _) => Kw.middle,
        (_, true) => Kw.end,
        (final keyword, false) => keyword,
      };
      var left = double.infinity;
      var right = double.negativeInfinity;
      for (var index = start; index < end; index++) {
        final glyph = glyphs[index];
        left = math.min(left, glyph.left);
        right = math.max(right, glyph.left + glyph.advance);
      }
      final from = glyphs[start].anchor;
      // The chunk's extent, wherever dx and dy moved its characters,
      // starts, is centred on or ends at the first one's place.
      final move = switch (anchor) {
        Kw.middle => from - (left + right) / 2,
        Kw.end => from - right,
        _ => from - left,
      };
      for (var index = start; index < end; index++) {
        glyphs[index].left += move;
      }
      start = end;
    }
  }

  /// How far the alphabetic baseline lies below the baseline
  /// `dominant-baseline` or `alignment-baseline` asks for, in pixels.
  double _baselineShift(ComputedStyle style, ui.Paragraph paragraph) {
    final keyword = _baselineKeyword(style);
    if (keyword.isEmpty) return 0;
    final metrics = paragraph.computeLineMetrics();
    final ascent = switch (metrics.isEmpty) {
      true => style.textFontSize * 0.8,
      false => metrics.first.ascent,
    }.roundToDouble();
    final descent = switch (metrics.isEmpty) {
      true => style.textFontSize * 0.2,
      false => metrics.first.descent,
    }.roundToDouble();
    return _shiftFor(keyword, style, ascent, descent);
  }

  /// How far the alphabetic baseline of text styled [style] whose font has
  /// [ascent] and [descent] lies below the baseline [keyword] names.
  double _shiftFor(
    String keyword,
    ComputedStyle style,
    double ascent,
    double descent,
  ) {
    final xHeight = host.text?.xHeight(style) ?? style.textFontSize * 0.5;
    return switch (keyword) {
      'middle' => xHeight / 2,
      'central' => (ascent - descent) / 2,
      'hanging' => ascent * 0.8,
      'mathematical' => ascent * 0.5,
      'text-before-edge' || 'text-top' || 'before-edge' => ascent,
      'text-after-edge' ||
      'text-bottom' ||
      'after-edge' ||
      'ideographic' => -descent,
      _ => 0.0,
    };
  }

  String _baselineKeyword(ComputedStyle style) {
    for (final prop in [Prop.alignmentBaseline, Prop.dominantBaseline]) {
      final atom = style.rawAtom(prop);
      if (atom < 0) continue;
      final value = _atoms.resolve(atom).trim().toLowerCase();
      if (value.isNotEmpty &&
          value != 'auto' &&
          value != 'baseline' &&
          value != 'alphabetic' &&
          value != 'none') {
        return value;
      }
    }
    return '';
  }

  void _drawRun(
    ui.Canvas canvas,
    _Run run,
    SvgTextStyler styler,
    ui.Rect bounds,
    ui.Paint? solid,
  ) {
    final style = host.styleOf(run.element);
    if (!style.isVisible) return;
    final first = run.glyphs.first;
    if (first.hidden) return;
    final spacing = first.spacing / first.scale;
    final passes = switch (solid) {
      final only? => [only],
      null => _passes(style, bounds),
    };
    final decorated = _decoratingBox(run.element);
    if (passes.isEmpty && decorated == null) return;
    // The glyphs of every pass stand alike: placed by the first paragraph
    // drawn, or, with no glyphs to draw, by one inked in nothing.
    final unit = run.unit;
    (ui.Paragraph, bool) paragraphIn(ui.Paint ink) => switch (unit) {
      null => _inkedParagraph(run, style, styler, spacing, ink),
      _ => (_inRun(unit, run, styler, ink), true),
    };
    final firstInk = switch (passes) {
      [] => ui.Paint()..color = const ui.Color(0x00000000),
      [final paint, ...] => _inkOf(paint),
    };
    var (paragraph, owned) = paragraphIn(firstInk);
    final placed = _placement(run, style, paragraph, spacing);
    final band = switch (decorated) {
      null => null,
      _ => _band(run, style, paragraph, placed),
    };
    if (band != null && decorated != null) {
      _drawDecorations(
        canvas,
        style,
        band,
        decorated,
        SvgTextDecorations.under,
        bounds,
        solid,
      );
    }
    final unhinted = _unhinted(style);
    for (final (index, paint) in passes.indexed) {
      if (index > 0) (paragraph, owned) = paragraphIn(_inkOf(paint));
      // A gradient or pattern is laid over the glyphs in user space: the
      // glyphs are drawn moved to their place, which would move it too.
      final shader = paint.shader;
      if (shader != null) canvas.saveLayer(null, ui.Paint());
      canvas
        ..save()
        ..transform(placed.matrix);
      if (unhinted) canvas.transform(_outlineMatrix);
      canvas
        ..drawParagraph(paragraph, placed.at)
        ..restore();
      if (owned) paragraph.dispose();
      if (shader == null) continue;
      canvas
        ..drawPaint(
          ui.Paint()
            ..shader = shader
            ..color = paint.color
            ..blendMode = ui.BlendMode.srcIn,
        )
        ..restore();
    }
    if (passes.isEmpty && owned) paragraph.dispose();
    if (band == null || decorated == null) return;
    _drawDecorations(
      canvas,
      style,
      band,
      decorated,
      DecorationLine.lineThrough,
      bounds,
      solid,
    );
  }

  /// Whether glyphs are drawn at their exact outlines: Chrome sets text in
  /// `text-rendering: geometricPrecision` unhinted.
  bool _unhinted(ComputedStyle style) {
    final atom = style.rawAtom(Prop.textRendering);
    if (atom < 0) return false;
    final value = _atoms.resolve(atom);
    return _unhintedValues[value] ??=
        value.trim().toLowerCase() == 'geometricprecision';
  }

  /// [_unhinted] by the value of `text-rendering`, so a run's look-up makes
  /// no string.
  static final Map<String, bool> _unhintedValues = {};

  /// The fill and stroke of [style], in the order its `paint-order` gives.
  List<ui.Paint> _passes(ComputedStyle style, ui.Rect bounds) {
    final fill = host.paintFor(
      style,
      Prop.fill,
      style.numberOf(Prop.fillOpacity),
      bounds,
    );
    final strokeWidth = style.pxOf(Prop.strokeWidth);
    final stroke = switch (strokeWidth > 0) {
      true => host.paintFor(
        style,
        Prop.stroke,
        style.numberOf(Prop.strokeOpacity),
        bounds,
      ),
      false => null,
    };
    stroke
      ?..style = ui.PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeJoin = switch (style.keywordOf(Prop.strokeLinejoin)) {
        Kw.roundCap => ui.StrokeJoin.round,
        Kw.bevel => ui.StrokeJoin.bevel,
        _ => ui.StrokeJoin.miter,
      };
    final strokeFirst = _strokeFirst(style);
    return [
      if (strokeFirst) ?stroke,
      ?fill,
      if (!strokeFirst) ?stroke,
    ];
  }

  /// The paint glyphs are drawn with for [paint]: without its gradient or
  /// pattern, which is laid over them in user space.
  static ui.Paint _inkOf(ui.Paint paint) => switch (paint.shader) {
    null => paint,
    _ =>
      ui.Paint()
        ..style = paint.style
        ..strokeWidth = paint.strokeWidth
        ..strokeJoin = paint.strokeJoin,
  };

  /// Where [run] is drawn: the map from its own space to user space, and
  /// where its paragraph stands in its own space, the run's first
  /// character at its origin.
  _Placement _placement(
    _Run run,
    ComputedStyle style,
    ui.Paragraph paragraph,
    double spacing,
  ) {
    final first = run.glyphs.first;
    // The text engine draws the glyphs on the whole pixel nearest its
    // first baseline, which the canvas then rounds again; drawn from
    // there, they stand on the device pixel nearest their own baseline.
    final drawnBaseline = (paragraph.alphabeticBaseline + 0.5).floorToDouble();
    final shift = _baselineShift(style, paragraph);
    // The text engine puts half of the letter spacing before each glyph;
    // SVG puts all of it after.
    final lead = switch (run.unit) {
      null => (style.textLetterSpacing + spacing) / 2,
      // From its unit's paragraph, where the run's first character
      // stands in it: the text engine draws each glyph at the start of
      // its box.
      _ => first.inkLeft,
    };
    if (first.vertical) {
      return _placeVertical(
        first,
        paragraph,
        style,
        lead,
        paragraph.alphabeticBaseline - shift,
      );
    }
    final matrix = SvgAffine.translation(first.left, first.top - first.shift);
    if (first.rotate != 0) matrix.rotate(first.rotate * math.pi / 180);
    if (first.scale != 1) matrix.scale(first.scale, 1);
    return (
      matrix: matrix.storage,
      at: ui.Offset(-lead, shift - drawnBaseline),
      lead: lead,
    );
  }

  /// Where the character [glyph] of vertical text is drawn: turned on its
  /// side with its central baseline on the line, or upright, centred on the
  /// line, the top of its em at its place.
  _Placement _placeVertical(
    _Glyph glyph,
    ui.Paragraph paragraph,
    ComputedStyle style,
    double lead,
    double drop,
  ) {
    final matrix = SvgAffine.translation(glyph.left, glyph.top);
    if (glyph.rotate != 0) _turnDown(matrix, glyph, style);
    final metrics = paragraph.computeLineMetrics();
    final ascent = switch (metrics.isEmpty) {
      true => style.textFontSize * 0.8,
      false => metrics.first.ascent,
    };
    final descent = switch (metrics.isEmpty) {
      true => style.textFontSize * 0.2,
      false => metrics.first.descent,
    };
    if (glyph.upright) {
      // Its font's central baseline sits where that of the line's first
      // font would, the line's alphabetic baselines one, and the top of
      // its ideographic em, 0.88 em above its baseline, at its place, as
      // the vertical origin of CJK fonts has it.
      final across = switch (host.text?.fontExtent(style)) {
        final font? => (ascent - descent - font.ascent + font.descent) / 2,
        null => 0.0,
      };
      return (
        matrix: matrix.storage,
        at: ui.Offset(
          -lead - glyph.width / 2 + across,
          style.textFontSize * 0.88 -
              paragraph.alphabeticBaseline -
              glyph.shift,
        ),
        lead: lead,
      );
    }
    matrix.rotate(math.pi / 2);
    if (glyph.scale != 1) matrix.scale(glyph.scale, 1);
    final central = (ascent - descent) / 2;
    return (
      matrix: matrix.storage,
      at: ui.Offset(-lead, -drop + central - glyph.shift),
      lead: lead,
    );
  }

  /// The element whose paints draw the `text-decoration` lines along the
  /// characters of [element], and every line asked for by it and the
  /// elements around it, inside the `<text>` or out up to the outermost
  /// `<svg>`: as Chrome draws them, all in the paints of the nearest of them
  /// that asks for any; `null` when none does. The lines of an HTML link or
  /// paragraph around an inline `<svg>` stop at it, as at any atomic inline.
  (int, int)? _decoratingBox(int element) {
    var outermost = DocumentArena.noNode;
    for (
      var cursor = element;
      cursor != DocumentArena.noNode;
      cursor = _arena.parentIdx[cursor]
    ) {
      if (_arena.tagAtom[cursor] == _names.svg) outermost = cursor;
    }
    var box = DocumentArena.noNode;
    var lines = 0;
    for (
      var cursor = element;
      cursor != DocumentArena.noNode;
      cursor = _arena.parentIdx[cursor]
    ) {
      final pastSvg =
          outermost != DocumentArena.noNode &&
          cursor == _arena.parentIdx[outermost];
      if (pastSvg) break;
      if (!_arena.isElement(cursor)) continue;
      final own = host.styleOf(cursor).decorationLine;
      if (own == 0) continue;
      if (box == DocumentArena.noNode) box = cursor;
      lines |= own;
    }
    return switch (box) {
      DocumentArena.noNode => null,
      _ => (box, lines),
    };
  }

  /// Where the lines of [run] go: the map from the space of its line to
  /// user space, its extent there, its first character at 0, its baseline
  /// and its font's ascent. Down a vertical line, an upright character's
  /// lines run along the line, as those of characters turned on their side.
  _Band _band(
    _Run run,
    ComputedStyle style,
    ui.Paragraph paragraph,
    _Placement placed,
  ) {
    final first = run.glyphs.first;
    final metrics = paragraph.computeLineMetrics();
    final ascent = switch (host.text?.fontExtent(style)) {
      final font? => font.ascent,
      null => switch (metrics) {
        [] => style.textFontSize * 0.8,
        [final line, ...] => line.ascent,
      },
    };
    if (first.upright) {
      final descent = switch (host.text?.fontExtent(style)) {
        final font? => font.descent,
        null => switch (metrics) {
          [] => style.textFontSize * 0.2,
          [final line, ...] => line.descent,
        },
      };
      return (
        matrix: _lineFrame(first, style),
        left: 0,
        right: first.advance,
        baseline: (ascent - descent) / 2 - first.shift,
        ascent: ascent,
      );
    }
    final origin = placed.at.dx + placed.lead;
    var (left, right) = (origin, origin);
    if (run.unit == null) {
      var width = 0.0;
      for (final glyph in run.glyphs) {
        width += glyph.advance + glyph.spacing;
      }
      right = origin + width / first.scale;
    } else {
      var low = double.infinity;
      var high = double.negativeInfinity;
      for (final glyph in run.glyphs) {
        low = math.min(low, glyph.inkLeft);
        high = math.max(high, glyph.inkLeft + glyph.advance);
      }
      left = origin + low - first.inkLeft;
      right = origin + high - first.inkLeft;
    }
    return (
      // Down a vertical line they run along it, characters turned or not.
      matrix: switch (first.vertical) {
        true => _lineFrame(first, style),
        false => placed.matrix,
      },
      left: left,
      right: right,
      baseline:
          placed.at.dy + (paragraph.alphabeticBaseline + 0.5).floorToDouble(),
      ascent: ascent,
    );
  }

  /// Turns [matrix], at the place of [glyph] down a vertical line, by the
  /// glyph's `rotate`: along a path about its place, otherwise, as Chrome
  /// turns it, about where its em would start across a line, half an em
  /// before the line and 0.88 em down it.
  static void _turnDown(SvgAffine matrix, _Glyph glyph, ComputedStyle style) {
    final angle = glyph.rotate * math.pi / 180;
    if (glyph.path != DocumentArena.noNode) {
      matrix.rotate(angle);
      return;
    }
    final (x, y) = (-style.textFontSize / 2, style.textFontSize * 0.88);
    matrix
      ..translate(x, y)
      ..rotate(angle)
      ..translate(-x, -y);
  }

  /// The space of the vertical line [glyph] stands on, turned so the line
  /// runs across it, from the glyph's place.
  static Float64List _lineFrame(_Glyph glyph, ComputedStyle style) {
    final frame = SvgAffine.translation(glyph.left, glyph.top);
    if (glyph.rotate != 0) _turnDown(frame, glyph, style);
    frame.rotate(math.pi / 2);
    if (glyph.scale != 1) frame.scale(glyph.scale, 1);
    return frame.storage;
  }

  /// Draws the lines of the kinds [kinds] the decorating box [decorated]
  /// draws along [band], filled and stroked with the paints of the box.
  void _drawDecorations(
    ui.Canvas canvas,
    ComputedStyle style,
    _Band band,
    (int, int) decorated,
    int kinds,
    ui.Rect bounds,
    ui.Paint? solid,
  ) {
    final (box, lines) = decorated;
    final path = SvgTextDecorations.outline(
      lines: lines,
      kinds: kinds,
      left: band.left,
      right: band.right,
      baseline: band.baseline,
      fontSize: style.textFontSize,
      ascent: band.ascent,
      matrix: band.matrix,
    );
    if (path == null) return;
    final passes = switch (solid) {
      final only? => [only],
      null => _passes(host.styleOf(box), bounds),
    };
    for (final paint in passes) {
      canvas.drawPath(path, paint);
    }
  }

  bool _strokeFirst(ComputedStyle style) {
    final atom = style.rawAtom(Prop.paintOrder);
    if (atom < 0) return false;
    final words = _atoms.resolve(atom).trim().toLowerCase().split(svgSpaces);
    final stroke = words.indexOf('stroke');
    final fill = words.indexOf('fill');
    if (stroke < 0) return false;
    return fill < 0 || stroke < fill;
  }
}

/// A perspective too slight to move a glyph by any part of a pixel: Skia
/// draws glyphs under perspective from their outlines, which it never
/// hints.
final _outlineMatrix = Float64List.fromList([
  1, 0, 0, 1e-9, //
  0, 1, 0, 0,
  0, 0, 1, 0,
  0, 0, 0, 1,
]);

/// What the layout of a plain `<text>` depends on (see
/// [SvgTextLayout._plainKey]).
final class _PlainKey {
  _PlainKey(
    this.characters,
    this.x,
    this.y,
    this.dx,
    this.dy,
    this.rotate,
    this.textLength,
    this.lengthAdjust, {
    required this.preserves,
    required this.style,
    required this.textStyle,
    required this.viewportWidth,
    required this.viewportHeight,
  });

  final String characters;
  final String? x;
  final String? y;
  final String? dx;
  final String? dy;
  final String? rotate;
  final String? textLength;
  final String? lengthAdjust;
  final bool preserves;
  final ComputedStyle style;
  final int textStyle;
  final double viewportWidth;
  final double viewportHeight;

  /// Whether [other], of the same characters, is laid out alike.
  bool sameAs(_PlainKey other) =>
      textStyle == other.textStyle &&
      preserves == other.preserves &&
      viewportWidth == other.viewportWidth &&
      viewportHeight == other.viewportHeight &&
      x == other.x &&
      y == other.y &&
      dx == other.dx &&
      dy == other.dy &&
      rotate == other.rotate &&
      textLength == other.textLength &&
      lengthAdjust == other.lengthAdjust &&
      style == other.style;
}

/// The layouts of plain texts, by their characters: a look-up hashes the
/// string alone, whose hash it keeps, and compares the rest of the key.
/// Least recently used first out.
final class _PlainLayouts {
  final Map<String, List<_PlainLayout>> _byText = {};

  /// The layouts, least recently used first, each hashed by its identity.
  final LinkedHashSet<_PlainLayout> _byUse = LinkedHashSet();

  List<_Glyph>? find(_PlainKey key) {
    final kept = _byText[key.characters];
    if (kept == null) return null;
    for (final layout in kept) {
      if (!layout.key.sameAs(key)) continue;
      _byUse
        ..remove(layout)
        ..add(layout);
      return layout.glyphs;
    }
    return null;
  }

  void keep(_PlainKey key, List<_Glyph> glyphs, int most) {
    final layout = _PlainLayout(key, glyphs);
    (_byText[key.characters] ??= []).add(layout);
    _byUse.add(layout);
    if (_byUse.length <= most) return;
    final oldest = _byUse.first;
    _byUse.remove(oldest);
    final characters = oldest.key.characters;
    final kept = _byText[characters];
    kept?.remove(oldest);
    if (kept != null && kept.isEmpty) _byText.remove(characters);
  }

  void clear() {
    _byText.clear();
    _byUse.clear();
  }
}

/// A layout [_PlainLayouts] keeps.
final class _PlainLayout {
  _PlainLayout(this.key, this.glyphs);

  final _PlainKey key;
  final List<_Glyph> glyphs;
}
