import 'dart:io';
import 'dart:typed_data';

import 'package:lumide_html_preview/src/fonts/brotli_decoder.dart';

/// What the fetcher announces it can decode.
const acceptedEncodings = 'gzip, deflate, br';

/// Undoes the `Content-Encoding` of a response body. [encoding] is the header
/// value, possibly several codings in the order they were applied. Returns
/// `null` when a coding is unknown or the data is corrupt.
Uint8List? decodeContentEncoding(Uint8List bytes, String? encoding) {
  final codings = (encoding ?? '')
      .toLowerCase()
      .split(',')
      .map((coding) => coding.trim())
      .where((coding) => coding.isNotEmpty && coding != 'identity')
      .toList()
      .reversed;
  var body = bytes;
  for (final coding in codings) {
    try {
      body = switch (coding) {
        'gzip' || 'x-gzip' => Uint8List.fromList(gzip.decode(body)),
        'deflate' => _inflate(body),
        'br' => brotliDecode(body),
        _ => throw FormatException('unknown coding $coding'),
      };
    } on FormatException {
      return null;
    } on BrotliException {
      return null;
    }
  }
  return body;
}

/// `deflate` should be a zlib stream, but some servers send the raw one.
Uint8List _inflate(Uint8List body) {
  try {
    return Uint8List.fromList(zlib.decode(body));
  } on FormatException {
    return Uint8List.fromList(ZLibDecoder(raw: true).convert(body));
  }
}
