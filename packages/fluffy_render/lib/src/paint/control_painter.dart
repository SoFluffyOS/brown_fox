import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/layout.dart';
import 'package:fluffy_render/src/paint/control_palette.dart';
import 'package:fluffy_render/src/paint/field_geometry.dart';
import 'package:fluffy_render/src/paint/gauge_value.dart';

/// Paints the inside of form controls: text fields, buttons, checkboxes,
/// radios, selects, ranges and textareas.
final class ControlPainter {
  ControlPainter(this.engine);

  final LayoutEngine engine;

  static const int _controlKeyBase = 0x20000000;
  static const int _markerKeyBase = 0x40000000;

  final Map<int, (String, int, double)> _signatures = {};
  late final FieldGeometry _fields = FieldGeometry.of(engine);

  /// The highlight behind selected text while the user agent's colours are
  /// dark, deep enough for light text to read on it.
  static const int darkSelectionColor = 0xFF3A5A8C;

  /// The highlight behind text selected on the page, and the color its
  /// text takes, as Chrome draws a selection the page does not style.
  static const int pageSelectionColor = 0xFF3367D1;
  static const int selectedTextColor = 0xFFFFFFFF;

  /// The page's selection highlight for the colours [engine]'s page is
  /// shown in.
  static int pageSelectionColorOf(LayoutEngine engine) =>
      switch (engine.styles.isDark) {
        true => darkSelectionColor,
        false => pageSelectionColor,
      };

  final ui.Paint _paint = ui.Paint();
  final ui.Paint _stroke = ui.Paint()..style = ui.PaintingStyle.stroke;

  /// Whether [node] is a control this painter draws the inside of.
  bool paints(int node) => switch (engine.arena.tagAtom[node]) {
    Atoms.input || Atoms.select || Atoms.textarea => true,
    final tag => tag == _progressAtom || tag == _meterAtom,
  };

  late final int _progressAtom = engine.arena.atoms.intern('progress');
  late final int _meterAtom = engine.arena.atoms.intern('meter');

  /// Paints [node] with its border box at `(x, y)`, [w] by [h].
  void paint(
    ui.Canvas canvas,
    int node,
    double x,
    double y,
    double w,
    double h,
  ) {
    final arena = engine.arena;
    final style = engine.style(node);
    final metrics = BoxMetrics(style, w, engine.units);
    final left = x + metrics.contentLeft;
    final top = y + metrics.contentTop;
    final width = w - metrics.extraWidth;
    final height = h - metrics.extraHeight;
    // Text stands on the baseline layout gave the control, on a whole pixel
    // as lines of text are drawn.
    final baseline = engine.store.baseline[node];
    final baselineY = switch (baseline.isNaN) {
      true => null,
      false => (y + baseline).roundToDouble(),
    };
    switch (arena.tagAtom[node]) {
      case final tag when tag == _progressAtom || tag == _meterAtom:
        _gauge(canvas, node, style, left, top, width, height);
      case Atoms.input when _fields.isTextField(node):
        _field(canvas, node, style, x, y, w, h);
      case Atoms.input:
        _input(canvas, node, style, left, top, width, height, baselineY);
      case Atoms.select:
        _select(canvas, node, style, left, top, width, height, baselineY);
      case Atoms.textarea:
        _field(canvas, node, style, x, y, w, h);
        if (style.keywordOf(Prop.resize) != Kw.none) {
          _resizer(
            canvas,
            style,
            x + w - metrics.borderRight,
            y + h - metrics.borderBottom,
          );
        }
    }
  }

  void _input(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    double left,
    double top,
    double width,
    double height,
    double? baselineY,
  ) {
    final arena = engine.arena;
    final type = (arena.attribute(node, Atoms.typeAttr) ?? 'text')
        .toLowerCase();
    switch (type) {
      case 'hidden':
        return;
      case 'checkbox' || 'radio'
          when style.keywordOf(Prop.appearance) == Kw.none:
        return;
      case 'checkbox':
        _checkbox(canvas, node, style, left, top, width, height);
      case 'radio':
        _radio(canvas, node, style, left, top, width, height);
      case 'range':
        _range(canvas, node, style, left, top, width, height);
      case 'submit' || 'button' || 'reset':
        final label =
            arena.attribute(node, Atoms.valueAttr) ??
            switch (type) {
              'submit' => 'Submit',
              'reset' => 'Reset',
              _ => '',
            };
        _text(
          canvas,
          node,
          style,
          TextTransform.apply(label, style.textTransform),
          left,
          top,
          width,
          ui.TextAlign.center,
          centerVertically: height,
          baselineY: baselineY,
        );
      default:
        _text(
          canvas,
          node,
          style,
          TextTransform.apply(arena.controls.value(node), style.textTransform),
          left,
          top,
          width,
          ui.TextAlign.left,
          centerVertically: height,
          baselineY: baselineY,
        );
    }
  }

  /// The corners Chrome's theme gives a button it draws.
  static const double nativeButtonRadius = 3;

  /// Whether [node] is a button whose face and border the user agent gave
  /// it, which Chrome's theme draws as a rounded thin line. A page whose
  /// rules set its background, its border or its corners, to whatever
  /// value, even the sheet's own, has it drawn by its CSS instead, as
  /// Chrome tells a styled control apart.
  bool drawsNativeButton(int node, ComputedStyle style) {
    if (decoratedByAuthor(style)) return false;
    if (style.keywordOf(Prop.appearance) == Kw.none) return false;
    final arena = engine.arena;
    final button = switch (arena.tagAtom[node]) {
      Atoms.button => true,
      Atoms.input => switch ((arena.attribute(node, Atoms.typeAttr) ?? '')
          .toLowerCase()) {
        'submit' || 'button' || 'reset' => true,
        _ => false,
      },
      _ => false,
    };
    if (!button) return false;
    if (!_nativeButtonFaces.contains(style.backgroundColor)) return false;
    final color = style.numberOf(Prop.borderTopColor).toInt();
    if (!_nativeButtonBorders.contains(color)) return false;
    for (final (widthProp, colorProp, styleProp) in _sides) {
      final same =
          style.pxOf(widthProp) == 2 &&
          style.numberOf(colorProp).toInt() == color &&
          style.keywordOf(styleProp) == Kw.outset;
      if (!same) return false;
    }
    return true;
  }

