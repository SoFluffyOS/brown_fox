import 'dart:io';
import 'dart:typed_data';

import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:fluffy_pdf/src/fonts/character_maps.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_builder.dart';

CharacterMaps _load(CharacterCollection collection) => CharacterMaps()
  ..add(
    collection,
    File('assets/cmaps/${collection.ordering}.bin').readAsBytesSync(),
  );

String _read(CharacterCollection collection, String name, List<int> bytes) {
  final maps = _load(collection);
  final map = maps.map(collection, name);
  if (map == null) return 'no $name';
  final data = Uint8List.fromList(bytes);
  final text = StringBuffer();
  for (var at = 0; at < data.length;) {
    final size = map.codeLength(data, at);
    var code = 0;
    for (var n = 0; n < size; n++) {
      code = code * 256 + data[at + n];
    }
    text.write(maps.text(collection, map.cid(code)));
    at += size;
  }
  return text.toString();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reads the encodings of each language', () {
    const gb1 = CharacterCollection.gb1;
    const cns1 = CharacterCollection.cns1;
    const japan1 = CharacterCollection.japan1;
    const korea1 = CharacterCollection.korea1;
    expect(_read(gb1, 'GBK-EUC-H', [0x41, 0xD6, 0xD0, 0xCE, 0xC4]), 'A中文');
    expect(_read(cns1, 'ETen-B5-H', [0x31, 0xA4, 0xA4, 0xA4, 0xE5]), '1中文');
    expect(
      _read(japan1, '90ms-RKSJ-H', [0x93, 0xFA, 0x96, 0x7B, 0x37]),
      '日本7',
    );
    expect(_read(japan1, 'UniJIS-UTF16-H', [0x65, 0xE5]), '日');
    expect(_read(korea1, 'KSCms-UHC-H', [0xC7, 0xD1, 0xB1, 0xDB]), '한글');
  });

  test('vertical maps change only some characters', () {
    final maps = _load(CharacterCollection.japan1);
    final across = maps.map(CharacterCollection.japan1, 'H');
    final down = maps.map(CharacterCollection.japan1, 'V');
    expect((across?.isVertical, down?.isVertical), (false, true));
    // A letter stays, a full stop moves to another corner.
    expect(down?.cid(0x3021), across?.cid(0x3021));
    expect(down?.cid(0x2123), isNot(across?.cid(0x2123)));
  });

  test('knows which collection a map belongs to', () {
    expect(CharacterCollection.ofMap('EUC-H'), CharacterCollection.japan1);
    expect(CharacterCollection.ofMap('KSC-EUC-H'), CharacterCollection.korea1);
    expect(CharacterCollection.ofMap('Identity-H'), isNull);
  });

  test('loads the maps when a document needs them', () async {
    final document = await PdfDocument.open(
      PdfSourceRef.bytes(
        onePage(
          'BT /F 12 Tf 10 50 Td <93FA967B8CEA> Tj ET',
          resources:
              '/Font << /F << /Type /Font /Subtype /Type0 '
              '/BaseFont /Ryumin-Light /Encoding /90ms-RKSJ-H '
              '/DescendantFonts [<< /Type /Font /Subtype /CIDFontType0 '
              '/BaseFont /Ryumin-Light /CIDSystemInfo << /Registry (Adobe) '
              '/Ordering (Japan1) /Supplement 2 >> >>] >> >>',
        ),
      ),
    );
    addTearDown(document.close);
    expect((await document.text(0)).text, '日本語');
    final image = await document.render(0, width: 200);
    addTearDown(image.dispose);
    expect(image.width, 200);
  });
}
