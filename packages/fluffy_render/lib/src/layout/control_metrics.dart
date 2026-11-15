import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/date_fields.dart';
import 'package:fluffy_render/src/layout/replaced.dart';
import 'package:fluffy_render/src/text/font_char_widths.dart';
import 'package:fluffy_render/src/text/inline_metrics.dart';

/// The kinds of control that show a line of text centred in their box.
enum ControlKind { select, field, button }

/// Form controls sized as Chrome sizes them with their native look: text in
/// them measured by the font's rounded ascent and descent, as lines are.
final class ControlMetrics {
  ControlMetrics(this._metrics, this._chars);

  final InlineMetrics Function() _metrics;

  /// The average and widest character of a style's font, in pixels.
  final CharWidths Function(ComputedStyle style) _chars;

  /// What a text area adds to its width for the scrollbar its text may
  /// need, a classic one's thickness.
  static const double scrollbarThickness = 15;

  /// How many characters a text field shows when its `size` is not given or
  /// is no use.
  static const int defaultSize = 20;

  /// How many columns and rows a text area shows when they are not given or
  /// are no use.
  static const int defaultCols = 20;
  static const int defaultRows = 2;

  /// The positive whole number [value] begins with after white space and a
  /// sign, as `size`, `cols` and `rows` are read, or `null`.
  static int? positive(String? value) {
    if (value == null) return null;
    final match = RegExp(r'^[ \t\n\f\r]*\+?(\d+)').firstMatch(value);
    if (match == null) return null;
    final number = int.tryParse(match.group(1) ?? '');
    if (number == null || number <= 0) return null;
    return number;
  }

  /// The content width of a text field that shows [size] characters. A
  /// browser takes the font's average character, whole pixels when it is
  /// past a half and else as it is, times [size], and adds the room for
  /// the widest one beyond one average; the sum goes up to a whole pixel.
  /// The pixels are the screen's, where Chrome measures the font.
  double fieldWidth(ComputedStyle style, int size) {
    final scale = _metrics().units.scale;
    final (:average, :widest) = _chars(style);
    final each = _each(average * scale, widest);
    final room = switch (widest > 0) {
      true => (widest * scale + 0.5).floorToDouble() - each,
      false => 0.0,
    };
    return (size * each + room - _noise).ceilToDouble() / scale;
  }

  /// The content size of a text area of [cols] columns and [rows] rows: the
  /// average character wide, and with the room a scrollbar takes unless it
  /// is hidden vertically, [rows] lines of its line height tall.
  ({double width, double height}) areaSize(
    ComputedStyle style,
    int cols,
    int rows,
  ) {
    final scale = _metrics().units.scale;
    final (:average, :widest) = _chars(style);
    final scrolls = style.overflowY != Kw.hidden;
    final width =
        (cols * _each(average * scale, widest) - _noise).ceilToDouble() / scale;
    final line = _metrics().lineHeight(style);
    final bar = switch (style.overflowX == Kw.scroll) {
      true => scrollbarThickness,
      false => 0.0,
    };
    return (
      width:
          width +
          switch (scrolls) {
            true => scrollbarThickness,
            false => 0.0,
          },
      height: rows * line + bar,
    );
  }

  /// The width one character counts for, in the screen's pixels: the
  /// average rounded to a whole pixel when that is more, else as it is,
  /// and as it is for a font that has no widest (its widths are not
  /// trusted).
  static double _each(double average, double widest) => switch (widest > 0) {
    true => math.max(average, (average + 0.5).floorToDouble()),
    false => average,
  };

  /// Slack for a sum that lies on a whole pixel but for rounding in Dart.
  static const double _noise = LayoutUnit.sumNoise;

  /// What a drop-down select adds to its widest option across: 4px before
  /// the text and 16 after it for the arrow.
  static const double selectArrowRoom = 20;

  /// The room before the text of a drop-down select.
  static const double selectTextStart = 4;

  /// How far in from a list box's content edge its options' text starts:
  /// the 2px padding Chrome gives an option.
  static const double listBoxTextStart = 2;

  /// What it adds to its text's content area, a pixel above and below.
  static const double _selectTextInset = 2;

