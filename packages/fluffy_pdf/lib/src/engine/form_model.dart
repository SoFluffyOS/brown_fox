import 'package:fluffy_pdf/src/api/pdf_form.dart';
import 'package:fluffy_pdf/src/document/page_tree.dart';
import 'package:fluffy_pdf/src/document/pdf_exception.dart';
import 'package:fluffy_pdf/src/edit/document_edits.dart';
import 'package:fluffy_pdf/src/edit/object_writer.dart';
import 'package:fluffy_pdf/src/engine/field_appearance.dart';
import 'package:fluffy_pdf/src/engine/field_facts.dart';
import 'package:fluffy_pdf/src/engine/page_boxes.dart';
import 'package:fluffy_pdf/src/engine/page_marks.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';
import 'package:fluffy_pdf/src/syntax/pdf_file.dart';

/// A place on a page that shows a field, by its number.
typedef _Widget = ({int number, int page});

/// A field by its name. A name can belong to several objects, which then all
/// show the same.
final class _Field {
  final Set<int> numbers = {};
  final List<_Widget> widgets = [];
}

/// The form of a document.
final class FormModel {
  FormModel(this.file, this.pages, this.edits, this.fonts);

  final PdfFile file;
  final PageTree pages;
  final DocumentEdits edits;
  final FieldFonts fonts;

  PdfDict? get _form => file.catalog.dict('AcroForm');

  bool get hasFields => _form != null;

  late final Map<String, _Field> _fields = _read();

  /// The fields that people can see are found through the pages: lists of
  /// fields in files are often incomplete.
  Map<String, _Field> _read() {
    final fields = <String, _Field>{};
    if (!hasFields) return fields;
    for (var page = 0; page < pages.length; page++) {
      for (final number in annotationNumbers(pages, page)) {
        final item = file.object(number);
        if (item is! PdfDict || item.name('Subtype') != 'Widget') continue;
        final (name, owner) = _nameOf(item, number);
        (fields[name] ??= _Field())
          ..numbers.add(owner)
          ..widgets.add((number: number, page: page));
      }
    }
    return fields;
  }

  /// The full name of the field that [widget] shows, and the number of the
  /// object that is the field.
  (String, int) _nameOf(PdfDict widget, int number) {
    final parts = <String>[];
    var owner = -1;
    var at = number;
    PdfDict? field = widget;
    for (var depth = 0; field != null && depth < 16; depth++) {
      if (field.string('T')?.text case final part?) {
        parts.add(part);
        if (owner < 0) owner = at;
      }
      at = switch (field.raw('Parent')) {
        PdfRef(:final number) => number,
        _ => at,
      };
      field = field.dict('Parent');
    }
    if (owner < 0) return ('#$number', number);
    return (parts.reversed.join('.'), owner);
  }

  /// The fields of the document, or of the page at [page].
  List<PdfFormField> fields([int page = -1]) => [
    for (final MapEntry(key: name, value: field) in _fields.entries)
      if (page < 0 || field.widgets.any((widget) => widget.page == page))
        ?_describe(name, field, page),
  ];

  PdfDict? _dict(int number) => switch (file.object(number)) {
    final PdfDict dict => dict,
    _ => null,
  };

  static PdfFieldKind? _kindOf(PdfDict item) {
    final bits = fieldFlags(item);
    return switch (textOf(inheritedValue(item, 'FT'))) {
      'Tx' => PdfFieldKind.text,
      'Btn' when bits & fieldPushButton != 0 => PdfFieldKind.button,
      'Btn' when bits & fieldRadio != 0 => PdfFieldKind.radio,
      'Btn' => PdfFieldKind.checkBox,
      'Ch' when bits & fieldCombo != 0 => PdfFieldKind.comboBox,
      'Ch' => PdfFieldKind.listBox,
      'Sig' => PdfFieldKind.signature,
      _ => null,
    };
  }

  static bool _isSwitch(PdfFieldKind? kind) =>
      kind == PdfFieldKind.checkBox || kind == PdfFieldKind.radio;

