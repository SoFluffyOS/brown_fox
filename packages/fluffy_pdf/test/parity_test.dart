import 'dart:typed_data';

import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:fluffy_pdf/src/fonts/encodings.dart';
import 'package:fluffy_pdf/src/graphics/function.dart';
import 'package:fluffy_pdf/src/image/image_data.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_builder.dart';

const _white = 0xFFFFFF;
const _black = 0x000000;
const _red = 0xFF0000;
const _lime = 0x00FF00;
const _blue = 0x0000FF;

final class _Drawn {
  _Drawn(this.width, this.height, this._data);

  final int width;
  final int height;
  final ByteData _data;

  int at(int x, int y) => _data.getUint32((y * width + x) * 4) >> 8;

  /// How many pixels between the corners are dark.
  int dark(int left, int top, int right, int bottom) {
    var count = 0;
    for (var y = top; y < bottom; y++) {
      for (var x = left; x < right; x++) {
        if (at(x, y) & 255 < 128) count++;
      }
    }
    return count;
  }
}

Future<_Drawn> _draw(Uint8List file, {int width = 200}) async {
  final document = await PdfDocument.open(PdfSourceRef.bytes(file));
  addTearDown(document.close);
  final image = await document.render(0, width: width);
  addTearDown(image.dispose);
  final data = await image.toByteData();
  if (data == null) throw StateError('No pixels');
  return _Drawn(image.width, image.height, data);
}

const _stripes = '/Pattern << /P 5 0 R >> /ColorSpace << /CS [/Pattern] >>';
final _stripesCell = stream(
  '1 0 0 rg 0 0 10 20 re f 0 0 1 rg 10 0 10 20 re f',
  '/Type /Pattern /PatternType 1 /PaintType 1 /TilingType 1 '
      '/BBox [0 0 20 20] /XStep 20 /YStep 20 /Resources << >>',
);

