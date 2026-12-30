import 'dart:typed_data';

import 'package:fluffy_pdf/src/document/pdf_exception.dart';
import 'package:fluffy_pdf/src/download/web_reply.dart';

Never _fail() => throw const PdfException(
  PdfError.network,
  'This platform cannot download files.',
);

final class WebClient {
  Future<WebReply> get(Uri url, Map<String, String> headers) => _fail();

  void close() {}
}

final class DownloadStore {
  static bool isKept(String path) => false;

  static Future<DownloadStore> open(int total, String? keptAt) => _fail();

  String? get path => null;

  Uint8List? get bytes => null;

  Future<void> write(int at, Uint8List bytes) => _fail();

  Future<void> finish() => _fail();

  Future<void> discard() => _fail();
}