  /// The colours the user-agent border of [node], a button that Chrome's
  /// theme does not draw, is drawn in instead of the sheet's own: the sheet
  /// gives buttons the grey the theme draws its line in, while Chrome's
  /// sheet border is ButtonBorder, black, or white in a dark scheme, which
  /// a styled button's outset border is shaded from. `null` for another box
  /// or a border the page set.
  Map<int, int>? sheetButtonBorder(int node, ComputedStyle style) {
    if (!_isButton(node)) return null;
    final bits = style.numberOf(Prop.authorDecoration).toInt();
    if (bits & AuthorDecoration.border != 0) return null;
    return _buttonBorders;
  }

  /// The sheet's button border greys, each with ButtonBorder in its scheme.
  static const Map<int, int> _buttonBorders = {
    0xFF767676: 0xFF000000,
    0xFF6B6B6B: 0xFFFFFFFF,
  };

  /// Whether [node] is a <button> or an input drawn as one.
  bool _isButton(int node) {
    final arena = engine.arena;
    return switch (arena.tagAtom[node]) {
      Atoms.button => true,
      Atoms.input => switch ((arena.attribute(node, Atoms.typeAttr) ?? '')
          .toLowerCase()) {
        'submit' || 'button' || 'reset' => true,
        _ => false,
      },
      _ => false,
    };
  }

  /// Whether a rule of the page, its inline style or a presentational
  /// hint set the background, a border or a corner of [style].
  static bool decoratedByAuthor(ComputedStyle style) =>
      style.numberOf(Prop.authorDecoration) != 0;

  /// Whether [node] is an input of a kind other than a text field or a
  /// button, as a date, whose field and 2px inset border the user agent
  /// gave it, which Chrome's theme draws as a thin line; one the page
  /// decorated, or gave a shadow ([decorated]), is drawn by its CSS.
  bool drawsNativeInputLine(
    int node,
    ComputedStyle style, {
    required bool decorated,
  }) {
    if (decorated) return false;
    if (style.keywordOf(Prop.appearance) == Kw.none) return false;
    if (engine.arena.tagAtom[node] != Atoms.input) return false;
    if (_fields.isTextField(node)) return false;
    if (!_nativeBackgrounds.contains(style.backgroundColor)) return false;
    final color = style.numberOf(Prop.borderTopColor).toInt();
    if (!_nativeBorders.contains(color)) return false;
    for (final (widthProp, colorProp, styleProp) in _sides) {
      final same =
          style.pxOf(widthProp) == 2 &&
          style.numberOf(colorProp).toInt() == color &&
          style.keywordOf(styleProp) == Kw.inset;
      if (!same) return false;
    }
    return true;
  }

  static const _sides = [
    (Prop.borderTopWidth, Prop.borderTopColor, Prop.borderTopStyle),
    (Prop.borderRightWidth, Prop.borderRightColor, Prop.borderRightStyle),
    (Prop.borderBottomWidth, Prop.borderBottomColor, Prop.borderBottomStyle),
    (Prop.borderLeftWidth, Prop.borderLeftColor, Prop.borderLeftStyle),
  ];

  /// The faces and borders of the user-agent sheet's buttons, light and
  /// dark, enabled and disabled.
  static const Set<int> _nativeButtonFaces = {
    0xFFEFEFEF,
    0xFF6B6B6B,
    0x4DEFEFEF,
    0x4D6B6B6B,
  };
  static const Set<int> _nativeButtonBorders = {
    0xFF767676,
    0xFF6B6B6B,
    0x4D767676,
    0x4D6B6B6B,
  };

  /// Whether [node] is a text field, text area or select whose border and
  /// field the user agent gave it, which Chrome's theme draws itself. A
  /// text field or text area the page decorated, or gave a shadow
  /// ([decorated]), is drawn by its CSS, as Chrome draws a styled control.
  bool drawsNativeField(
    int node,
    ComputedStyle style, {
    bool decorated = false,
  }) {
    if (style.keywordOf(Prop.appearance) == Kw.none) return false;
    final tag = engine.arena.tagAtom[node];
    final field = switch (tag) {
      Atoms.textarea => true,
      Atoms.input => _fields.isTextField(node),
      Atoms.select => true,
      _ => false,
    };
    if (!field) return false;
    if (decorated && tag != Atoms.select) return false;
    final backgrounds = switch (tag) {
      Atoms.select => _nativeSelectBackgrounds,
      _ => _nativeBackgrounds,
    };
    if (!backgrounds.contains(style.backgroundColor)) return false;
    final width = style.pxOf(Prop.borderTopWidth);
    final color = style.numberOf(Prop.borderTopColor).toInt();
    final lineStyle = style.keywordOf(Prop.borderTopStyle);
    final native =
        (width == 1 || width == 2) &&
        _nativeBorders.contains(color) &&
        (lineStyle == Kw.inset || lineStyle == Kw.solid);
    if (!native) return false;
    for (final (widthProp, colorProp, styleProp) in _sides.skip(1)) {
      final same =
          style.pxOf(widthProp) == width &&
          style.numberOf(colorProp).toInt() == color &&
          style.keywordOf(styleProp) == lineStyle;
      if (!same) return false;
    }
    return true;
  }