Uint8List _form(
  String fields, {
  String form = '',
  List<String> more = const [],
}) => buildPdf([
  '<< /Type /Catalog /Pages 2 0 R /AcroForm << /Fields [] $form >> >>',
  '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
  '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] '
      '/Annots [$fields] >>',
  ...more,
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('thin lines are a pixel wide and as dark as others', () async {
    final page = await _draw(onePage('0.01 w 0 50.5 m 200 50.5 l S'));
    expect(page.at(100, 49), _black);
    expect(page.at(100, 47), _white);
  });

  test('thin lines do not grow with a stretched pen', () async {
    final page = await _draw(
      onePage('q 100 0 0 0.01 0 0 cm 0.001 w 1 1000 m 1 9000 l S Q'),
    );
    expect(page.dark(90, 50, 110, 51), inInclusiveRange(1, 2));
  });

  test('strokes are drawn through a pattern', () async {
    final page = await _draw(
      onePage(
        '/CS CS /P SCN 20 w 0 50 m 200 50 l S',
        resources: _stripes,
        more: [_stripesCell],
      ),
    );
    expect([page.at(5, 50), page.at(15, 50)], [_red, _blue]);
    expect(page.at(5, 80), _white);
  });

  test('an empty clip only hides what it is for', () async {
    final page = await _draw(
      onePage(
        'q 0 0 0 0 re W n 1 0 0 rg 0 0 200 100 re f Q '
        '0 0 1 rg 0 0 100 100 re f',
      ),
    );
    expect([page.at(50, 50), page.at(150, 50)], [_blue, _white]);
  });

  test('filling nothing with a pattern does not hide the rest', () async {
    final page = await _draw(
      onePage(
        '/CS cs /P scn 0 0 0 0 re f 0 0 1 rg 0 0 100 100 re f',
        resources: _stripes,
        more: [_stripesCell],
      ),
    );
    expect(page.at(50, 50), _blue);
  });

  test('a clip that a form leaves behind is not used', () async {
    final page = await _draw(
      onePage(
        '/F Do 1 0 0 rg 0 0 50 100 re f 0 0 1 rg 50 0 150 100 re f',
        resources: '/XObject << /F 5 0 R >>',
        more: [
          stream('W', '/Type /XObject /Subtype /Form /BBox [0 0 9 9]'),
        ],
      ),
    );
    expect(page.at(150, 50), _blue);
  });

  test('clips of the page do not cut its annotations', () async {
    final page = await _draw(
      onePage(
        '0 0 10 10 re W n',
        page:
            '/Annots [<< /Subtype /Square /Rect [50 20 150 80] /IC [1 0 0] '
            '/BS << /W 0 >> >>]',
      ),
    );
    expect(page.at(100, 50), _red);
  });

  test('notes without a picture still show', () async {
    final page = await _draw(
      onePage(
        '',
        page: '/Annots [<< /Subtype /Text /Rect [50 50 50 50] >>]',
      ),
    );
    expect(page.at(60, 36), 0xFFFF00);
    expect(page.at(60, 80), _white);
  });

  test('gradients keep the edges of stitched functions sharp', () async {
    String flat(String color) =>
        '<< /FunctionType 2 /Domain [0 1] /N 1 /C0 [$color] /C1 [$color] >>';
    final inner =
        '<< /FunctionType 3 /Domain [0 1] /Bounds [0.3] /Encode [0 1 0 1] '
        '/Functions [${flat('1 0 0')} ${flat('0 1 0')}] >>';
    final page = await _draw(
      onePage(
        '/S sh',
        resources:
            '/Shading << /S << /ShadingType 2 /ColorSpace /DeviceRGB '
            '/Coords [0 0 200 0] /Function << /FunctionType 3 /Domain [0 1] '
            '/Bounds [0.5] /Encode [0 1 0 1] '
            '/Functions [$inner ${flat('0 0 1')}] >> >> >>',
      ),
    );
    expect(
      [page.at(28, 50), page.at(32, 50), page.at(98, 50), page.at(102, 50)],
      [_red, _lime, _lime, _blue],
    );
  });

  test('programs that leave too little give nothing', () {
    final function = PdfFunction.parse(
      PdfStream(
        PdfDict({
          'FunctionType': 4,
          'Domain': [0, 1],
          'Range': [0, 1, 0, 1, 0, 1],
        }, const _NoFile()),
        () => Uint8List.fromList('{ }'.codeUnits),
      ),
    );
    expect(function?.call([1]), [0, 0, 0]);
  });

  test('a gradient needs a function of one number', () async {
    final page = await _draw(
      onePage(
        '/S sh',
        resources:
            '/Shading << /S << /ShadingType 2 /ColorSpace /DeviceGray '
            '/Coords [0 0 200 0] /Function << /FunctionType 2 /N 1 '
            '/Domain [0 1 0 1] >> >> >>',
      ),
    );
    expect(page.at(100, 50), _white);
  });

  test('images that are blended with a color already', () async {
    // White at half opacity over green, which is what `/Matte` says.
    final page = await _draw(
      onePage(
        '100 0 0 100 0 0 cm /I Do',
        resources: '/XObject << /I 5 0 R >>',
        more: [
          stream(
            '80FF80>',
            '/Subtype /Image /Width 1 /Height 1 /BitsPerComponent 8 '
                '/ColorSpace /DeviceRGB /Filter /ASCIIHexDecode /SMask 6 0 R',
          ),
          stream(
            '80>',
            '/Subtype /Image /Width 1 /Height 1 /BitsPerComponent 8 '
                '/ColorSpace /DeviceGray /Filter /ASCIIHexDecode '
                '/Matte [0 1 0]',
          ),
        ],
      ),
    );
    expect(page.at(50, 50), _white);
  });

  test('large photos fit into an image', () {
    expect(fittingEighths(40000, 512, 8), 1);
    expect(fittingEighths(16000, 512, 8), 4);
    expect(fittingEighths(4000, 3000, 8), 8);
  });

  test('groups that are not for the screen are hidden', () async {
    final page = await _draw(
      buildPdf([
        '<< /Type /Catalog /Pages 2 0 R /OCProperties << /OCGs [5 0 R] '
            '/D << >> >> >>',
        '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] '
            '/Contents 4 0 R /Resources << /Properties << /A 5 0 R >> >> >>',
        stream('/OC /A BDC 0 0 200 100 re f EMC'),
        '<< /Type /OCG /Name (a) /Usage << /View << /ViewState /OFF >> >> >>',
      ]),
    );
    expect(page.at(100, 50), _white);
  });

  test('numbers of glyphs become letters', () {
    expect(glyphsOfFont('ArialMT')[0x10C], 'ě');
    expect(glyphsOfFont('Arial,Bold')[0x23A], 'А');
    expect(glyphsOfFont('Calibri')[4], 'A');
    expect(glyphsOfFont('ArialBlack')[227], 'ł');
    expect(glyphsOfFont('TrebuchetMS')[36], 'A');
  });

  test('spaces without a name still take room', () async {
    String font(String encoding) =>
        '/Font << /F << /Type /Font /Subtype /Type1 /BaseFont /Helvetica '
        '/Encoding << /Differences [$encoding] >> >> >>';
    const content = 'BT /F 40 Tf 10 30 Td (I  I) Tj ET';
    final named = await _draw(
      onePage(content, resources: font('32 /space')),
    );
    final unnamed = await _draw(
      onePage(content, resources: font('32 /.notdef')),
    );
    int right(_Drawn page) => [
      for (var x = 0; x < 200; x++)
        if (page.dark(x, 30, x + 1, 80) > 0) x,
    ].last;
    expect(right(unnamed), right(named));
  });

  test('fields place their text', () async {
    String field(String rest) =>
        '<< /Subtype /Widget /FT /Tx /Rect [0 0 200 100] /V (II) '
        '/DA (/Helv 40 Tf 0 g) $rest >>';
    final left = await _draw(_form(field('')));
    final middle = await _draw(_form(field('/Q 1')));
    final right = await _draw(_form(field('/Q 2')));
    final comb = await _draw(_form(field('/Ff 16777216 /MaxLen 2')));
    List<bool> places(_Drawn page) => [
      for (var x = 0; x < 200; x += 40) page.dark(x, 0, x + 40, 100) > 0,
    ];
    expect(places(left), [true, false, false, false, false]);
    expect(places(middle), [false, false, true, false, false]);
    expect(places(right), [false, false, false, false, true]);
    expect(places(comb), [false, true, false, true, false]);
  });

  test('fields show their value when their looks are outdated', () async {
    Future<_Drawn> draw(String form) => _draw(
      _form(
        '<< /Subtype /Widget /FT /Tx /Rect [0 0 200 100] /V (I) '
        '/DA (/Helv 40 Tf 0 g) /AP << /N 4 0 R >> >>',
        form: form,
        more: [
          stream(
            'BT /F 40 Tf 150 30 Td (M) Tj ET',
            '/Subtype /Form /BBox [0 0 200 100] /Resources << /Font << /F << '
                '/Type /Font /Subtype /Type1 /BaseFont /Helvetica >> >> >>',
          ),
        ],
      ),
    );
    final kept = await draw('');
    final renewed = await draw('/NeedAppearances true');
    expect(kept.dark(100, 0, 200, 100), greaterThan(0));
    expect(renewed.dark(100, 0, 200, 100), 0);
    expect(renewed.dark(0, 0, 50, 100), greaterThan(0));
  });
}

final class _NoFile implements PdfResolver {
  const _NoFile();

  @override
  Object? resolve(Object? value) => value;
}
