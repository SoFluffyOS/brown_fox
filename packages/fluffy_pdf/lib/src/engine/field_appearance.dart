import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/edit/object_writer.dart';
import 'package:fluffy_pdf/src/engine/field_facts.dart';
import 'package:fluffy_pdf/src/engine/field_font.dart';
import 'package:fluffy_pdf/src/graphics/color_space.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';

/// Finds the font that a form calls by a name, or one much like it.
typedef FieldFonts = FieldFont Function(String name);

/// Text that no font of the file has the letters for, to be drawn by the
/// system instead. A [size] of 0 is as large as fits.
typedef TextPicture = ({
  String text,
  double width,
  double height,
  double size,
  double align,
  bool isMultiline,
});

/// How much of each pixel [TextPicture] covers.
typedef PictureMask = ({int width, int height, Uint8List alpha});

/// Makes the content that shows a form field or a text box: from its value,
/// its colors and its font. Returns null if there is nothing to show. The
/// origin is the lower left corner of the box.
PdfStream? fieldAppearance(
  PdfDict item,
  PdfDict? form,
  double width,
  double height, {
  required FieldFonts fonts,
  Map<TextPicture, PictureMask> pictures = const {},
  void Function(TextPicture picture)? onMissing,
}) {
  final isField = item.name('Subtype') == 'Widget';
  final turns = switch (isField) {
    true => ((item.dict('MK')?.number('R') ?? 0) / 90).round() % 4,
    false => 0,
  };
  // Of a field that lies on its side, the text runs along its height.
  final (across, up) = switch (turns.isOdd) {
    true => (height, width),
    false => (width, height),
  };
  final painter = _FieldPainter(
    item,
    form,
    across,
    up,
    fonts: fonts,
    pictures: pictures,
    onMissing: onMissing,
  );
  if (!painter.paint(isField: isField)) return null;
  final bytes = latin1.encode(painter.content.toString());
  return PdfStream(
    PdfDict({
      'Type': const PdfName('XObject'),
      'Subtype': const PdfName('Form'),
      'BBox': [0, 0, across, up],
      if (turns != 0)
        'Matrix': switch (turns) {
          1 => [0, 1, -1, 0, width, 0],
          2 => [-1, 0, 0, -1, width, height],
          _ => [0, -1, 1, 0, 0, height],
        },
      'Resources': PdfDict(painter.resources, item.resolver),
    }, item.resolver),
    () => bytes,
  );
}

final RegExp _font = RegExp(r'/(\S+)\s+(-?[\d.]+)\s+Tf');
final RegExp _color = RegExp(r'((?:-?[\d.]+\s+){1,4})(g|rg|k)\b');
final RegExp _break = RegExp(r'\r\n|\r|\n');

final class _FieldPainter {
  _FieldPainter(
    this.item,
    this.form,
    this.width,
    this.height, {
    required this.fonts,
    required this.pictures,
    required this.onMissing,
  });

  final PdfDict item;
  final PdfDict? form;
  final double width;
  final double height;
  final FieldFonts fonts;
  final Map<TextPicture, PictureMask> pictures;
  final void Function(TextPicture picture)? onMissing;
  final StringBuffer content = StringBuffer();
  final Map<String, Object?> resources = {};

  static String _n(double value) => formatNumber(value);

  bool paint({required bool isField}) {
    final look = item.dict('MK');
    if (isField) {
      _box(look?.numbers('BG'), isFilled: true);
      _box(look?.numbers('BC'), isFilled: false);
    } else {
      _box(item.numbers('C'), isFilled: true);
    }
    final bits = fieldFlags(item);
    final kind = textOf(inheritedValue(item, 'FT'));
    if (isField && kind == 'Btn' && bits & fieldPushButton == 0) {
      final state = item.name('AS') ?? textOf(inheritedValue(item, 'V'));
      if (state.isNotEmpty && state != 'Off') {
        _mark(isRound: bits & fieldRadio != 0);
      }
      return content.isNotEmpty;
    }
    if (isField && kind == 'Ch' && bits & fieldCombo == 0) {
      _list();
      return content.isNotEmpty;
    }
    final text = switch (kind) {
      _ when !isField => textOf(item['Contents']),
      'Tx' => textOf(inheritedValue(item, 'V')),
      'Ch' => _chosen(),
      'Btn' => textOf(look?['CA']),
      _ => '',
    };
    if (text.isEmpty) return content.isNotEmpty;
    final places = switch (inheritedValue(item, 'MaxLen')) {
      final num length when bits & fieldComb != 0 => length.toInt(),
      _ => 0,
    };
    _text(
      switch (isField && bits & fieldPassword != 0) {
        true => '*' * text.length,
        false => text,
      },
      isMultiline: !isField || (kind == 'Tx' && bits & fieldMultiline != 0),
      places: places,
      align: switch (kind) {
        'Btn' => 0.5,
        _ => switch (inheritedValue(item, 'Q') ?? form?['Q']) {
          1 => 0.5,
          2 => 1,
          _ => 0,
        },
      },
    );
    return content.isNotEmpty;
  }

