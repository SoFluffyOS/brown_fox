import 'dart:io';

import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

import 'view_tester.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late HttpServer server;
  late Directory folder;
  var requests = <HttpRequest>[];

  setUp(() async {
    HttpOverrides.global = null;
    requests = [];
    folder = await Directory.systemTemp.createTemp('fluffy_pdf_test');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      requests.add(request);
      if (request.uri.path != '/guide.pdf') {
        request.response.statusCode = 404;
      } else {
        final bytes = fourPages();
        request.response
          ..contentLength = bytes.length
          ..add(bytes);
      }
      await request.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await folder.delete(recursive: true);
  });

  Uri at(String path) => Uri.parse('http://127.0.0.1:${server.port}$path');

  test('opens a document from an address', () async {
    final shares = <double?>[];
    final document = await PdfDocument.open(
      PdfSourceRef.network(at('/guide.pdf'), headers: const {'X-Key': 'fox'}),
      onProgress: shares.add,
    );
    expect(document.pageCount, 4);
    expect((await document.text(3)).text, 'Page 3 here');
    expect(requests.single.headers.value('X-Key'), 'fox');
    expect(shares.last, 1);
    await document.close();
  });

  test('keeps the file where it was told to', () async {
    final path = '${folder.path}/kept/guide.pdf';
    final source = PdfSourceRef.network(at('/guide.pdf'), keptAt: path);
    for (var i = 0; i < 2; i++) {
      final document = await PdfDocument.open(source);
      expect(document.pageCount, 4);
      await document.close();
    }
    expect(requests, hasLength(1));
    expect(File(path).existsSync(), isTrue);
  });

  test('says when there is no such document', () async {
    await expectLater(
      PdfDocument.open(PdfSourceRef.network(at('/other.pdf'))),
      throwsA(
        isA<PdfException>()
            .having((e) => e.error, 'error', PdfError.network)
            .having((e) => e.message, 'message', contains('404')),
      ),
    );
    final port = server.port;
    await server.close(force: true);
    await expectLater(
      PdfDocument.open(
        PdfSourceRef.network(Uri.parse('http://127.0.0.1:$port/guide.pdf')),
      ),
      throwsA(isA<PdfException>()),
    );
  });
}
