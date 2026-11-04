import 'dart:typed_data';

/// Files cannot be read here.
Future<Uint8List> readSvgFile(String path) =>
    Future.error(UnsupportedError('SVG files cannot be read on this platform'));

/// URLs cannot be fetched here without a client.
Future<Uint8List> fetchSvg(String url, Map<String, String> headers) =>
    Future.error(UnsupportedError('SVG URLs cannot be fetched here'));

/// Gzip is not unpacked here.
Uint8List gunzipSvg(Uint8List bytes) => bytes;
