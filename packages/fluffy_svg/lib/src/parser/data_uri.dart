import 'dart:convert';
import 'dart:typed_data';

final RegExp _space = RegExp(r'\s');

/// The media type and bytes of a `data:` URL, read as leniently as Chrome
/// reads one: white space in base64 is skipped, and unencoded `<`, `#` and
/// spaces in text are taken as written. `null` when it is not one.
({String mimeType, Uint8List bytes})? parseDataUri(String url) {
  final text = url.trim();
  if (!text.toLowerCase().startsWith('data:')) return null;
  final comma = text.indexOf(',');
  if (comma < 0) return null;
  final header = text.substring(5, comma).toLowerCase();
  final body = text.substring(comma + 1);
  final parts = header.split(';');
  final mimeType = switch (parts.first.trim()) {
    '' => 'text/plain',
    final type => type,
  };
  final bytes = _percentDecoded(body);
  if (parts.any((part) => part.trim() == 'base64')) {
    final clean = latin1.decode(bytes).replaceAll(_space, '');
    final padded = clean.padRight((clean.length + 3) ~/ 4 * 4, '=');
    try {
      return (mimeType: mimeType, bytes: base64.decode(padded));
    } on FormatException {
      return null;
    }
  }
  return (mimeType: mimeType, bytes: bytes);
}

/// The bytes of [text] with its percent escapes decoded, each to the byte it
/// names, as Chrome decodes them: an escape that names no byte stays as
/// written, and so do the characters around them, in UTF-8. A `%` left in
/// base64 is no base64, and the URL shows no picture.
Uint8List _percentDecoded(String text) {
  final bytes = BytesBuilder(copy: false);
  var written = 0;
  for (var index = 0; index + 2 < text.length; index++) {
    if (text.codeUnitAt(index) != 0x25) continue;
    final high = _hexValue(text.codeUnitAt(index + 1));
    final low = _hexValue(text.codeUnitAt(index + 2));
    if (high < 0 || low < 0) continue;
    bytes
      ..add(utf8.encode(text.substring(written, index)))
      ..addByte(high * 16 + low);
    written = index + 3;
    index += 2;
  }
  bytes.add(utf8.encode(text.substring(written)));
  return bytes.takeBytes();
}

/// The value of the hex digit [unit], or -1 when it is none.
int _hexValue(int unit) => switch (unit) {
  >= 0x30 && <= 0x39 => unit - 0x30,
  >= 0x41 && <= 0x46 => unit - 0x37,
  >= 0x61 && <= 0x66 => unit - 0x57,
  _ => -1,
};