  /// The borders and fields of the user-agent sheet's text fields, light,
  /// dark and disabled.
  static const Set<int> _nativeBorders = {
    0xFF767676,
    0xFF858585,
    0x4D767676,
  };

  /// The user-agent sheet's select background, the colour of a button,
  /// over which Chrome's theme draws a field.
  static const Set<int> _nativeSelectBackgrounds = {0xFFEFEFEF, 0xFF6B6B6B};
  static const Set<int> _nativeBackgrounds = {
    0xFFFFFFFF,
    0xFF3B3B3B,
    0x4DEFEFEF,
    0x4D3B3B3B,
  };

  /// Draws the field and border of a text field or text area as Chrome's
  /// theme does over its border box [box]: a 1px border with 2px corners,
  /// in the scheme's colours, and a disabled field in the theme's own.
  void paintNativeField(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    ui.Rect box,
  ) {
    final palette = _palette(node, style);
    final disabled = engine.arena.hasAttribute(node, Atoms.disabled);
    final select = engine.arena.tagAtom[node] == Atoms.select;
    final shape = ui.RRect.fromRectAndRadius(
      _snapped(box),
      const ui.Radius.circular(2),
    );
    // A select is a field whatever the sheet's button colour says, and a
    // disabled one a disabled field, which its opacity fades.
    _paint.color = ui.Color(switch (select || disabled) {
      true => palette.background,
      false => style.backgroundColor,
    });
    // Chrome's theme draws the field and its line without antialiasing,
    // a corner a step of whole pixels.
    _paint.isAntiAlias = false;
    canvas.drawRRect(shape, _paint);
    _paint.isAntiAlias = true;
    _stroke
      ..color = ui.Color(switch (select && !disabled) {
        true => style.numberOf(Prop.borderTopColor).toInt(),
        false => palette.border,
      })
      ..strokeWidth = 1
      ..isAntiAlias = false;
    canvas.drawRRect(shape.deflate(0.5), _stroke);
    _stroke.isAntiAlias = true;
  }

  /// Draws the resizer Chrome puts in the corner whose inner edges meet
  /// at ([right], [bottom]): two diagonal strokes a CSS pixel wide, dark
  /// over a light copy a pixel to the right, so they show on any field.
  void _resizer(
    ui.Canvas canvas,
    ComputedStyle style,
    double right,
    double bottom,
  ) {
    final scale = engine.deviceScale;
    final width = scale.ceilToDouble() / scale;
    double snap(double value) => (value * scale).roundToDouble() / scale;
    final corner = ui.Offset(snap(right), snap(bottom));
    void strokes(double shift) {
      final path = ui.Path()
        ..moveTo(corner.dx - 2.5 + shift, corner.dy - 8.5)
        ..lineTo(corner.dx - 9 + shift, corner.dy - 2)
        ..moveTo(corner.dx - 2.5 + shift, corner.dy - 4.5)
        ..lineTo(corner.dx - 5 + shift, corner.dy - 2);
      canvas.drawPath(path, _stroke);
    }

    // Chrome draws them without antialiasing, a pixel to each step.
    _stroke
      ..strokeWidth = width
      ..isAntiAlias = false
      ..color = const ui.Color(0x99FFFFFF);
    strokes(1);
    _stroke.color = const ui.Color(0x99000000);
    strokes(0);
    _stroke.isAntiAlias = true;
  }

  /// The palette [node] in [style] is drawn in, pressed while the mouse
  /// holds it.
  ControlPalette _palette(int node, ComputedStyle style) => ControlPalette.of(
    style,
    dark: engine.styles.colorSchemes.styleIsDark(style),
    disabled: engine.arena.hasAttribute(node, Atoms.disabled),
    pressed: engine.arena.stateFlags[node] & StateFlags.active != 0,
  );

  /// The square Chrome draws a checkbox or radio button in: the largest
  /// that fits its content box, centred.
  static ui.Rect _square(double left, double top, double width, double height) {
    final size = math.min(width, height);
    return ui.Rect.fromLTWH(
      left + (width - size) / 2,
      top + (height - size) / 2,
      size,
      size,
    );
  }

