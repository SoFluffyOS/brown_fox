import 'dart:convert';
import 'dart:typed_data';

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
  if (parts.any((part) => part.trim() == 'base64')) {
    final clean = _percentDecoded(
      body.replaceAll(RegExp(r'\s'), ''),
    ).replaceAll(RegExp(r'\s'), '');
    final padded = clean.padRight((clean.length + 3) ~/ 4 * 4, '=');
    try {
      return (mimeType: mimeType, bytes: base64.decode(padded));
    } on FormatException {
      return null;
    }
  }
  final String decoded;
  try {
    decoded = Uri.decodeFull(body);
  } on ArgumentError {
    return (mimeType: mimeType, bytes: Uint8List.fromList(utf8.encode(body)));
  }
  return (mimeType: mimeType, bytes: Uint8List.fromList(utf8.encode(decoded)));
}

/// [text] with its percent escapes decoded, or as written when one is
/// broken: its `%` is then no base64 and the URL shows no picture.
String _percentDecoded(String text) {
  try {
    return Uri.decodeComponent(text);
  } on ArgumentError {
    return text;
  }
}
