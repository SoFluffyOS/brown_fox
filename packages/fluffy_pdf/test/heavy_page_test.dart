import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/engine/engine_client.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/engine/pdf_engine_core.dart';
import 'package:fluffy_pdf/src/raster/page_rasterizer.dart';
import 'package:fluffy_pdf/src/syntax/source.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_builder.dart';

Uint8List _heavy() {
  final random = math.Random(1);
  final content = StringBuffer('q 5 5 190 90 re W n 0.4 w\n');
  for (var i = 0; i < 3000; i++) {
    int x() => random.nextInt(200);
    int y() => random.nextInt(100);
    content
      ..writeln('${x()} ${y()} m ${x()} ${y()} ${x()} ${y()} ${x()} ${y()} c S')
      ..writeln('0.${x()} 0.${y()} 0.5 rg ${x()} ${y()} 9 7 re f');
  }
  content.write('Q 1 0 0 rg 0 0 3 3 re f');
  return onePage(content.toString());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a heavy page drawn in strips is the page drawn at once', () async {
    final bytes = _heavy();
    final client = EngineClient.instance;
    final document = await client.open((
      path: null,
      bytes: bytes,
      password: '',
      firstPage: 0,
      viewWidth: 400,
      paper: 0xFFFFFFFF,
      part: 0,
    ));
    addTearDown(() => client.close(document.handle));
    final first = document.first;
    if (first is! PageContent) throw StateError('$first');
    expect((first.isHeavy, first.isDrawnByEngine), (true, true));
    final ticket = first.raster;
    if (ticket == null) throw StateError('nothing was drawn');
    final strips = await client.pixels(ticket, Uint8List.fromList);

    final page = EngineDocument(
      MemorySource(bytes),
      StandardFonts(),
      const [],
    ).page(0, 2);
    if (page is! PageContent) throw StateError('$page');
    final whole = PageRasterizer().draw(
      page.ops,
      page.sprites,
      2,
      0,
      0,
      400,
      200,
      0xFFFFFFFF,
    );
    expect(strips.length, whole.length);
    var different = 0;
    for (var i = 0; i < whole.length; i++) {
      if ((strips[i] - whole[i]).abs() > 2) different++;
    }
    expect(different, lessThan(whole.length ~/ 1000));
  });
}
