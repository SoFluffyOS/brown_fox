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
          case '/cookies':
            response.cookies
              ..add(Cookie('a', '1'))
              ..add(Cookie('b', '2')..expires = DateTime.utc(2031, 1, 5));
            response.add(text);
          case '/big':
            response.headers
              ..set(HttpHeaders.contentTypeHeader, 'application/octet-stream')
              ..set(
                HttpHeaders.contentDisposition,
                'attachment; filename="a.bin"',
              );
            response.add(List<int>.filled(300, 7));
          case '/redirect':
            response.statusCode = HttpStatus.found;
            response.headers.set(HttpHeaders.locationHeader, '/gzip');
            response.cookies.add(Cookie('hop', '1'));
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

  test('each Set-Cookie header arrives whole, dates included', () async {
    final response = await get('/cookies');
    final cookies = response?.setCookies ?? const <String>[];
    expect(cookies, hasLength(2));
    expect(cookies.first, startsWith('a=1'));
    expect(cookies.last, contains('Expires=Sun, 05 Jan 2031'));
  });

  test('redirects are followed unless the caller asks to see them', () async {
    final followed = await get('/redirect');
    expect(followed?.status, 200);
    final manual = HttpRemoteFetcher(followRedirects: false);
    addTearDown(manual.close);
    final response = await manual.fetch(
      Uri.parse('http://127.0.0.1:${server.port}/redirect'),
    );
    expect(response?.status, 302);
    expect(response?.headers['location'], '/gzip');
    expect(response?.setCookies.single, startsWith('hop=1'));
  });

  test('send gives the headers before the body is read', () async {
    final head = await fetcher.send(
      Uri.parse('http://127.0.0.1:${server.port}/big'),
    );
    expect(head?.status, 200);
    expect(head?.headers['content-disposition'], contains('a.bin'));
    expect(head?.headers['content-type'], 'application/octet-stream');
    var received = 0;
    await for (final chunk in head?.body ?? const Stream<List<int>>.empty()) {
      received += chunk.length;
    }
    expect(received, 300);
  });

  test('a body read whole is the one fetch returns', () async {
    final address = Uri.parse('http://127.0.0.1:${server.port}/gzip');
    final head = await fetcher.send(address);
    if (head == null) fail('the request failed');
    final bytes = await readRemoteBody(
      head.body,
      encoding: head.encoding,
      maxBytes: fetcher.maxBytes,
      idleTimeout: fetcher.timeout,
    );
    expect(bytes, text);
    final response = await fetcher.fetch(address);
    expect(response?.bytes, text);
    expect(response?.headers, isNot(contains('content-encoding')));
  });

  test('a body over the cap is not read whole', () async {
    final head = await fetcher.send(
      Uri.parse('http://127.0.0.1:${server.port}/big'),
    );
    if (head == null) fail('the request failed');
    final bytes = await readRemoteBody(
      head.body,
      maxBytes: 100,
      idleTimeout: fetcher.timeout,
    );
    expect(bytes, isNull);
  });
}