  PdfFormField? _describe(String name, _Field field, int page) {
    final widgets = [
      for (final widget in field.widgets)
        if (page < 0 || widget.page == page)
          if (_dict(widget.number) case final item?) (item, widget),
    ];
    final first = widgets.firstOrNull?.$1;
    if (first == null) return null;
    final kind = _kindOf(first);
    if (kind == null) return null;
    final bits = fieldFlags(first);
    final style = textOf(inheritedValue(first, 'DA') ?? _form?['DA']);
    final action = first.dict('A');
    final boxes = [
      for (final (item, widget) in widgets)
        if (pages[widget.page] case final node?)
          if (boxOnPage(node, item.numbers('Rect')) case final box?)
            (
              page: widget.page,
              left: box.left,
              top: box.top,
              right: box.right,
              bottom: box.bottom,
              choice: switch (_isSwitch(kind)) {
                true => onState(item),
                false => '',
              },
            ),
    ];
    return PdfFormField(
      name: name,
      label: textOf(inheritedValue(first, 'TU')),
      kind: kind,
      values: switch (kind) {
        PdfFieldKind.signature => [
          if (inheritedValue(first, 'V') != null || _hasInk(first)) 'signed',
        ],
        PdfFieldKind.button => const [],
        _ when _isSwitch(kind) => [
          for (final value in fieldValues(first))
            if (value != 'Off') value,
        ],
        _ => fieldValues(first),
      },
      choices: switch (_isSwitch(kind)) {
        true => _states(first, field),
        false => fieldChoices(first),
      },
      boxes: boxes,
      isReadOnly: bits & fieldReadOnly != 0,
      isRequired: bits & fieldRequired != 0,
      isMultiline: bits & fieldMultiline != 0,
      isPassword: bits & fieldPassword != 0,
      isEditable: bits & fieldEditable != 0,
      allowsSeveral: bits & fieldMultiSelect != 0,
      maxLength: switch (inheritedValue(first, 'MaxLen')) {
        final num value => value.toInt(),
        _ => null,
      },
      textSize:
          double.tryParse(
            RegExp(r'(-?[\d.]+)\s+Tf').firstMatch(style)?.group(1) ?? '',
          ) ??
          0,
      uri: action?.string('URI')?.text,
      isReset: action?.name('S') == 'ResetForm',
    );
  }

  /// The choices of buttons: the names of their states, and what they are
  /// said to mean.
  List<PdfChoice> _states(PdfDict first, _Field field) {
    final labels = fieldChoices(first);
    final states = <String>{};
    final choices = <PdfChoice>[];
    for (final widget in field.widgets) {
      final item = _dict(widget.number);
      if (item == null) continue;
      final state = onState(item);
      if (!states.add(state)) continue;
      choices.add((
        value: state,
        label: labels.elementAtOrNull(choices.length)?.label ?? state,
      ));
    }
    return choices;
  }

  /// Fills [values] into the fields with these names. Text that no font of the
  /// document can show comes back, to be called again with [pictures] of it;
  /// nothing is changed then.
  Set<TextPicture> fill(
    Map<String, List<String>> values,
    Map<TextPicture, PictureMask> pictures,
  ) {
    final missing = <TextPicture>{};
    for (final name in values.keys) {
      if (!_fields.containsKey(name)) {
        throw PdfException(PdfError.field, 'There is no field "$name".');
      }
    }
    edits.run(const {}, () {
      for (final MapEntry(key: name, value: chosen) in values.entries) {
        final field = _fields[name];
        if (field == null) continue;
        for (final number in field.numbers) {
          _setValue(number, chosen);
        }
        for (final widget in field.widgets) {
          // Some have a value of their own, which would hide the new one.
          final item = _dict(widget.number);
          if (item != null &&
              item.has('V') &&
              !field.numbers.contains(widget.number)) {
            edits.update(widget.number, {'V': null});
          }
          _draw(widget, chosen, pictures, missing.add);
        }
      }
    });
    if (missing.isEmpty) return missing;
    edits.dropLast();
    return missing;
  }

  void _setValue(int number, List<String> values) {
    final field = _dict(number);
    if (field == null) return;
    // The field itself, or the first place where it is shown.
    final kind = _kindOf(field) ?? _kindOfKids(field);
    switch (kind) {
      case PdfFieldKind.text:
        edits.update(number, {
          'V': textString(values.firstOrNull ?? ''),
          'RV': null,
        });
      case PdfFieldKind.comboBox || PdfFieldKind.listBox:
        final choices = fieldChoices(field);
        final places = [
          for (final (i, choice) in choices.indexed)
            if (values.contains(choice.value)) i,
        ];
        edits.update(number, {
          'V': switch (values) {
            [] => null,
            [final one] => textString(one),
            _ => values.map(textString).toList(),
          },
          'I': switch (places.isEmpty) {
            true => null,
            false => places,
          },
        });
      case PdfFieldKind.checkBox || PdfFieldKind.radio:
        final state = PdfName(values.firstOrNull ?? 'Off');
        edits.update(number, {'V': state});
      case PdfFieldKind.button || PdfFieldKind.signature || null:
        throw const PdfException(
          PdfError.field,
          'Buttons and signatures cannot be filled in.',
        );
    }
  }

  PdfFieldKind? _kindOfKids(PdfDict field) {
    for (final kid in field.array('Kids') ?? const <Object?>[]) {
      if (kid is PdfDict) return _kindOf(kid);
    }
    return null;
  }

  void _draw(
    _Widget widget,
    List<String> values,
    Map<TextPicture, PictureMask> pictures,
    void Function(TextPicture) onMissing,
  ) {
    final item = _dict(widget.number);
    if (item == null) return;
    edits.touch(widget.page);
    if (_isSwitch(_kindOf(item))) return _switch(widget.number, item, values);
    final rect = item.numbers('Rect');
    if (rect == null || rect.length < 4) return;
    final look = fieldAppearance(
      item,
      _form,
      (rect[2] - rect[0]).abs(),
      (rect[3] - rect[1]).abs(),
      fonts: fonts,
      pictures: pictures,
      onMissing: onMissing,
    );
    _setLook(widget.number, look, rect);
  }

