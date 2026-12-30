import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

import 'form_builder.dart';

Future<PdfDocument> _open(Uint8List bytes, [String password = '']) =>
    PdfDocument.open(PdfSourceRef.bytes(bytes), password: password);

/// How dark the page is in the box around [field], from 0 to 1.
Future<double> _ink(PdfDocument document, PdfFormField field) async {
  final image = await document.render(0, width: 800);
  final data = await image.toByteData();
  image.dispose();
  if (data == null) return 0;
  var sum = 0.0;
  var count = 0;
  final box = field.boxes.first;
  for (var y = (box.top * 2).ceil(); y < box.bottom * 2; y++) {
    for (var x = (box.left * 2).ceil(); x < box.right * 2; x++) {
      sum += 255 - data.getUint8((y * image.width + x) * 4);
      count++;
    }
  }
  return sum / count / 255;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Map<String, PdfFormField>> read(PdfDocument document) async => {
    for (final field in await document.fields()) field.name: field,
  };

  test('lists the fields of a form', () async {
    final document = await _open(formPdf());
    final fields = await read(document);
    expect(fields.keys, [
      'person.name', 'agree', 'color', 'country', 'pets', 'story', 'signed', //
    ]);
    final name = fields['person.name'];
    expect(name?.kind, PdfFieldKind.text);
    expect(name?.label, 'Your name');
    expect(name?.boxes.single, (
      page: 0,
      left: 20.0,
      top: 40.0,
      right: 180.0,
      bottom: 60.0,
      choice: '',
    ));
    final color = fields['color'];
    expect(color?.kind, PdfFieldKind.radio);
    expect(
      [for (final box in color?.boxes ?? const []) box.choice],
      [
        'red',
        'blue',
      ],
    );
    expect(fields['country']?.choices.last, (value: 'jp', label: 'Japan'));
    expect(fields['pets']?.allowsSeveral, isTrue);
    expect(fields['story']?.isMultiline, isTrue);
    expect(fields['signed']?.kind, PdfFieldKind.signature);
    expect(document.hasUnsavedChanges, isFalse);
    expect(await document.save(), formPdf());
    await document.close();
  });

  test('fills in every kind of field, and keeps it in the file', () async {
    final document = await _open(formPdf());
    final before = await read(document);
    final story = before['story'];
    if (story == null) return fail('There is no story.');
    expect(await _ink(document, story), 0);
    var changes = 0;
    document.changes.addListener(() => changes++);
    await document.setField('person.name', 'Ada (Löve) \\ Co');
    await document.setField('agree', 'On');
    await document.setField('color', 'blue');
    await document.setField('country', 'jp');
    await document.fillForm({
      'pets': ['cat', 'fox'],
      'story': ['A long story that has to go on in a second line, or a third.'],
    });
    expect(changes, 5);
    expect(document.hasUnsavedChanges, isTrue);
    expect(await _ink(document, story), greaterThan(0.02));

    final saved = await document.save();
    expect(document.hasUnsavedChanges, isFalse);
    // What was there is still there, byte for byte.
    expect(saved.sublist(0, formPdf().length), formPdf());
    final again = await _open(saved);
    final data = await again.formData();
    expect(data, {
      'person.name': ['Ada (Löve) \\ Co'],
      'agree': ['On'],
      'color': ['blue'],
      'country': ['jp'],
      'pets': ['cat', 'fox'],
      'story': [
        'A long story that has to go on in a second line, or a third.',
      ],
    });
    expect(await _ink(again, story), greaterThan(0.02));

    // Changes to a changed file go on top of those.
    await again.setField('person.name', 'Eve');
    final third = await _open(await again.save());
    expect((await third.formData())['person.name'], ['Eve']);
    expect((await third.formData())['pets'], ['cat', 'fox']);
    for (final one in [document, again, third]) {
      await one.close();
    }
  });

  test('takes changes back and makes them again', () async {
    final document = await _open(formPdf());
    await document.setField('person.name', 'one');
    await document.setField('person.name', 'two');
    Future<List<String>?> name() async =>
        (await document.formData())['person.name'];
    expect(document.canRedo, isFalse);
    await document.undo();
    expect(await name(), ['one']);
    await document.undo();
    expect(await name(), isEmpty);
    expect(document.canUndo, isFalse);
    expect(document.hasUnsavedChanges, isFalse);
    expect(await document.save(), formPdf());
    await document.redo();
    await document.redo();
    expect(await name(), ['two']);
    await document.undo();
    await document.setField('person.name', 'three');
    expect(document.canRedo, isFalse);
    await document.close();
  });

  test('clears a form', () async {
    final document = await _open(formPdf());
    await document.fillForm({
      'person.name': ['x'],
      'agree': ['On'],
      'story': ['y'],
    });
    await document.clearForm();
    final data = await document.formData();
    expect(data['person.name'], isEmpty);
    expect(data['agree'], isEmpty);
    // This one says what it is to start with.
    expect(data['story'], ['Once']);
    await document.close();
  });

  test('says which fields there are not', () async {
    final document = await _open(formPdf());
    final isFieldError = throwsA(
      isA<PdfException>().having((e) => e.error, 'error', PdfError.field),
    );
    await expectLater(document.setField('nope', 'x'), isFieldError);
    await expectLater(document.setField('signed', 'x'), isFieldError);
    expect(document.canUndo, isFalse);
    await document.close();
  });

  test('draws letters that the form has no font for', () async {
    final document = await _open(formPdf());
    final name = (await read(document))['person.name'];
    if (name == null) return fail('There is no name.');
    await document.setField('person.name', '日本語 Привет');
    expect(await _ink(document, name), greaterThan(0.02));
    final again = await _open(await document.save());
    expect((await again.formData())['person.name'], ['日本語 Привет']);
    expect(await _ink(again, name), greaterThan(0.02));
    // It was one change, however often it had to be tried.
    await document.undo();
    expect(document.canUndo, isFalse);
    await document.close();
    await again.close();
  });

  test('takes a drawn signature', () async {
    final document = await _open(formPdf());
    final field = (await read(document))['signed'];
    if (field == null) return fail('There is no field.');
    await document.signField('signed', [
      const [Offset(0.1, 0.9), Offset(0.5, 0.1), Offset(0.9, 0.9)],
      const [Offset(0.5, 0.5)],
    ]);
    expect(await _ink(document, field), greaterThan(0.01));
    final again = await _open(await document.save());
    expect((await read(again))['signed']?.isFilled, isTrue);
    await again.signField('signed', const []);
    expect((await read(again))['signed']?.isFilled, isFalse);
    await document.close();
    await again.close();
  });

  test('makes a filled form part of the page', () async {
    for (final rotation in const ['', '/Rotate 90']) {
      final document = await _open(formPdf(page: rotation));
      await document.setField('person.name', 'Flat fox');
      await document.addAnnotation(
        PdfAnnotationKind.highlight,
        page: 0,
        boxes: const [20, 200, 100, 220],
      );
      final before = await document.render(0, width: 400);
      final flat = await _open(await document.save(isFlat: true));
      final after = await flat.render(0, width: 400);
      expect(await flat.fields(), isEmpty);
      expect(await flat.annotations(0), isEmpty);
      expect((await flat.text(0)).text, contains('Flat fox'));
      expect(await _difference(before, after), lessThan(0.001));
      // The open document can still be changed.
      expect(await document.fields(), hasLength(7));
      expect(document.hasUnsavedChanges, isTrue);
      await document.close();
      await flat.close();
    }
  });

  for (final name in const ['locked', 'locked_aes128', 'locked_rc4']) {
    test('keeps the password of a file: $name', () async {
      final source = PdfSourceRef.file('test/fixtures/$name.pdf');
      final document = await PdfDocument.open(source, password: 'secret');
      expect((await document.formData())['name'], ['before']);
      await document.setField('name', 'nachher ß');
      await document.addAnnotation(
        PdfAnnotationKind.note,
        page: 0,
        boxes: const [10, 10, 30, 30],
        text: 'Ein Geheimnis 日本',
      );
      final saved = await document.save();
      expect(latin1.decode(saved), isNot(contains('nachher')));
      await expectLater(_open(saved), throwsA(isA<PdfException>()));
      final again = await _open(saved, 'secret');
      expect((await again.formData())['name'], ['nachher ß']);
      expect((await again.annotations(0)).single.text, 'Ein Geheimnis 日本');
      expect((await again.text(0)).text, isEmpty);
      await document.close();
      await again.close();
    });
  }

  test('writes a damaged file anew', () async {
    // Without the index, objects can only be found by looking for them.
    final text = latin1.decode(formPdf());
    final cut = latin1.encode(text.substring(0, text.indexOf('xref\n')));
    final document = await _open(cut);
    await document.setField('country', 'fi');
    final saved = await document.save();
    expect(latin1.decode(saved), contains('startxref'));
    final again = await _open(saved);
    expect((await again.formData())['country'], ['fi']);
    expect((await again.text(0)).text, 'Form');
    await document.close();
    await again.close();
  });
}

/// The mean difference of two images, from 0 to 1.
Future<double> _difference(Image a, Image b) async {
  final first = (await a.toByteData())?.buffer.asUint8List() ?? Uint8List(0);
  final second = (await b.toByteData())?.buffer.asUint8List() ?? Uint8List(0);
  expect(first.length, second.length);
  var sum = 0;
  for (var i = 0; i < first.length; i++) {
    sum += (first[i] - second[i]).abs();
  }
  a.dispose();
  b.dispose();
  return sum / first.length / 255;
}