  /// The content box of a drop-down select whose widest option is
  /// [widestOption] across: that width rounded up to a whole pixel, and the
  /// content area of its font, whatever its line height.
  ReplacedBox select(double widestOption, ComputedStyle style) {
    final metrics = _metrics();
    final font = metrics.font(style);
    // Drawn by the page with `appearance: none`, it is its text alone: no
    // room for an arrow, on the line height the page gives it, or with a
    // normal one its font's ascent and descent without the line gap.
    if (style.keywordOf(Prop.appearance) == Kw.none) {
      final normal = switch (style.kindOf(Prop.lineHeight)) {
        ValueKind.number || ValueKind.length => false,
        _ => true,
      };
      return (
        width: metrics.units.ceilWhole(widestOption),
        height: switch (normal) {
          true => font.ascent + font.descent,
          false => metrics.lineHeight(style),
        },
        ratio: false,
      );
    }
    return (
      width: metrics.units.ceilWhole(widestOption) + selectArrowRoom,
      height: font.ascent + font.descent + _selectTextInset,
      ratio: false,
    );
  }

  /// How wide the picker icon of a select with `appearance: base-select`
  /// is, in ems: Chrome's ::picker-icon, 10.55px at 16px.
  static const double pickerIconEms = 0.6592;

  /// Whether [style] gives a select `appearance: base-select`, which lays
  /// it out as Chrome's customizable select.
  static bool isBaseSelect(ComputedStyle style) =>
      style.keywordOf(Prop.appearance) == Kw.baseSelect;

  /// The gap a select with `appearance: base-select` in [style] leaves
  /// between its label and its picker icon.
  static double baseSelectGap(ComputedStyle style) =>
      style.lengthOf(Prop.columnGap, 0);

  /// The content box of a drop-down select with `appearance: base-select`
  /// whose selected option's label is [label] across: the label, the gap
  /// and the picker icon along its line, and its line height across, as
  /// Chrome lays out its customizable select; its user-agent minimum sizes
  /// lift a smaller one.
  ReplacedBox baseSelect(double label, ComputedStyle style) => (
    width: label + baseSelectGap(style) + pickerIconEms * style.fontSize,
    height: _metrics().lineHeight(style),
    ratio: false,
  );

  /// The label a drop-down select [node] shows: its selected option's, else
  /// its first option's, else nothing.
  static String selectedLabel(DocumentArena arena, int node) {
    String? first;
    for (final option in arena.descendants(node)) {
      if (arena.tagAtom[option] != Atoms.option) continue;
      final label = arena.textContent(option).trim();
      first ??= label;
      if (arena.controls.isSelected(option)) return label;
    }
    return first ?? '';
  }

  /// The content box of a select shown as a list box of [rows] rows whose
  /// widest option is [widestOption] across: [listBoxRow] tall each, and
  /// 2px beside the text.
  ReplacedBox listBox(double widestOption, int rows, ComputedStyle style) => (
    width: widestOption + _listBoxTextInset,
    height: rows * listBoxRow(style),
    ratio: false,
  );

  static const double _listBoxTextInset = 4;

  /// How tall a row of a list box in [style] is: an option, its font's
  /// normal line height or 1.2em, whichever is more, and the pixel of
  /// padding below it, as Chrome's default sheet sizes one.
  double listBoxRow(ComputedStyle style) =>
      math.max(_normal(_metrics().font(style)), 1.2 * style.fontSize) +
      _optionPaddingBottom;

  static const double _optionPaddingBottom = 1;

  /// How far below the top of a color input's content box, [contentHeight]
  /// tall, its swatch ends, which it stands on: Chrome centres in it the
  /// swatch's wrapper, its height with 4px of padding above and below and
  /// at least those 8px, and the swatch fills the wrapper's content, at
  /// least its 2px of border tall.
  static double colorSwatchBottom(double contentHeight) {
    final wrapper = math.max(contentHeight, 2 * _swatchInset);
    return (contentHeight - wrapper) / 2 +
        _swatchInset +
        math.max(wrapper - 2 * _swatchInset, _swatchBorders);
  }

  static const double _swatchInset = 4;
  static const double _swatchBorders = 2;

  /// Where an option's text stands below the top of its row: its font's
  /// ascent, its padding all below it.
  double listBoxBaseline(ComputedStyle style) => _metrics().font(style).ascent;

