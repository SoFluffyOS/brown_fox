import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_builder.dart';
import 'view_tester.dart';

const int _pages = 12;

/// A document of about 4 MB, with a picture nobody can compress on each page.
Uint8List _large() {
  final noise = math.Random(1);
  final kids = [for (var i = 0; i < _pages; i++) '${3 + i * 3} 0 R'].join(' ');
  return buildPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [$kids] /Count $_pages /MediaBox [0 0 400 300] >>',
    for (var i = 0; i < _pages; i++) ...[
      '<< /Type /Page /Parent 2 0 R /Contents ${4 + i * 3} 0 R '
          '/Resources << /Font << /F << /Type /Font /Subtype /Type1 '
          '/BaseFont /Courier >> >> /XObject << /I ${5 + i * 3} 0 R >> >> >>',
      stream(
        'BT /F 20 Tf 20 240 Td (Page $i here) Tj ET '
        'q 50 0 0 50 200 100 cm /I Do Q',
      ),
      stream(
        String.fromCharCodes([
          for (var n = 0; n < 340000; n++) 65 + noise.nextInt(26),
        ]),
        '/Type /XObject /Subtype /Image /Width 680 /Height 500 '
        '/BitsPerComponent 8 /ColorSpace /DeviceGray',
      ),
    ],
  ]);
}

/// Sends the first part of a file and holds back the rest until it is told.
/// Parts that are asked for on their own come at once.
final class _SlowServer {
  _SlowServer(this.bytes);

  final Uint8List bytes;
  late final HttpServer _server;
  final Completer<void> rest = Completer();
  final List<String> parts = [];
  bool hasParts = true;

  /// Whether it breaks off instead of sending the rest.
  bool isBroken = false;
  int wholes = 0;

  Uri get url => Uri.parse('http://127.0.0.1:${_server.port}/a.pdf');

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) => unawaited(_answer(request)));
  }

  Future<void> stop() async {
    if (!rest.isCompleted) rest.complete();
    await _server.close(force: true);
  }

  Future<void> _answer(HttpRequest request) async {
    final response = request.response;
    final range = request.headers.value('range');
    if (hasParts) {
      response.headers
        ..set('accept-ranges', 'bytes')
        ..set('etag', '"one"');
    }
    if (range != null) {
      parts.add(range);
      final [from, to] = range.substring(6).split('-').map(int.parse).toList();
      response
        ..statusCode = 206
        ..contentLength = to + 1 - from
        ..headers.set('content-range', 'bytes $from-$to/${bytes.length}')
        ..add(Uint8List.sublistView(bytes, from, to + 1));
      await response.close();
      return;
    }
    wholes++;
    const first = 100000;
    if (isBroken) {
      final socket = await response.detachSocket(writeHeaders: false);
      socket
        ..write(
          'HTTP/1.1 200 OK\r\ncontent-length: ${bytes.length}\r\n'
          'accept-ranges: bytes\r\netag: "one"\r\n\r\n',
        )
        ..add(Uint8List.sublistView(bytes, 0, first));
      await socket.flush();
      await rest.future;
      socket.destroy();
      return;
    }
    response
      ..bufferOutput = false
      ..contentLength = bytes.length
      ..add(Uint8List.sublistView(bytes, 0, first));
    await response.flush();
    await rest.future;
    try {
      response.add(Uint8List.sublistView(bytes, first));
      await response.close();
    } on Exception {
      // Nobody listens any more.
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final bytes = _large();
  late _SlowServer server;
  late Directory folder;

  setUp(() async {
    HttpOverrides.global = null;
    folder = await Directory.systemTemp.createTemp('fluffy_pdf_test');
    server = _SlowServer(bytes);
    await server.start();
  });

  tearDown(() async {
    await server.stop();
    await folder.delete(recursive: true);
  });

  test('reads a large document while it is downloaded', () async {
    final document = await PdfDocument.open(PdfSourceRef.network(server.url));
    expect(document.isComplete, isFalse);
    expect(document.pageCount, _pages);
    expect((await document.text(9)).text, 'Page 9 here');
    final image = await document.render(10, width: 200);
    final early = await image.toByteData();
    image.dispose();
    final asked = server.parts.length;
    expect(asked, lessThan(8));

    // These look at all of it, so they wait.
    var isFound = false;
    final search = document.search('Page 11').toList().then((matches) {
      isFound = true;
      return matches;
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(isFound, isFalse);
    server.rest.complete();
    expect((await search).single.page, 11);
    expect(await document.save(), bytes);
    expect(document.isComplete, isTrue);

    final whole = await PdfDocument.open(PdfSourceRef.bytes(bytes));
    final late = await whole.render(10, width: 200);
    expect(
      (await late.toByteData())?.buffer.asUint8List(),
      early?.buffer.asUint8List(),
    );
    late.dispose();
    await whole.close();
    await document.close();
  });

  test('keeps the file under its name once it is complete', () async {
    final path = '${folder.path}/a.pdf';
    final source = PdfSourceRef.network(server.url, keptAt: path);
    var document = await PdfDocument.open(source);
    expect(File(path).existsSync(), isFalse);
    await document.close();
    expect(folder.listSync(), isEmpty);

    server.rest.complete();
    document = await PdfDocument.open(source);
    await document.search('Page 11').toList();
    await document.close();
    expect(File(path).readAsBytesSync(), bytes);
    expect(folder.listSync(), hasLength(1));
    document = await PdfDocument.open(source);
    expect(server.wholes, 2);
    expect((await document.text(3)).text, 'Page 3 here');
    await document.close();
  });

  test('goes on after the connection breaks', () async {
    server.isBroken = true;
    final document = await PdfDocument.open(PdfSourceRef.network(server.url));
    server.rest.complete();
    expect(await document.save(), bytes);
    expect(server.wholes, 1);
    await document.close();
  });

  test('waits for all of it if the server has no parts', () async {
    server
      ..hasParts = false
      ..rest.complete();
    final document = await PdfDocument.open(PdfSourceRef.network(server.url));
    expect(document.isComplete, isTrue);
    expect(server.parts, isEmpty);
    await document.close();
  });

  test('ends what is waiting when it is closed', () async {
    final document = await PdfDocument.open(PdfSourceRef.network(server.url));
    final search = document.search('Page 11').toList();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await document.close();
    expect(await search, isEmpty);
  });

  testWidgets('shows pages while it is downloaded', (tester) async {
    HttpOverrides.global = null;
    final controller = await showPdf(
      tester,
      (source, controller) => PdfView(
        source,
        controller: controller,
        initialPage: 7,
      ),
      source: PdfSourceRef.network(server.url),
      isReady: (controller) => controller.isReady,
    );
    expect(controller.document?.isComplete, isFalse);
    expect(controller.page, 7);
    controller.jumpToPage(2);
    await waitFor(tester, () => controller.page == 2);
    server.rest.complete();
    await waitFor(tester, () => controller.document?.isComplete ?? false);
  });
}
