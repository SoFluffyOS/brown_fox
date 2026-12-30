import 'dart:typed_data';

import 'pdf_builder.dart';

String _look(String name, String content) =>
    stream(content, '/Type /XObject /Subtype /Form /BBox [0 0 20 20]');

/// A page of 400 by 300 points with one field of each kind.
Uint8List formPdf({String page = ''}) {
  String field(String entries, String rect) =>
      '<< /Type /Annot /Subtype /Widget /P 3 0 R /F 4 /Rect [$rect] '
      '$entries >>';
  return buildPdf([
    '<< /Type /Catalog /Pages 2 0 R /AcroForm << /DA (/Helv 0 Tf 0 g) '
        '/DR << /Font << /Helv 5 0 R >> >> /Fields [6 0 R 8 0 R 11 0 R '
        '14 0 R 15 0 R 16 0 R 17 0 R] >> >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 300] /Contents 4 0 R '
        '/Resources << /Font << /Helv 5 0 R >> >> $page '
        '/Annots [7 0 R 8 0 R 12 0 R 13 0 R 14 0 R 15 0 R 16 0 R 17 0 R] >>',
    stream('BT /Helv 12 Tf 20 280 Td (Form) Tj ET'),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica '
        '/Encoding /WinAnsiEncoding >>',
    // A group with one text field.
    '<< /T (person) /Kids [7 0 R] >>',
    field('/Parent 6 0 R /FT /Tx /T (name) /TU (Your name)', '20 240 180 260'),
    field(
      '/FT /Btn /T (agree) /V /Off /AS /Off '
          '/AP << /N << /On 9 0 R /Off 10 0 R >> >>',
      '200 240 220 260',
    ),
    _look('On', '0 0 20 20 re f'),
    _look('Off', '0 0 20 20 re S'),
    '<< /FT /Btn /T (color) /Ff 49152 /Kids [12 0 R 13 0 R] >>',
    field(
      '/Parent 11 0 R /AS /Off /AP << /N << /red 9 0 R /Off 10 0 R >> >>',
      '240 240 260 260',
    ),
    field(
      '/Parent 11 0 R /AS /Off /AP << /N << /blue 9 0 R /Off 10 0 R >> >>',
      '270 240 290 260',
    ),
    field(
      '/FT /Ch /T (country) /Ff 131072 /Opt [[(fi) (Finland)] '
          '[(jp) (Japan)]]',
      '20 200 180 220',
    ),
    field(
      '/FT /Ch /T (pets) /Ff 2097152 /Opt [(cat) (dog) (fox)]',
      '200 160 380 220',
    ),
    field('/FT /Tx /T (story) /Ff 4096 /DV (Once)', '20 100 180 180'),
    field('/FT /Sig /T (signed)', '200 100 380 140'),
  ]);
}