  void _box(List<double>? color, {required bool isFilled}) {
    if (color == null || color.isEmpty) return;
    final operator = switch (color.length) {
      1 => 'g',
      3 => 'rg',
      _ => 'k',
    };
    content.write(color.map(_n).join(' '));
    if (isFilled) {
      content.write(' $operator 0 0 ${_n(width)} ${_n(height)} re f\n');
      return;
    }
    final line = item.dict('BS')?.number('W') ?? 1;
    if (line <= 0) return;
    content.write(
      ' ${operator.toUpperCase()} ${_n(line)} w '
      '${_n(line / 2)} ${_n(line / 2)} '
      '${_n(width - line)} ${_n(height - line)} re S\n',
    );
  }

  /// A tick, or a dot for one of several choices.
  void _mark({required bool isRound}) {
    final size = math.min(width, height);
    final left = (width - size) / 2;
    final bottom = (height - size) / 2;
    String at(double x, double y) =>
        '${_n(left + x * size)} ${_n(bottom + y * size)}';
    if (isRound) {
      // A line without a length has round ends only.
      content.write(
        '0 G 1 J ${_n(size * 0.5)} w '
        '${at(0.5, 0.5)} m ${at(0.5, 0.5)} l S\n',
      );
      return;
    }
    content.write(
      '0 G 1 J 1 j ${_n(size * 0.1)} w '
      '${at(0.22, 0.5)} m ${at(0.42, 0.28)} l ${at(0.78, 0.74)} l S\n',
    );
  }

  /// The label of what is chosen in a list.
  String _chosen() {
    final value = fieldValues(item).firstOrNull ?? '';
    for (final choice in fieldChoices(item)) {
      if (choice.value == value) return choice.label;
    }
    return value;
  }

  late final String _style = textOf(
    inheritedValue(item, 'DA') ?? form?['DA'],
  );
  late final RegExpMatch? _named = _font.firstMatch(_style);

  double get _wantedSize => double.tryParse(_named?.group(2) ?? '') ?? 0;

  /// What sets the color of the text.
  String get _paint => _color.firstMatch(_style)?.group(0) ?? '0 g';

  /// The font for [text], or null if none has all of its letters.
  FieldFont? _fontFor(String text) {
    final font = fonts(_named?.group(1) ?? 'Helv');
    if (font.canShow(text)) return font;
    final other = fonts('Helvetica');
    if (other.canShow(text)) return other;
    if (onMissing == null && pictures.isEmpty) return font;
    return null;
  }

  void _use(FieldFont font) {
    resources['Font'] = PdfDict({font.name: font.reference}, item.resolver);
  }

  void _text(
    String text, {
    required bool isMultiline,
    required int places,
    required double align,
  }) {
    final font = _fontFor(text);
    if (font == null) {
      _picture(text, isMultiline: isMultiline, align: align);
      return;
    }
    _use(font);
    if (places > 0 && !isMultiline) {
      _comb(text.replaceAll(_break, ' '), font, places);
      return;
    }
    final (lines, size) = switch (isMultiline) {
      true => _wrapped(text, font),
      false => _single(text.replaceAll(_break, ' '), font),
    };
    final first = switch (isMultiline) {
      true => height - size - 2,
      // Capital letters end up in the middle.
      false => math.max(1, (height - size * 0.72) / 2).toDouble(),
    };
    content.write('q BT $_paint /${font.name} ${_n(size)} Tf\n');
    for (final (i, line) in lines.indexed) {
      final free = width - 4 - font.widthOf(line) * size;
      _show(
        line,
        font,
        2 + math.max(0, free) * align,
        first - i * size * _spacing,
      );
    }
    content.write('ET Q\n');
  }

  static const double _spacing = 1.15;

  void _show(String text, FieldFont font, double x, double y) {
    if (text.isEmpty) return;
    content.write('1 0 0 1 ${_n(x)} ${_n(y)} Tm ${font.encode(text)} Tj\n');
  }

  /// One line, as large as fits unless the field says how large.
  (List<String>, double) _single(String text, FieldFont font) {
    if (_wantedSize > 0) return ([text], _wantedSize);
    final high = (height * 0.7).clamp(4, 12).toDouble();
    final wide = font.widthOf(text) * high;
    if (wide <= width - 4) return ([text], high);
    return ([text], math.max(4, high * (width - 4) / wide));
  }

  (List<String>, double) _wrapped(String text, FieldFont font) {
    if (_wantedSize > 0) return (_wrap(text, font, _wantedSize), _wantedSize);
    for (var size = 12.0; ; size--) {
      final lines = _wrap(text, font, size);
      if (size <= 4 || lines.length * size * _spacing <= height - 4) {
        return (lines, size);
      }
    }
  }

  List<String> _wrap(String text, FieldFont font, double size) {
    final most = (width - 4) / size;
    final lines = <String>[];
    for (final paragraph in text.split(_break)) {
      var line = '';
      for (final word in paragraph.split(' ')) {
        final longer = switch (line) {
          '' => word,
          _ => '$line $word',
        };
        if (line.isEmpty || font.widthOf(longer) <= most) {
          line = longer;
          continue;
        }
        lines.add(line);
        line = word;
      }
      lines.add(line);
    }
    return lines;
  }