  /// Draws the field and the border both kinds share, as Chrome's theme
  /// does, with corners of [radius]: the field a pixel in, so its edge
  /// does not show past the border's antialiasing, and the border a
  /// pixel's stroke within the square, unless [bordered] is false.
  void _checkCommon(
    ui.Canvas canvas,
    ui.Rect square,
    double radius,
    ControlPalette palette, {
    required bool bordered,
  }) {
    _paint.color = ui.Color(palette.background);
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        square.deflate(1),
        ui.Radius.circular(radius),
      ),
      _paint,
    );
    if (!bordered) return;
    _stroke
      ..color = ui.Color(palette.border)
      ..strokeWidth = 1;
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        square.deflate(0.5),
        ui.Radius.circular(radius),
      ),
      _stroke,
    );
  }

  void _checkbox(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    double left,
    double top,
    double width,
    double height,
  ) {
    final controls = engine.arena.controls;
    final checked = controls.isChecked(node);
    final mixed = controls.isIndeterminate(node);
    final palette = _palette(node, style);
    final square = _square(left, top, width, height);
    if (square.isEmpty) return;
    const radius = 2.0;
    _checkCommon(canvas, square, radius, palette, bordered: !checked);
    if (!checked && !mixed) return;
    _paint.color = ui.Color(palette.accent);
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(square, const ui.Radius.circular(radius)),
      _paint,
    );
    final size = square.width;
    if (mixed) {
      final dash = ui.Rect.fromCenter(
        center: square.center,
        width: size * 0.6,
        height: size * 0.16,
      );
      _paint.color = ui.Color(palette.mark);
      canvas.drawRRect(
        ui.RRect.fromRectAndRadius(dash, ui.Radius.circular(size * 0.04)),
        _paint,
      );
      return;
    }
    final path = ui.Path()
      ..moveTo(square.left + size * 0.2, square.center.dy)
      ..relativeLineTo(size * 0.2, size * 0.2)
      ..lineTo(square.right - size * 0.2, square.top + size * 0.2);
    _stroke
      ..color = ui.Color(palette.mark)
      ..strokeWidth = size * 0.16;
    canvas.drawPath(path, _stroke);
  }

  void _radio(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    double left,
    double top,
    double width,
    double height,
  ) {
    final checked = engine.arena.controls.isChecked(node);
    final palette = _palette(node, style);
    final square = _square(left, top, width, height);
    if (square.isEmpty) return;
    final radius = square.width / 2;
    _checkCommon(canvas, square, radius, palette, bordered: true);
    if (!checked) return;
    _stroke
      ..color = ui.Color(palette.accent)
      ..strokeWidth = 1;
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        square.deflate(0.5),
        ui.Radius.circular(radius),
      ),
      _stroke,
    );
    _paint.color = ui.Color(palette.accent);
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        square.deflate(square.width * 0.2),
        ui.Radius.circular(radius),
      ),
      _paint,
    );
  }

  /// The rectangle [rect] on whole pixels of the screen, as Chrome's
  /// theme draws a control's parts.
  ui.Rect _snapped(ui.Rect rect) {
    final scale = engine.deviceScale;
    double snap(double value) => (value * scale).roundToDouble() / scale;
    return ui.Rect.fromLTRB(
      snap(rect.left),
      snap(rect.top),
      snap(rect.right),
      snap(rect.bottom),
    );
  }

  /// Draws a progress bar or a meter as Chrome's theme does: an 8px
  /// groove across the box, a progress bar's filled with the accent up to
  /// its value under a translucent edge, a meter's bordered and filled
  /// inside the border in green, yellow or red by how good its value is.
  void _gauge(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    double left,
    double top,
    double width,
    double height,
  ) {
    if (style.keywordOf(Prop.appearance) == Kw.none) return;
    final box = _snapped(ui.Rect.fromLTWH(left, top, width, height));
    final palette = _palette(node, style);
    final middle = box.center.dy;
    final groove = ui.RRect.fromRectAndRadius(
      ui.Rect.fromLTRB(box.left, middle - 4, box.right, middle + 4),
      const ui.Radius.circular(4),
    );
    final meter = engine.arena.tagAtom[node] == _meterAtom;
    final gauge = switch (meter) {
      true => MeterGauge.of(engine.arena, node),
      false => ProgressGauge.of(engine.arena, node),
    };
    _paint.color = ui.Color(palette.track);
    canvas.drawRRect(groove, _paint);
    if (meter) {
      _stroke
        ..color = ui.Color(palette.meterEdge)
        ..strokeWidth = 1;
      canvas.drawRRect(groove.deflate(0.5), _stroke);
    }
    final fill = switch (meter) {
      true => groove.deflate(1),
      false => groove,
    };
    final reach = fill.left + fill.width * gauge.fraction;
    _paint.color = ui.Color(switch (gauge.region) {
      GaugeRegion.optimum => palette.meterGood,
      GaugeRegion.suboptimum => palette.meterFair,
      GaugeRegion.evenLessGood => palette.meterPoor,
      GaugeRegion.progress => palette.trackAccent,
    });
    canvas
      ..save()
      ..clipRect(ui.Rect.fromLTRB(fill.left, fill.top, reach, fill.bottom))
      ..drawRRect(fill, _paint)
      ..restore();
    if (meter) return;
    _stroke
      ..color = ui.Color(palette.trackEdge)
      ..strokeWidth = 1;
    canvas.drawRRect(groove.deflate(0.5), _stroke);
  }

  /// Draws a range as Chrome's theme does: an 8px groove a pixel in from
  /// the sides, filled with the accent up to the thumb, its edge over both,
  /// and a 16px thumb on whole pixels.
  void _range(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    double left,
    double top,
    double width,
    double height,
  ) {
    if (style.keywordOf(Prop.appearance) == Kw.none) return;
    final palette = _palette(node, style);
    final box = _snapped(ui.Rect.fromLTWH(left, top, width, height));
    final middle = box.center.dy;
    final track = ui.RRect.fromRectAndRadius(
      ui.Rect.fromLTRB(box.left + 1, middle - 4, box.right - 1, middle + 4),
      const ui.Radius.circular(4),
    );
    const thumbSize = 16.0;
    final thumbLeft =
        box.left +
        ((box.width - thumbSize) * rangeFraction(node)).roundToDouble();
    final thumbCenter = ui.Offset(thumbLeft + thumbSize / 2, middle);
    _paint.color = ui.Color(palette.track);
    canvas.drawRRect(track, _paint);
    _paint.color = ui.Color(palette.trackAccent);
    canvas
      ..save()
      ..clipRect(
        ui.Rect.fromLTRB(box.left, track.top, thumbCenter.dx, track.bottom),
      )
      ..drawRRect(track, _paint)
      ..restore();
    _stroke
      ..color = ui.Color(palette.trackEdge)
      ..strokeWidth = 1;
    canvas.drawRRect(track.deflate(0.5), _stroke);
    canvas.drawCircle(thumbCenter, thumbSize / 2 - 0.5, _paint);
  }

  /// How far along from its minimum to its maximum the value of the range
  /// [node] stands, its middle when it has none that reads.
  double rangeFraction(int node) {
    final arena = engine.arena;
    double read(int atom, double fallback) =>
        double.tryParse(arena.attribute(node, atom) ?? '') ?? fallback;
    final min = read(arena.atoms.intern('min'), 0);
    final max = math.max(min, read(arena.atoms.intern('max'), 100));
    if (max == min) return 0;
    final value =
        double.tryParse(arena.controls.value(node)) ?? min + (max - min) / 2;
    return (value.clamp(min, max) - min) / (max - min);
  }

  void _select(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    double left,
    double top,
    double width,
    double height,
    double? baselineY,
  ) {
    if (engine.replaced.listBoxRows(engine.arena, node) != null) {
      _listBox(canvas, node, style, left, top, width, height);
      return;
    }
    final label = ControlMetrics.selectedLabel(engine.arena, node);
    // A select the page draws itself with `appearance: none` shows its text
    // from its content edge and no arrow; one with `base-select` its text
    // from its content edge and the picker icon at its end.
    final appearance = style.keywordOf(Prop.appearance);
    final plain = appearance == Kw.none || appearance == Kw.baseSelect;
    final icon = switch (appearance) {
      Kw.baseSelect => ControlMetrics.pickerIconEms * style.fontSize,
      _ => 0.0,
    };
    _text(
      canvas,
      node,
      style,
      label,
      switch (plain) {
        true => left,
        false => left + ControlMetrics.selectTextStart,
      },
      top,
      switch (appearance) {
        Kw.baseSelect => width - icon - ControlMetrics.baseSelectGap(style),
        Kw.none => width,
        _ => width - ControlMetrics.selectArrowRoom,
      },
      ui.TextAlign.left,
      centerVertically: height,
      baselineY: baselineY,
    );
    if (appearance == Kw.baseSelect) {
      _pickerIcon(canvas, style, left + width - icon, top, icon, height);
    }
    if (plain) return;
    _stroke
      ..color = ui.Color(style.color)
      ..strokeWidth = 1.75;
    final cx = left + width - 8;
    final cy = top + height / 2;
    final path = ui.Path()
      ..moveTo(cx - 3.5, cy - 2.25)
      ..lineTo(cx, cy + 1.75)
      ..lineTo(cx + 3.5, cy - 2.25);
    canvas.drawPath(path, _stroke);
  }

  /// Draws a select shown as a list box: its rows ([ListBoxRows]) that its
  /// content box shows, an option or an optgroup's label each, a selected
  /// option on the grey Chrome marks a selection in a list that does not
  /// have focus with. A row is as tall as Chrome's default sheet makes an
  /// option, whatever height the box is given.
  void _listBox(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    double left,
    double top,
    double width,
    double height,
  ) {
    final arena = engine.arena;
    final rowHeight = engine.controls.listBoxRow(style);
    final dark = engine.styles.colorSchemes.styleIsDark(style);
    final ascent = engine.controls.listBoxBaseline(style);
    final rows = ListBoxRows.of(arena, node);
    canvas.save();
    canvas.clipRect(ui.Rect.fromLTWH(left, top, width, height));
    for (var row = 0; row < rows.length; row++) {
      final rowTop = top + row * rowHeight;
      if (rowTop >= top + height) break;
      final option = rows[row];
      if (arena.tagAtom[option] == Atoms.optgroup) {
        _text(
          canvas,
          option,
          engine.style(option),
          arena.attribute(option, Atoms.label) ?? '',
          left + ControlMetrics.listBoxTextStart,
          rowTop,
          width - ControlMetrics.listBoxTextStart,
          ui.TextAlign.left,
          centerVertically: rowHeight,
          baselineY: (rowTop + ascent).roundToDouble(),
        );
        continue;
      }
      final indent = switch (ListBoxRows.inGroup(arena, option)) {
        true => ListBoxRows.groupIndent,
        false => 0.0,
      };
      if (arena.controls.isSelected(option)) {
        _paint.color = ui.Color(switch (dark) {
          true => 0xFF545454,
          false => 0xFFCECECE,
        });
        canvas.drawRect(
          ui.Rect.fromLTWH(left, rowTop, width, rowHeight),
          _paint,
        );
      }
      _text(
        canvas,
        option,
        style,
        arena.textContent(option).trim(),
        left + ControlMetrics.listBoxTextStart + indent,
        rowTop,
        width - ControlMetrics.listBoxTextStart - indent,
        ui.TextAlign.left,
        centerVertically: rowHeight,
        // An option's padding is all below its text, which stands on its
        // font's ascent below the row's top.
        baselineY: (rowTop + ascent).roundToDouble(),
      );
    }
    canvas.restore();
  }

  /// Draws the picker icon of a select with `appearance: base-select` in
  /// the box at ([left], [top]), [width] by [height]: a triangle pointing
  /// down in the text colour, half the box wide, centred in it, as Chrome
  /// draws its disclosure-open counter.
  void _pickerIcon(
    ui.Canvas canvas,
    ComputedStyle style,
    double left,
    double top,
    double width,
    double height,
  ) {
    final half = width / 4;
    final cx = left + width / 2;
    final cy = top + height / 2;
    final path = ui.Path()
      ..moveTo(cx - half, cy - half / 2)
      ..lineTo(cx + half, cy - half / 2)
      ..lineTo(cx, cy + half / 2)
      ..close();
    _paint.color = ui.Color(style.color);
    canvas.drawPath(path, _paint);
  }

  /// Paints a text field whose border box is at `(x, y)`: its text scrolled
  /// as [FieldGeometry] keeps it, or its placeholder, and when focused the
  /// selection, the composition underline and the caret.
  void _field(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    double x,
    double y,
    double w,
    double h,
  ) {
    final arena = engine.arena;
    final box = _fields.contentBox(node);
    final focused = arena.stateFlags[node] & StateFlags.focus != 0;
    final value = arena.controls.value(node);
    final multiline = _fields.isMultiline(node);
    final clip = switch (multiline) {
      true => box.shift(ui.Offset(x, y)),
      false => ui.Rect.fromLTWH(x + box.left, y, box.width, h),
    };
    canvas.save();
    canvas.clipRect(clip);
    final placeholder =
        arena.attribute(node, arena.atoms.intern('placeholder')) ?? '';
    final showsPlaceholder = value.isEmpty && placeholder.isNotEmpty;
    if (showsPlaceholder) {
      // `::placeholder` rules colour and style the hint; without any the
      // user-agent grey shows.
      final hint = engine.styles.placeholderOf(node);
      _text(
        canvas,
        node,
        hint?.style ?? style,
        placeholder,
        x + box.left,
        y + box.top,
        box.width,
        ui.TextAlign.left,
        colorOverride: switch (hint) {
          null => 0xFF757575,
          final rule => _faded(rule.style.color, rule.style.opacity),
        },
        styleKey: hint?.styleId,
        wrap: multiline,
        centerVertically: switch (multiline) {
          true => null,
          false => box.height,
        },
      );
    }
    final selection = _selection(node, value.length);
    // Chrome draws the selection of the focused field as it draws one on
    // the page, or as its `::selection` rule says, and none in a field
    // that is not focused.
    final selected = switch (focused && !selection.isCollapsed) {
      true => [
        for (final rect in _fields.selectionRects(
          node,
          selection.start,
          selection.end,
        ))
          rect.shift(ui.Offset(x, y)),
      ],
      false => const <ui.Rect>[],
    };
    final styled = switch (selected.isEmpty) {
      true => null,
      false => engine.styles.selectionOf(node),
    };
    if (selected.isNotEmpty) {
      _paint.color = ui.Color(switch (styled?.backgroundColor) {
        final color? when color >> 24 != 0 => color,
        _ => pageSelectionColorOf(engine),
      });
      for (final rect in selected) {
        canvas.drawRect(rect, _paint);
      }
    }
    if (!showsPlaceholder) {
      final paragraph = _fields.paragraph(node, box.width);
      final scroll = _fields.scrollOf(node);
      final at = ui.Offset(
        x + box.left - scroll.dx,
        y + box.top + _fields.textTop(node, paragraph, box.height) - scroll.dy,
      );
      canvas.drawParagraph(paragraph, at);
      if (selected.isNotEmpty) {
        _paintSelectedText(
          canvas,
          paragraph,
          at,
          selected,
          styled?.color ?? selectedTextColor,
        );
      }
    }
    if (focused) {
      if (_fields.composingOf(node) case (final start, final end)) {
        _stroke
          ..color = ui.Color(style.color)
          ..strokeWidth = 1;
        for (final rect in _fields.selectionRects(node, start, end)) {
          final shifted = rect.shift(ui.Offset(x, y));
          canvas.drawLine(
            shifted.bottomLeft.translate(0, -0.5),
            shifted.bottomRight.translate(0, -0.5),
            _stroke,
          );
        }
      }
      if (selection.isCollapsed && _fields.caretShown) {
        final caret = _fields
            .caretRect(node, selection.extent)
            .shift(ui.Offset(x, y));
        _paint.color = ui.Color(style.color);
        canvas.drawRect(caret, _paint);
      }
    }
    canvas.restore();
  }

  /// Draws [paragraph] at [at] again inside [selected] in [ink], the color
  /// selected text takes.
  void _paintSelectedText(
    ui.Canvas canvas,
    ui.Paragraph paragraph,
    ui.Offset at,
    List<ui.Rect> selected,
    int ink,
  ) {
    final area = ui.Path();
    var bounds = selected.first;
    for (final rect in selected) {
      area.addRect(rect);
      bounds = bounds.expandToInclude(rect);
    }
    canvas
      ..save()
      ..clipPath(area)
      ..saveLayer(
        bounds,
        ui.Paint()
          ..colorFilter = ui.ColorFilter.mode(
            ui.Color(ink),
            ui.BlendMode.srcIn,
          ),
      )
      ..drawParagraph(paragraph, at)
      ..restore()
      ..restore();
  }

  /// The field's selection, the caret before its value when nothing placed
  /// one, where Chrome starts it and script reads it.
  TextControlSelection _selection(int node, int length) {
    final stored = engine.arena.controls.selectionOf(node);
    if (stored == null) return const TextControlSelection(0, 0);
    final end = stored.end.clamp(0, length);
    return TextControlSelection(
      stored.start.clamp(0, end),
      end,
      backward: stored.backward,
    );
  }

  double _text(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    String text,
    double left,
    double top,
    double width,
    ui.TextAlign align, {
    int? colorOverride,
    int? styleKey,
    bool wrap = false,
    double? centerVertically,
    double? baselineY,
  }) {
    if (text.isEmpty) return 0;
    final key = _controlKeyBase + node;
    final signature = (text, styleKey ?? engine.arena.styleId[node], width);
    var paragraph = engine.paragraphs[key];
    if (paragraph == null || _signatures[key] != signature) {
      engine.text.prepareText(text, style);
      final builder =
          ui.ParagraphBuilder(
              ui.ParagraphStyle(
                textAlign: align,
                textDirection: ui.TextDirection.ltr,
                fontSize: style.fontSize,
                maxLines: switch (wrap) {
                  true => null,
                  false => 1,
                },
                ellipsis: switch (wrap) {
                  true => null,
                  false => '…',
                },
              ),
            )
            ..pushStyle(
              engine.text.textStyle(
                style,
                colorOverride: colorOverride,
                nativeShadows: true,
              ),
            )
            ..addText(text);
      paragraph = builder.build()
        ..layout(ui.ParagraphConstraints(width: width));
      engine.paragraphs.put(key, paragraph);
      _signatures[key] = signature;
    }
    final offset = switch ((baselineY, centerVertically)) {
      (final baseline?, _) => baseline - top - paragraph.alphabeticBaseline,
      (null, final height?) => (height - paragraph.height) / 2,
      (null, null) => 0.0,
    };
    canvas.save();
    canvas.clipRect(
      ui.Rect.fromLTWH(
        left,
        top,
        width,
        centerVertically ?? paragraph.height + 1,
      ),
    );
    canvas.drawParagraph(paragraph, ui.Offset(left, top + offset));
    canvas.restore();
    return paragraph.longestLine;
  }

  /// The ARGB [color] with its alpha scaled by [opacity].
  static int _faded(int color, double opacity) {
    final alpha = ((color >> 24) & 0xFF) * opacity.clamp(0.0, 1.0);
    return (alpha.round() << 24) | (color & 0x00FFFFFF);
  }

  /// Draws a list marker for [node], whose border box starts at `(x, y)`.
  void paintMarker(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    double x,
    double y,
    double width,
  ) {
    final baseline = engine.store.baseline[node];
    if (baseline.isNaN) return;
    // `::marker` rules colour and size the marker, and `content` replaces
    // it (`none` hides it).
    final rule = engine.styles.markerOf(node);
    final content = rule?.content;
    if (content != null && content.isEmpty) return;
    final markerStyle = rule?.style ?? style;
    final type = ListMarker.typeOf(style);
    // A list that reads from the right has its markers at the right.
    final fromRight = style.keywordOf(Prop.direction) == Kw.rtl;
    final box = BoxMetrics(style, width, engine.units);
    final (insideLeft, insideRight) = switch (_insideMarkerSpan(
      node,
      style,
      x,
      fromRight: fromRight,
    )) {
      final span? => span,
      null => (
        x + box.borderLeft + box.paddingLeft,
        x + width - box.borderRight - box.paddingRight,
      ),
    };
    final drewImage =
        content == null &&
        _paintMarkerImage(
          canvas,
          style,
          x,
          y + baseline,
          width,
          insideLeft: insideLeft,
          insideRight: insideRight,
          fromRight: fromRight,
        );
    if (drewImage) return;
    if (content == null && ListMarker.isSymbol(type)) {
      final inside = ListMarker.isInside(style);
      final origin = switch ((inside, fromRight)) {
        (true, false) => insideLeft,
        (true, true) => insideRight,
        (false, false) => x,
        (false, true) => x + width,
      };
      _paintSymbol(
        canvas,
        type,
        markerStyle,
        origin,
        y + baseline,
        inside: inside,
        fromRight: fromRight,
      );
      return;
    }
    final insideText = ListMarker.insideTextOf(engine, node, style);
    final marker = switch ((insideText, content)) {
      (final text?, _) => text,
      (null, final text?) => ListMarker.keepTrailingSpaces(text),
      (null, null) => ListMarker.textOf(engine, node, style),
    };
    if (marker.isEmpty) return;
    final key = _markerKeyBase + node;
    final signature = (
      marker,
      rule?.styleId ?? engine.arena.styleId[node],
      switch (fromRight) {
        true => 1.0,
        false => 0.0,
      },
    );
    var paragraph = engine.paragraphs[key];
    if (paragraph == null || _signatures[key] != signature) {
      engine.text.prepareText(marker, markerStyle);
      final builder =
          ui.ParagraphBuilder(
              ui.ParagraphStyle(
                textDirection: switch (fromRight) {
                  true => ui.TextDirection.rtl,
                  false => ui.TextDirection.ltr,
                },
                textAlign: ui.TextAlign.left,
                fontSize: markerStyle.fontSize,
              ),
            )
            ..pushStyle(engine.text.textStyle(markerStyle, nativeShadows: true))
            ..addText(marker);
      paragraph = builder.build()
        ..layout(const ui.ParagraphConstraints(width: 1000));
      engine.paragraphs.put(key, paragraph);
      _signatures[key] = signature;
    }
    // A string marker ends at the content edge; its own spaces are the gap.
    final gap = switch (type < 0 || content != null) {
      true => 0.0,
      false => markerStyle.fontSize * 0.5,
    };
    final left = switch ((insideText != null, fromRight)) {
      (true, false) => insideLeft,
      (true, true) => insideRight - paragraph.longestLine,
      (false, true) => x + width + gap * 0.5,
      (false, false) => x - paragraph.longestLine - gap,
    };
    final top = y + baseline - paragraph.alphabeticBaseline;
    canvas.drawParagraph(paragraph, ui.Offset(left, top));
  }

  /// Where across an inside marker of the list item [node], whose border
  /// box starts at [x], stands: the room its first line leaves it, after
  /// the line's `text-indent` at the side the line starts from, wherever
  /// the line's alignment and the floats beside it put the line, as Chrome
  /// sets the marker in the line. Layout leaves that room as the indent
  /// placeholder that opens the first run. `null` where the item has no
  /// such run, which leaves the marker at the content edge.
  (double, double)? _insideMarkerSpan(
    int node,
    ComputedStyle style,
    double x, {
    required bool fromRight,
  }) {
    if (style.keywordOf(Prop.listStylePosition) != Kw.inside) return null;
    if (style.keywordOf(Prop.writingMode) != Kw.horizontalTb) return null;
    final runs = engine.store.runs[node];
    if (runs == null || runs.isEmpty) return null;
    final run = runs.first;
    if (run.indent == 0 || run.columnPlan != null) return null;
    final room = ListMarker.insideRoomOf(engine, node, style);
    if (room <= 0) return null;
    final boxes = engine.inline.paragraphFor(run).getBoxesForRange(0, 1);
    if (boxes.isEmpty) return null;
    final indent = boxes.first;
    final start = switch (fromRight) {
      true => x + run.x + indent.left,
      false => x + run.x + indent.right - room,
    };
    return (start, start + room);
  }

  /// Draws the picture of `list-style-image` as the marker of the item
  /// whose border box starts at [x], [width] wide: its bottom on the
  /// [baseline], outside 7px before the content edge, inside at the start
  /// of the content, as Chrome draws it. Returns whether there was one to
  /// draw; while it loads the marker of the type stands in.
  bool _paintMarkerImage(
    ui.Canvas canvas,
    ComputedStyle style,
    double x,
    double baseline,
    double width, {
    required double insideLeft,
    required double insideRight,
    required bool fromRight,
  }) {
    final url = ListMarker.imageOf(style, engine.arena.atoms);
    if (url == null) return false;
    final replaced = engine.replaced;
    final vector = replaced.svgForUrl(url);
    final image = switch (vector) {
      null => replaced.imageForUrl(url),
      _ => null,
    };
    // A bitmap stands at its original's size; a host may keep a smaller
    // copy.
    final (imageWidth, imageHeight) = switch ((vector, image)) {
      (final svg?, _) => (svg.width, svg.height),
      (_, final bitmap?) => switch (replaced.naturalSizeForUrl(url)) {
        final size? => (size.width, size.height),
        null => (bitmap.width.toDouble(), bitmap.height.toDouble()),
      },
      _ => (0.0, 0.0),
    };
    if (imageWidth <= 0 || imageHeight <= 0) return false;
    const gap = ListMarker.imageGap;
    final inside = style.keywordOf(Prop.listStylePosition) == Kw.inside;
    final left = switch ((inside, fromRight)) {
      (true, false) => insideLeft,
      (true, true) => insideRight - imageWidth,
      (false, true) => x + width + gap,
      (false, false) => x - gap - imageWidth,
    };
    final target = ui.Rect.fromLTWH(
      left,
      baseline - imageHeight,
      imageWidth,
      imageHeight,
    );
    if (vector != null) {
      vector.paint(canvas, target);
      return true;
    }
    if (image != null) {
      canvas.drawImageRect(
        image,
        ui.Rect.fromLTWH(
          0,
          0,
          image.width.toDouble(),
          image.height.toDouble(),
        ),
        target,
        ui.Paint()..filterQuality = ui.FilterQuality.medium,
      );
    }
    return true;
  }

  /// Draws a bullet the way browsers do, as a shape sized from the font's
  /// ascent rather than a glyph: its width is about a third of the ascent,
  /// half an ascent above the baseline, set one em left of the content.
  void _paintSymbol(
    ui.Canvas canvas,
    int type,
    ComputedStyle style,
    double x,
    double baseline, {
    required bool inside,
    required bool fromRight,
  }) {
    if (ListMarker.isDisclosure(type)) {
      final advance = ListMarker.outsideDisclosureAdvance(style);
      final left = switch ((inside, fromRight)) {
        (true, false) => x,
        (true, true) => x - style.fontSize * 0.625,
        (false, false) => x - advance,
        (false, true) => x + advance - style.fontSize * 0.625,
      };
      _paintDisclosure(
        canvas,
        type,
        style,
        left,
        baseline,
        mirrored: fromRight,
      );
      return;
    }
    final ascent = (style.fontSize * 0.891).roundToDouble();
    final size = (((ascent * 2 ~/ 3) + 1) ~/ 2).toDouble();
    if (size <= 0) return;
    final left = switch ((inside, fromRight)) {
      (true, false) => x,
      (true, true) => x - size,
      (false, false) => x - style.fontSize,
      (false, true) => x + style.fontSize - size,
    };
    final top = baseline - (ascent ~/ 2);
    final rect = ui.Rect.fromLTWH(left, top, size, size);
    final paint = ui.Paint()
      ..color = ui.Color(style.color)
      ..isAntiAlias = true;
    switch (type) {
      case Kw.disc:
        canvas.drawOval(rect, paint);
      case Kw.circle:
        paint
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = 1;
        canvas.drawOval(rect.deflate(0.5), paint);
      default:
        canvas.drawRect(rect, paint);
    }
  }

  /// The triangle of `disclosure-open` and `disclosure-closed`. The fonts on
  /// hand rarely carry the glyph, and browsers size it like one.
  void _paintDisclosure(
    ui.Canvas canvas,
    int type,
    ComputedStyle style,
    double left,
    double baseline, {
    required bool mirrored,
  }) {
    final size = style.fontSize;
    final top = baseline - size * 0.625;
    final path = ui.Path();
    switch ((type == Kw.disclosureOpen, mirrored)) {
      case (true, _):
        path
          ..moveTo(left, top)
          ..lineTo(left + size * 0.625, top)
          ..lineTo(left + size * 0.3125, top + size * 0.56);
      case (false, false):
        path
          ..moveTo(left, top)
          ..lineTo(left + size * 0.56, top + size * 0.3125)
          ..lineTo(left, top + size * 0.625);
      case (false, true):
        path
          ..moveTo(left + size * 0.56, top)
          ..lineTo(left, top + size * 0.3125)
          ..lineTo(left + size * 0.56, top + size * 0.625);
    }
    path.close();
    canvas.drawPath(
      path,
      ui.Paint()
        ..color = ui.Color(style.color)
        ..isAntiAlias = true,
    );
  }
}
