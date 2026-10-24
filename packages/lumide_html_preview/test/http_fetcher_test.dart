import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

void main() {
  late HttpServer server;
  late HttpRemoteFetcher fetcher;
  late List<String> acceptEncodings;
  final text = utf8.encode('<p>${'héllo wörld ' * 50}</p>');
  final brotli = File('test/fixtures/brotli/page.q5.br').readAsBytesSync();
  final brotliText = File('test/fixtures/brotli/page.txt').readAsBytesSync();

  setUp(() async {
    HttpOverrides.global = null;
    acceptEncodings = [];
    fetcher = HttpRemoteFetcher();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    unawaited(
      server.forEach((request) {
        acceptEncodings.add(
          request.headers.value(HttpHeaders.acceptEncodingHeader) ?? '',
        );
        final response = request.response;
        switch (request.uri.path) {
          case '/gzip':
            response.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
            response.add(gzip.encode(text));
          case '/deflate':
            response.headers.set(HttpHeaders.contentEncodingHeader, 'deflate');
            response.add(zlib.encode(text));
          case '/raw-deflate':
            response.headers.set(HttpHeaders.contentEncodingHeader, 'deflate');
            response.add(ZLibEncoder(raw: true).convert(text));
          case '/br':
            response.headers.set(HttpHeaders.contentEncodingHeader, 'br');
            response.add(brotli);
          case '/unknown':
            response.headers.set(HttpHeaders.contentEncodingHeader, 'zstd');
            response.add(text);
          default:
            response.add(text);
        }
        response.close();
      }),
    );
  });

  tearDown(() async {
    fetcher.close();
    await server.close(force: true);
  });

  Future<RemoteResponse?> get(String path) =>
      fetcher.fetch(Uri.parse('http://127.0.0.1:${server.port}$path'));

  test('gzip, deflate and raw deflate bodies are unpacked', () async {
    for (final path in const ['/gzip', '/deflate', '/raw-deflate']) {
      final response = await get(path);
      expect(response?.bytes, text, reason: path);
      expect(response?.headers, isNot(contains('content-encoding')));
    }
  });

  test('a brotli body is decoded', () async {
    final response = await get('/br');
    expect(response?.bytes, Uint8List.fromList(brotliText));
  });

  test('the request announces every coding it can decode', () async {
    await get('/plain');
    expect(acceptEncodings.single, contains('br'));
    expect(acceptEncodings.single, contains('gzip'));
    expect(acceptEncodings.single, contains('deflate'));
  });

  test('a coding it does not know is a failed request', () async {
    expect(await get('/unknown'), isNull);
  });
}
