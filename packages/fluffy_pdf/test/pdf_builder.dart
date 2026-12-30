import 'dart:convert';
import 'dart:typed_data';

/// Puts a small PDF file together from the bodies of its objects, numbered
/// from 1. The first one is the catalog.
Uint8List buildPdf(List<String> objects) {
  final out = StringBuffer('%PDF-1.7\n');
  final offsets = <int>[];
  for (final (i, body) in objects.indexed) {
    offsets.add(out.length);
    out.write('${i + 1} 0 obj\n$body\nendobj\n');
  }
  final start = out.length;
  out.write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
  for (final offset in offsets) {
    out.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  out.write(
    'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n'
    'startxref\n$start\n%%EOF\n',
  );
  return latin1.encode(out.toString());
}

String stream(String data, [String entries = '']) =>
    '<< /Length ${data.length} $entries >>\nstream\n$data\nendstream';

/// A document with one page of 200 by 100 points that draws [content].
Uint8List onePage(
  String content, {
  String resources = '',
  String page = '',
  List<String> more = const [],
}) => buildPdf([
  '<< /Type /Catalog /Pages 2 0 R >>',
  '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
  '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] '
      '/Contents 4 0 R /Resources << $resources >> $page >>',
  stream(content),
  ...more,
]);
