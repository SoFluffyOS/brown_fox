import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview_turbo/lumide_html_preview_turbo.dart';

RemoteStream streamOf(
  Stream<List<int>> body, {
  int maxBytes = 1024,
  Duration idle = const Duration(milliseconds: 80),
}) => RemoteStream(
  status: 200,
  url: 'https://a.test/',
  body: body,
  headers: const {'content-type': 'text/plain', 'content-encoding': 'identity'},
  maxBytes: maxBytes,
  idleTimeout: idle,
);

void main() {
  testWidgets('reads a whole body inside a test with a fake clock', (
    tester,
  ) async {
    final response = await streamOf(
      Stream.value(Uint8List.fromList([1, 2, 3])),
    ).readAll();
    expect(response?.bytes, [1, 2, 3]);
    expect(response?.headers, containsPair('content-type', 'text/plain'));
    expect(response?.headers, isNot(contains('content-encoding')));
  });

  test('chunks are joined', () async {
    final response = await streamOf(
      Stream.fromIterable([
        [1, 2],
        [3],
      ]),
    ).readAll();
    expect(response?.bytes, [1, 2, 3]);
  });

  test('a body over the cap gives up', () async {
    final response = await streamOf(
      Stream.fromIterable([List<int>.filled(800, 1), List<int>.filled(800, 1)]),
    ).readAll();
    expect(response, isNull);
  });

  test(
    'a stalled body gives up, a slow one that keeps moving does not',
    () async {
      final stalled = StreamController<List<int>>();
      expect(await streamOf(stalled.stream).readAll(), isNull);
      final slow = StreamController<List<int>>();
      final pending = streamOf(slow.stream).readAll();
      for (var i = 0; i < 4; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        slow.add([i]);
      }
      await slow.close();
      expect((await pending)?.bytes, [0, 1, 2, 3]);
    },
  );

  test('an error in the body gives up', () async {
    final body = Stream<List<int>>.error(const FormatException('boom'));
    expect(await streamOf(body).readAll(), isNull);
  });
}
