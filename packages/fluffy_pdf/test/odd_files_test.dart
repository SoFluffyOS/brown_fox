import 'dart:io';
import 'dart:typed_data';

import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_builder.dart';

/// Colors of [content] at [places], in points from the top left.
Future<List<int>> _colors(
  String content,
  List<(int, int)> places, {
  String resources = '',
  List<String> more = const [],
}) => _colorsOf(onePage(content, resources: resources, more: more), places);

Future<List<int>> _colorsOf(Uint8List file, List<(int, int)> places) async {
  final document = await PdfDocument.open(
    PdfSourceRef.bytes(file),
  );
  addTearDown(document.close);
  final image = await document.render(0, width: 200);
  addTearDown(image.dispose);
  final data = await image.toByteData();
  return [
    for (final (x, y) in places)
      switch (data?.getUint32((y * image.width + x) * 4)) {
        null => 0,
        final rgba => rgba >> 8,
      },
  ];
}

const _white = 0xFFFFFF;
const _red = 0xFF0000;
const _blue = 0x0000FF;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('opens encrypted files that keep the pages in a stream', () async {
    final document = await PdfDocument.open(
      PdfSourceRef.bytes(
        File(
          'test/fixtures/files/encrypted_object_streams.pdf',
        ).readAsBytesSync(),
      ),
    );
    addTearDown(document.close);
    expect(document.pageCount, 1);
  });

  test('a mesh without bits does not hang', () async {
    final colors = await _colors(
      '/S sh 1 0 0 rg 0 0 50 50 re f',
      [(10, 90)],
      resources:
          '/Shading << /S << /ShadingType 4 /ColorSpace /DeviceGray '
          '/BitsPerFlag 0 /BitsPerCoordinate 0 /BitsPerComponent 0 '
          '/Decode [0 1 0 1 0 1] >> >>',
    );
    expect(colors, [_red]);
  });

  test('a gradient that does not extend ends', () async {
    final colors = await _colors(
      '/S sh',
      [(20, 50), (100, 50), (180, 50)],
      resources:
          '/Shading << /S << /ShadingType 2 /ColorSpace /DeviceRGB '
          '/Coords [50 0 150 0] /Function << /FunctionType 2 /Domain [0 1] '
          '/C0 [1 0 0] /C1 [1 0 0] /N 1 >> >> >>',
    );
    expect(colors, [_white, _red, _white]);
  });

  test('shapes without a height are lines', () async {
    final document = await PdfDocument.open(
      PdfSourceRef.bytes(onePage('0 g 0 50 200 0 re f')),
    );
    addTearDown(document.close);
    final image = await document.render(0, width: 200);
    addTearDown(image.dispose);
    final data = await image.toByteData();
    final darkest = [
      for (var y = 46; y < 54; y++) data?.getUint8((y * 200 + 100) * 4) ?? 255,
    ].reduce((a, b) => a < b ? a : b);
    expect(darkest, lessThan(200));
  });

  test('blending starts from nothing, not from white paper', () async {
    // The difference to white would be cyan.
    final colors = await _colors(
      '/G gs 1 0 0 rg 0 0 100 100 re f',
      [(50, 50), (150, 50)],
      resources: '/ExtGState << /G << /BM /Difference >> >>',
    );
    expect(colors, [_red, _white]);
  });

  test('a form cannot restore the state of its page', () async {
    final file = buildPdf([
      '<< /Type /Catalog /Pages 2 0 R >>',
      '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] /Contents 4 0 R '
          '/Resources << /XObject << /X 5 0 R >> >> >>',
      stream('/X Do'),
      stream(
        'Q 1 0 0 rg 0 0 20 20 re f',
        '/Subtype /Form /BBox [0 0 20 20] /Matrix [1 0 0 1 100 50]',
      ),
    ]);
    expect(await _colorsOf(file, [(110, 40), (10, 90)]), [_red, _white]);
  });

  test('expressions decide about layers', () async {
    final file = buildPdf([
      '<< /Type /Catalog /Pages 2 0 R /OCProperties << /OCGs [6 0 R 7 0 R] '
          '/D << /OFF [7 0 R] >> >> >>',
      '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] /Contents 4 0 R '
          '/Resources << /Properties << '
          '/A << /Type /OCMD /VE [/And 6 0 R [/Not 7 0 R]] >> '
          '/B << /Type /OCMD /VE [/Not 6 0 R] >> >> >> >>',
      stream(
        '1 0 0 rg /OC /A BDC 0 0 50 100 re f EMC '
        '/OC /B BDC 100 0 50 100 re f EMC',
      ),
      'null',
      '<< /Type /OCG /Name (on) >>',
      '<< /Type /OCG /Name (off) >>',
    ]);
    expect(await _colorsOf(file, [(20, 50), (120, 50)]), [_red, _white]);
  });

  test('fields without an appearance show their value', () async {
    final file = buildPdf([
      '<< /Type /Catalog /Pages 2 0 R /AcroForm << /Fields [4 0 R] >> >>',
      '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] '
          '/Annots [4 0 R] >>',
      '<< /Subtype /Widget /FT /Tx /Rect [20 20 180 60] /V (IIIIIIIIIIIII) '
          '/DA (/Helv 30 Tf 1 0 0 rg) /MK << /BG [0 0 1] >> >>',
    ]);
    final document = await PdfDocument.open(
      PdfSourceRef.bytes(file),
    );
    addTearDown(document.close);
    final image = await document.render(0, width: 200);
    addTearDown(image.dispose);
    final data = await image.toByteData();
    int at(int x, int y) => (data?.getUint32((y * 200 + x) * 4) ?? 0) >> 8;
    expect(at(175, 42), _blue);
    expect([for (var x = 22; x < 60; x++) at(x, 60)], contains(_red));
  });

  test('ticks boxes that come without a drawing', () async {
    final file = buildPdf([
      '<< /Type /Catalog /Pages 2 0 R >>',
      '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] /Annots ['
          '<< /Subtype /Widget /FT /Btn /Rect [0 0 100 100] /AS /Yes '
          '/Ff 32768 >> '
          '<< /Subtype /Widget /FT /Btn /Rect [100 0 200 100] /AS /Off >>'
          '] >>',
    ]);
    expect(await _colorsOf(file, [(50, 50), (150, 50)]), [0, _white]);
  });

  test('transfer functions change what is drawn', () async {
    const inverse = '<< /FunctionType 2 /Domain [0 1] /N 1 /C0 [1] /C1 [0] >>';
    final colors = await _colors(
      '/Inverse gs 1 0 0 rg 0 0 50 100 re f '
      'q 50 0 0 100 50 0 cm BI /W 1 /H 1 /CS /RGB /BPC 8 /F /AHx ID '
      'ff0000> EI Q '
      '/Pattern cs /Cells scn 100 0 50 100 re f '
      '/Plain gs 1 0 0 rg 150 0 50 100 re f',
      [(25, 50), (75, 50), (125, 50), (175, 50)],
      resources:
          '/ExtGState << /Inverse << /TR $inverse >> '
          '/Plain << /TR $inverse /TR2 /Default >> >> '
          '/Pattern << /Cells 5 0 R >>',
      more: [
        stream(
          '1 0 0 rg 0 0 10 10 re f',
          '/PatternType 1 /PaintType 1 /TilingType 1 /BBox [0 0 10 10] '
              '/XStep 10 /YStep 10 /Resources << >>',
        ),
      ],
    );
    expect(colors, [0x00FFFF, 0x00FFFF, 0x00FFFF, 0xFF0000]);
  });

  test('a mask can be turned around', () async {
    final colors = await _colors(
      '/Masked gs 0 g 0 0 200 100 re f',
      [(50, 50), (150, 50)],
      resources:
          '/ExtGState << /Masked << /SMask << /S /Luminosity /G 5 0 R '
          '/TR << /FunctionType 2 /Domain [0 1] /N 1 /C0 [1] /C1 [0] >> '
          '>> >> >>',
      more: [
        stream(
          '1 g 0 0 100 100 re f',
          '/Type /XObject /Subtype /Form /BBox [0 0 200 100] '
              '/Group << /S /Transparency /CS /DeviceGray >>',
        ),
      ],
    );
    expect(colors, [_white, 0]);
  });

  test('an empty mask of opacities hides everything', () async {
    final colors = await _colors(
      '/Masked gs 0 g 0 0 200 100 re f',
      [(50, 50)],
      resources:
          '/ExtGState << /Masked << /SMask << /S /Alpha /G 5 0 R >> >> >>',
      more: [
        stream(
          ' ',
          '/Type /XObject /Subtype /Form /BBox [0 0 200 100] '
              '/Group << /S /Transparency /CS /DeviceGray >>',
        ),
      ],
    );
    expect(colors, [_white]);
  });

  test('leaves out pictures it cannot read', () async {
    final colors = await _colors(
      'q 200 0 0 100 0 0 cm /X Do Q',
      [(50, 50)],
      resources: '/XObject << /X 5 0 R >>',
      more: [
        stream(
          'xxx',
          '/Subtype /Image /Width 1 /Height 1 /BitsPerComponent 8 '
              '/ColorSpace /DeviceRGB /Filter /NewDecode',
        ),
      ],
    );
    expect(colors, [_white]);
  });

  test('skips what comes before a JPEG', () async {
    final photo = File('test/fixtures/jpeg/gray.jpg').readAsBytesSync();
    final data = [10, ...photo].map((byte) {
      return byte.toRadixString(16).padLeft(2, '0');
    }).join();
    final colors = await _colors(
      'q 200 0 0 100 0 0 cm /X Do Q',
      [(100, 50)],
      resources: '/XObject << /X 5 0 R >>',
      more: [
        stream(
          '$data>',
          '/Subtype /Image /Width 1 /Height 1 /BitsPerComponent 8 '
              '/ColorSpace /DeviceGray /Filter [/ASCIIHexDecode /DCTDecode]',
        ),
      ],
    );
    expect(colors, isNot([_white]));
  });

  test('an image that cannot be decoded leaves the rest', () async {
    final colors = await _colors(
      'q 100 0 0 100 0 0 cm BI /W 9 /H 9 /BPC 8 /CS /RGB /F /AHx '
      'ID zz> EI Q 1 0 0 rg 100 0 100 100 re f',
      [(150, 50)],
    );
    expect(colors, [_red]);
  });

  test('a dash can start before the line does', () async {
    // Ten on, ten off, moved five to the right.
    final colors = await _colors(
      '1 0 0 RG 20 w [10 10] -5 d 0 50 m 200 50 l S',
      [(2, 50), (10, 50), (20, 50), (30, 50)],
    );
    expect(colors, [_white, _red, _white, _red]);
  });

  test('an image that a tiny page enlarges keeps its edges', () async {
    const pixels = 'BI /W 2 /H 1 /BPC 8 /CS /RGB /F /AHx ID ff00000000ff> EI';
    final file = buildPdf([
      '<< /Type /Catalog /Pages 2 0 R >>',
      '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 2 1] /Contents 4 0 R >>',
      stream('2 0 0 1 0 0 cm $pixels'),
    ]);
    expect(await _colorsOf(file, [(95, 50), (105, 50)]), [_red, _blue]);
  });

  test('the file can say that a JPEG is not in YCbCr', () async {
    final photo = File('test/fixtures/jpeg/full.jpg').readAsBytesSync();
    final data = photo.map((byte) {
      return byte.toRadixString(16).padLeft(2, '0');
    }).join();
    Future<List<int>> draw(int transform) => _colors(
      'q 200 0 0 100 0 0 cm /X Do Q',
      [(40, 50), (100, 50), (160, 50)],
      resources: '/XObject << /X 5 0 R >>',
      more: [
        stream(
          '$data>',
          '/Subtype /Image /Width 1 /Height 1 /BitsPerComponent 8 '
              '/ColorSpace /DeviceRGB /Filter [/ASCIIHexDecode /DCTDecode] '
              '/DecodeParms [null << /ColorTransform $transform >>]',
        ),
      ],
    );
    expect(await draw(0), isNot(await draw(1)));
  });

  test('vertical text moves as far as its font says', () async {
    final document = await PdfDocument.open(
      PdfSourceRef.bytes(
        onePage(
          'BT /F 10 Tf 100 90 Td <004100420043> Tj ET',
          resources: '/Font << /F 5 0 R >>',
          more: [
            '<< /Type /Font /Subtype /Type0 /BaseFont /Mincho '
                '/Encoding /Identity-V /ToUnicode /Identity-V '
                '/DescendantFonts [6 0 R] >>',
            '<< /Type /Font /Subtype /CIDFontType0 /BaseFont /Mincho '
                '/CIDSystemInfo << /Registry (Adobe) /Ordering (Japan1) '
                '/Supplement 5 >> /DW2 [880 -1500] /W2 [66 [-3000 200 880]] '
                '>>',
          ],
        ),
      ),
    );
    addTearDown(document.close);
    final page = await document.text(0);
    expect(page.text, startsWith('A'));
    final at = [
      for (final letter in 'ABC'.split('')) page.text.indexOf(letter),
    ];
    final tops = [for (final i in at) page.boxes[i * 4 + 1]];
    final lefts = [for (final i in at) page.boxes[i * 4]];
    expect(tops[1] - tops[0], closeTo(15, 0.01));
    expect(tops[2] - tops[1], closeTo(30, 0.01));
    expect(lefts[1] - lefts[0], closeTo(3, 0.01));
    expect(lefts[2] - lefts[0], closeTo(0, 0.01));
  });
}