  /// The content height of a one-line text field: its line height when
  /// that is more than the font size, else the font's own, as Chrome sizes
  /// its editor (a 15px line in 14px text keeps 15, a 14px one takes the
  /// font's 16). A field whose height is a percentage sets its editor on
  /// the font's own line height, so one that falls back to auto, as in a
  /// block without a height, is that tall; a fixed height keeps the line
  /// height.
  double fieldHeight(ComputedStyle style) {
    final metrics = _metrics();
    final line = metrics.lineHeight(style);
    final given =
        style.kindOf(Prop.height) == ValueKind.length &&
        style.percentOf(Prop.height) != 0;
    return switch (line > style.fontSize && !given) {
      true => line,
      false => _normal(metrics.font(style)),
    };
  }

  /// The content height of an input button: the font's own line height
  /// with its native look, which ignores `line-height`, else its line
  /// height.
  double buttonHeight(ComputedStyle style) {
    final metrics = _metrics();
    return switch (isNativeButton(style)) {
      true => _normal(metrics.font(style)),
      false => metrics.lineHeight(style),
    };
  }

  /// The content box of a file input whose font draws a zero [zeroWidth]
  /// across: 34 zeros wide, rounded up to a whole pixel (the label beside
  /// its button is narrower), and as tall as that button, the font's own
  /// line height in a 1px padding and a 2px border above and below, as
  /// Chrome sizes it.
  ReplacedBox fileSize(ComputedStyle style, double zeroWidth) => (
    width: (fileChars * zeroWidth - _noise).ceilToDouble(),
    height: _normal(_metrics().font(style)) + _fileButtonExtra,
    ratio: false,
  );

  /// The content box of a date or time input showing [fields], their
  /// texts [measure]d in its font, as Chrome sizes its editor: each field
  /// as wide as its widest text with a pixel either side, the literal text
  /// between them, and the picker icon after them; as tall as its line
  /// with a pixel above and below, or as the icon where that is taller.
  ReplacedBox dateSize(
    ComputedStyle style,
    DateFields fields,
    double Function(String text) measure,
  ) {
    var width = 0.0;
    for (final part in fields.parts) {
      var widest = 0.0;
      for (final text in part.texts) {
        // A space at the end of a text is measured, not hung.
        widest = math.max(widest, measure(text.replaceAll(' ', '\u00A0')));
      }
      width += widest;
      if (part.field) width += _dateFieldPadding;
    }
    final size = style.fontSize;
    final (iconWidth, iconHeight) = switch (fields.picker) {
      DatePicker.calendar => (2.18 * size + 5, size + 4),
      DatePicker.clock => (1.034 * size + 15, 1.05 * size + 6),
    };
    final line = _metrics().lineHeight(style) + _dateFieldPadding;
    return (
      width: width + iconWidth,
      height: math.max(line, iconHeight),
      ratio: false,
    );
  }

  /// A pixel either side of each field of a date or time input, across,
  /// and above and below its line.
  static const double _dateFieldPadding = 2;

  /// How many zeros a file input is wide.
  static const int fileChars = 34;

  /// What a file input's button adds to its line: 1px of padding and a 2px
  /// border above and below.
  static const double _fileButtonExtra = 6;

  /// Whether an input button keeps its native look: the border the
  /// user-agent sheet gives it, which a page restyling it replaces.
  static bool isNativeButton(ComputedStyle style) =>
      style.keywordOf(Prop.borderTopStyle) == Kw.outset &&
      style.pxOf(Prop.borderTopWidth) == 2;

  /// The line the text of a control of [kind] stands on: its height and
  /// its baseline below its top. A select's text is its font's content
  /// area; a button with its native look stands on the font's own line
  /// height.
  ({double height, double baseline}) textLine(
    ControlKind kind,
    ComputedStyle style,
  ) {
    final metrics = _metrics();
    final font = metrics.font(style);
    final native = kind == ControlKind.button && isNativeButton(style);
    if (kind == ControlKind.select && !isBaseSelect(style)) {
      return (height: font.ascent + font.descent, baseline: font.ascent);
    }
    if (native) {
      return (
        height: _normal(font),
        baseline: font.ascent + metrics.units.splitAbove(font.lineGap),
      );
    }
    final box = metrics.box(style);
    return (height: metrics.lineHeight(style), baseline: box.ascent);
  }

  static double _normal(RoundedFont font) =>
      font.ascent + font.descent + font.lineGap;
}
