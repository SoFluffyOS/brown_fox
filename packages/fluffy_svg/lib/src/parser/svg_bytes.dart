import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_svg/src/parser/svg_utf16.dart';
import 'package:fluffy_svg/src/widgets/svg_io.dart';

/// The text of SVG [bytes]: UTF-8, a byte order mark dropped, gzip (an
/// `.svgz`) unpacked; UTF-16 after its byte order mark, as Chrome reads
/// it.
String decodeSvgBytes(Uint8List bytes) {
  final unpacked = switch (isGzip(bytes)) {
    true => gunzipSvg(bytes),
    false => bytes,
  };
  if (decodeUtf16Bytes(unpacked) case final text?) return text;
  final text = utf8.decode(unpacked, allowMalformed: true);
  return switch (text.startsWith('﻿')) {
    true => text.substring(1),
    false => text,
  };
}

/// Whether [bytes] start as a gzip stream does.
bool isGzip(Uint8List bytes) =>
    bytes.length > 2 && bytes[0] == 0x1F && bytes[1] == 0x8B;

/// Whether [bytes] of the media type [mimeType] (empty when unknown) hold
/// an SVG document rather than a bitmap: the type says so, or, without a
/// bitmap type, the text starts with markup, as Chrome sniffs a resource
/// sent with no type.
bool looksLikeSvg(String mimeType, Uint8List bytes) {
  final type = mimeType.toLowerCase();
  if (type.contains('svg')) return true;
  if (type.startsWith('image/')) return false;
  if (isGzip(bytes)) return true;
  for (final byte in bytes.take(256)) {
    if (byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D) {
      continue;
    }
    if (byte == 0xEF || byte == 0xBB || byte == 0xBF) continue;
    return byte == 0x3C;
  }
  return false;
}
