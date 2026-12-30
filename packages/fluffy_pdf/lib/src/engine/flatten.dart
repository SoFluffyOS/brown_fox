import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/document/page_tree.dart';
import 'package:fluffy_pdf/src/edit/document_edits.dart';
import 'package:fluffy_pdf/src/edit/object_writer.dart';
import 'package:fluffy_pdf/src/engine/annotations.dart';
import 'package:fluffy_pdf/src/engine/field_appearance.dart';
import 'package:fluffy_pdf/src/engine/page_marks.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';

/// Makes the fields and annotations part of what the pages draw, so that they
/// can no longer be changed.
///
/// [openStates] says how many states the content of a page leaves open.
void flatten(
  DocumentEdits edits,
  PageTree pages,
  FieldFonts fonts,
  int Function(PdfPageNode page) openStates,
) {
  final catalog = pages.file.trailer.raw('Root');
  final form = pages.file.catalog.dict('AcroForm');
  for (var index = 0; index < pages.length; index++) {
    _flattenPage(edits, pages, index, form, fonts, openStates);
  }
  if (catalog is PdfRef) edits.update(catalog.number, {'AcroForm': null});
}

void _flattenPage(
  DocumentEdits edits,
  PageTree pages,
  int index,
  PdfDict? form,
  FieldFonts fonts,
  int Function(PdfPageNode page) openStates,
) {
  final file = pages.file;
  final numbers = annotationNumbers(pages, index);
  final page = pages[index];
  final own = pages.numberOf(index);
  if (numbers.isEmpty || page == null || own <= 0) return;
  final kept = <PdfRef>[];
  final looks = <String, PdfRef>{};
  final content = StringBuffer();
  for (final number in numbers) {
    final item = file.object(number);
    if (item is! PdfDict) continue;
    final flags = item.integer('F') ?? 0;
    final rect = item.numbers('Rect');
    final kind = item.name('Subtype');
    final isWidget = kind == 'Widget';
    if (kind == 'Popup' || flags & (hiddenFlag | noViewFlag) != 0) continue;
    if (rect == null || rect.length < 4) continue;
    final look =
        annotationAppearance(item) ??
        switch (isWidget) {
          true => fieldAppearance(
            item,
            form,
            (rect[2] - rect[0]).abs(),
            (rect[3] - rect[1]).abs(),
            fonts: fonts,
          ),
          false => null,
        };
    final place = switch (look) {
      null => null,
      _ => _placement(look.dict, rect),
    };
    if (look == null || place == null) {
      // An empty field leaves nothing behind.
      if (!isWidget) kept.add(PdfRef(number, file.generationOf(number)));
      continue;
    }
    final name = 'Flat${looks.length}';
    looks[name] = switch (look.id) {
      0 => addStream(edits, look),
      final id => PdfRef(id, file.generationOf(id)),
    };
    content.write('q ${place.map(formatNumber).join(' ')} cm /$name Do Q\n');
  }
  final resources = page.resources;
  // Whatever the page did to its coordinates is undone first.
  final close = '\nQ' * (1 + openStates(page));
  final bytes = latin1.encode('$close\n$content');
  PdfRef part(List<int> data) => edits.add(
    PdfStream(PdfDict(const {}, file), () => Uint8List.fromList(data)),
  );
  final old = switch (page.dict.raw('Contents')) {
    final PdfRef ref => switch (file.resolve(ref)) {
      final List<Object?> list => list,
      null => const <Object?>[],
      _ => [ref],
    },
    final List<Object?> list => list,
    _ => const <Object?>[],
  };
  edits.update(own, {
    'Annots': switch (kept.isEmpty) {
      true => null,
      false => kept,
    },
    'Contents': [part('q\n'.codeUnits), ...old, part(bytes)],
    'Resources': PdfDict({
      ...resources.entries,
      'XObject': PdfDict({
        ...?resources.dict('XObject')?.entries,
        ...looks,
      }, file),
    }, file),
  });
  pages.forget(index);
}

/// The matrix that puts the box of [look] into [rect].
List<double>? _placement(PdfDict look, List<double> rect) {
  final box = look.numbers('BBox');
  if (box == null || box.length < 4) return null;
  final [a, b, c, d, e, f] = switch (look.numbers('Matrix')) {
    final matrix? when matrix.length == 6 => matrix,
    _ => const [1.0, 0.0, 0.0, 1.0, 0.0, 0.0],
  };
  final xs = <double>[];
  final ys = <double>[];
  for (final (x, y) in [
    (box[0], box[1]),
    (box[2], box[1]),
    (box[0], box[3]),
    (box[2], box[3]),
  ]) {
    xs.add(a * x + c * y + e);
    ys.add(b * x + d * y + f);
  }
  final left = xs.reduce(math.min);
  final bottom = ys.reduce(math.min);
  final width = xs.reduce(math.max) - left;
  final height = ys.reduce(math.max) - bottom;
  if (width <= 0 || height <= 0) return null;
  final scaleX = (rect[2] - rect[0]).abs() / width;
  final scaleY = (rect[3] - rect[1]).abs() / height;
  return [
    scaleX,
    0,
    0,
    scaleY,
    math.min(rect[0], rect[2]) - left * scaleX,
    math.min(rect[1], rect[3]) - bottom * scaleY,
  ];
}