  /// Each letter in the middle of its own place.
  void _comb(String text, FieldFont font, int places) {
    final size = switch (_wantedSize > 0) {
      true => _wantedSize,
      false => (height * 0.7).clamp(4, 12).toDouble(),
    };
    final place = width / places;
    final bottom = math.max(1, (height - size * 0.72) / 2).toDouble();
    content.write('q BT $_paint /${font.name} ${_n(size)} Tf\n');
    for (final (i, rune) in text.runes.take(places).indexed) {
      final letter = String.fromCharCode(rune);
      final own = font.widthOf(letter) * size;
      _show(letter, font, place * i + (place - own) / 2, bottom);
    }
    content.write('ET Q\n');
  }

  /// All the choices of a list, with those that are chosen marked.
  void _list() {
    final choices = fieldChoices(item);
    final chosen = fieldValues(item).toSet();
    final size = listTextSize(_wantedSize);
    final line = size * _spacing;
    final top = switch (inheritedValue(item, 'TI')) {
      final num value => value.toInt().clamp(0, choices.length),
      _ => 0,
    };
    final font = _fontFor(choices.map((choice) => choice.label).join());
    final known = font ?? fonts('Helvetica');
    _use(known);
    content.write('q\n');
    for (final (i, choice) in choices.skip(top).indexed) {
      final bottom = height - 2 - (i + 1) * line;
      if (bottom + line < 0) break;
      if (chosen.contains(choice.value)) {
        content.write(
          '0.6 0.757 0.855 rg 1 ${_n(bottom)} '
          '${_n(width - 2)} ${_n(line)} re f\n',
        );
      }
      content.write('BT $_paint /${known.name} ${_n(size)} Tf\n');
      _show(choice.label, known, 3, bottom + size * 0.25);
      content.write('ET\n');
    }
    content.write('Q\n');
  }

  void _picture(
    String text, {
    required bool isMultiline,
    required double align,
  }) {
    final wanted = (
      text: text,
      width: width,
      height: height,
      size: _wantedSize,
      align: align,
      isMultiline: isMultiline,
    );
    final mask = pictures[wanted];
    if (mask == null) {
      onMissing?.call(wanted);
      return;
    }
    resources['XObject'] = PdfDict({'Text': _image(mask)}, item.resolver);
    content.write('q ${_n(width)} 0 0 ${_n(height)} 0 0 cm /Text Do Q\n');
  }

  PdfStream _image(PictureMask mask) {
    final match = _color.firstMatch(_style);
    final numbers = [
      for (final part in (match?.group(1) ?? '0').trim().split(RegExp(r'\s+')))
        double.tryParse(part) ?? 0,
    ];
    final color = switch (numbers.length) {
      1 => PdfColorSpace.gray,
      3 => PdfColorSpace.rgb,
      _ => PdfColorSpace.cmyk,
    }.rgbOf(numbers);
    final alpha = encodeRunLength(mask.alpha);
    final row = Uint8List(mask.width * mask.height * 3);
    for (var i = 0; i < row.length; i += 3) {
      row[i] = color >> 16 & 255;
      row[i + 1] = color >> 8 & 255;
      row[i + 2] = color & 255;
    }
    final pixels = encodeRunLength(row);
    PdfDict describe(String space, Map<String, Object?> more) => PdfDict({
      'Type': const PdfName('XObject'),
      'Subtype': const PdfName('Image'),
      'Width': mask.width,
      'Height': mask.height,
      'BitsPerComponent': 8,
      'ColorSpace': PdfName(space),
      'Filter': const PdfName('RunLengthDecode'),
      ...more,
    }, item.resolver);
    return PdfStream(
      describe('DeviceRGB', {
        'SMask': PdfStream(describe('DeviceGray', const {}), () => alpha),
      }),
      () => pixels,
    );
  }
}

/// How large the text of a list is that wants [size].
double listTextSize(double size) => switch (size > 0) {
  true => size,
  false => 12,
};

/// How high a line of a list is.
double listLineHeight(double size) =>
    listTextSize(size) * _FieldPainter._spacing;

/// Makes long runs of the same byte short.
Uint8List encodeRunLength(Uint8List data) {
  final out = BytesBuilder();
  for (var at = 0; at < data.length;) {
    var run = 1;
    while (run < 128 && at + run < data.length && data[at + run] == data[at]) {
      run++;
    }
    if (run > 2) {
      out
        ..addByte(257 - run)
        ..addByte(data[at]);
      at += run;
      continue;
    }
    final start = at;
    while (at < data.length && at - start < 128) {
      final isRun =
          at + 2 < data.length &&
          data[at] == data[at + 1] &&
          data[at] == data[at + 2];
      if (isRun) break;
      at++;
    }
    out
      ..addByte(at - start - 1)
      ..add(Uint8List.sublistView(data, start, at));
  }
  out.addByte(128);
  return out.takeBytes();
}