  /// Makes [look] what is seen of the widget with [number]. An empty one
  /// covers up what was there.
  void _setLook(int number, PdfStream? look, List<double> rect) {
    final shown =
        look ??
        PdfStream(
          PdfDict({
            'Type': const PdfName('XObject'),
            'Subtype': const PdfName('Form'),
            'BBox': [
              0,
              0,
              (rect[2] - rect[0]).abs(),
              (rect[3] - rect[1]).abs(),
            ],
          }, file),
          () => _nothing,
        );
    edits.update(number, {
      'AP': PdfDict({'N': addStream(edits, shown)}, file),
    });
  }

  static final _nothing = textString('').bytes;

  /// Turns a check box or a radio button on or off.
  void _switch(int number, PdfDict item, List<String> values) {
    final state = onState(item);
    final isOn = values.contains(state);
    final looks = item.dict('AP')?['N'];
    final rect = item.numbers('Rect');
    final hasLook = looks is PdfDict && looks.stream(state) != null;
    edits.update(number, {
      'AS': PdfName(switch (isOn) {
        true => state,
        false => 'Off',
      }),
    });
    if (hasLook || rect == null || rect.length < 4) return;
    // Other programs only show a state that has a look.
    PdfStream? look(String state) => fieldAppearance(
      PdfDict({...item.entries, 'AS': PdfName(state)}, file),
      _form,
      (rect[2] - rect[0]).abs(),
      (rect[3] - rect[1]).abs(),
      fonts: fonts,
    );
    final on = look(state);
    final off = look('Off');
    if (on == null) return;
    edits.update(number, {
      'AP': PdfDict({
        'N': PdfDict({
          state: addStream(edits, on),
          if (off != null) 'Off': addStream(edits, off),
        }, file),
      }, file),
    });
  }

  /// Gives the fields called [names], or all of them, what they had when the
  /// document was made.
  Map<String, List<String>> defaults(List<String>? names) {
    final values = <String, List<String>>{};
    for (final field in fields()) {
      if (names != null && !names.contains(field.name)) continue;
      final isFillable =
          field.kind != PdfFieldKind.button &&
          field.kind != PdfFieldKind.signature;
      if (!isFillable) continue;
      final number = _fields[field.name]?.numbers.firstOrNull;
      final item = switch (number) {
        null => null,
        _ => _dict(number),
      };
      final value = switch (item) {
        null => null,
        _ => inheritedValue(item, 'DV'),
      };
      values[field.name] = switch (value) {
        final List<Object?> list => [
          for (final part in list) textOf(file.resolve(part)),
        ],
        null => const [],
        _ => [textOf(value)],
      };
    }
    return values;
  }

  bool _hasInk(PdfDict item) => item.dict('AP')?['N'] is PdfStream;

  /// Draws [strokes] into the signature field called [name], or clears it.
  /// Their points are shares of the width and the height of [aspect], a box as
  /// wide as it is high times that.
  void sign(String name, List<List<double>> strokes, double aspect) {
    final field = _fields[name];
    if (field == null) {
      throw PdfException(PdfError.field, 'There is no field "$name".');
    }
    edits.run(const {}, () {
      for (final widget in field.widgets) {
        final item = _dict(widget.number);
        final rect = item?.numbers('Rect');
        if (item == null || rect == null || rect.length < 4) continue;
        if (_kindOf(item) != PdfFieldKind.signature) {
          throw const PdfException(
            PdfError.field,
            'This field is not for a signature.',
          );
        }
        edits.touch(widget.page);
        if (strokes.isEmpty) {
          edits.update(widget.number, {'AP': null});
          continue;
        }
        _setLook(widget.number, _ink(rect, strokes, aspect), rect);
      }
    });
  }

  PdfStream _ink(List<double> rect, List<List<double>> strokes, double aspect) {
    final width = (rect[2] - rect[0]).abs();
    final height = (rect[3] - rect[1]).abs();
    // As large as fits without being stretched.
    final inkWidth = switch (width / height > aspect) {
      true => height * aspect,
      false => width,
    };
    final inkHeight = inkWidth / aspect;
    final left = (width - inkWidth) / 2;
    final bottom = (height - inkHeight) / 2;
    final content = StringBuffer(
      '0 G 1 J 1 j ${formatNumber(inkHeight / 40 + 0.4)} w\n',
    );
    for (final stroke in strokes) {
      for (var i = 0; i + 1 < stroke.length; i += 2) {
        final x = left + stroke[i] * inkWidth;
        final y = bottom + (1 - stroke[i + 1]) * inkHeight;
        final operator = switch (i) {
          0 => 'm',
          _ => 'l',
        };
        content.write('${formatNumber(x)} ${formatNumber(y)} $operator\n');
        // A dot is a line without a length.
        if (stroke.length == 2) {
          content.write('${formatNumber(x)} ${formatNumber(y)} l\n');
        }
      }
      content.write('S\n');
    }
    final bytes = textString(content.toString()).bytes;
    return PdfStream(
      PdfDict({
        'Type': const PdfName('XObject'),
        'Subtype': const PdfName('Form'),
        'BBox': [0, 0, width, height],
      }, file),
      () => bytes,
    );
  }
}
