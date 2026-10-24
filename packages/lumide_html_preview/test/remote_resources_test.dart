import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

/// Answers every address with [size] bytes, or with a 404 for `missing`.
final class _SizedFetcher implements RemoteFetcher {
  _SizedFetcher(this.size);

  final int size;
  final Map<String, int> calls = {};

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    final address = url.toString();
    calls[address] = (calls[address] ?? 0) + 1;
    final missing = address.contains('missing');
    return RemoteResponse(
      status: switch (missing) {
        true => 404,
        false => 200,
      },
      bytes: Uint8List(size),
      url: address,
    );
  }
}

void main() {
  test('arrived files stay under the byte budget, the least read first '
      'to go', () async {
    final fetcher = _SizedFetcher(400);
    final files = RemoteResources(
      fetcher: fetcher,
      onArrived: (_, _) {},
      maxKeptBytes: 1000,
    );
    for (final name in ['a', 'b', 'c', 'd']) {
      await files.fetch('https://x.test/$name.png', destination: 'image');
    }
    expect(files.keptBytes, lessThanOrEqualTo(1000));
    expect(files.bytesIfDone('https://x.test/a.png'), isNull);
    expect(files.bytesIfDone('https://x.test/d.png'), isNotNull);
    expect(files.isSettled('https://x.test/a.png'), isTrue);
    expect(files.requestedCount, files.arrivedCount);
  });

  test('a dropped file is downloaded again when the page reads it', () async {
    final fetcher = _SizedFetcher(600);
    final files = RemoteResources(
      fetcher: fetcher,
      onArrived: (_, _) {},
      maxKeptBytes: 1000,
    );
    await files.fetch('https://x.test/a.js', destination: 'script');
    await files.fetch('https://x.test/b.js', destination: 'script');
    final again = await files.fetch('https://x.test/a.js');
    expect(again, hasLength(600));
    expect(fetcher.calls['https://x.test/a.js'], 2);
    expect(files.requestedCount, files.arrivedCount);
  });

  test('stylesheets stay while the page does', () async {
    final fetcher = _SizedFetcher(600);
    final files = RemoteResources(
      fetcher: fetcher,
      onArrived: (_, _) {},
      maxKeptBytes: 1000,
    );
    await files.fetch('https://x.test/a.css', destination: 'style');
    await files.fetch('https://x.test/b.css', destination: 'style');
    await files.fetch('https://x.test/c.png', destination: 'image');
    expect(files.textIfDone('https://x.test/a.css'), isNotNull);
    expect(files.textIfDone('https://x.test/b.css'), isNotNull);
    expect(files.bytesIfDone('https://x.test/c.png'), isNull);
  });

  test('a stylesheet is decoded once while the page reads it', () async {
    final files = RemoteResources(
      fetcher: _SizedFetcher(64),
      onArrived: (_, _) {},
    );
    await files.fetch('https://x.test/a.css', destination: 'style');
    final first = files.textIfDone('https://x.test/a.css');
    expect(first, hasLength(64));
    expect(identical(files.textIfDone('https://x.test/a.css'), first), isTrue);
    files.beginPage();
    expect(files.textIfDone('https://x.test/a.css'), isNull);
  });

  test('a failed file is not asked for again', () async {
    final fetcher = _SizedFetcher(10);
    final files = RemoteResources(fetcher: fetcher, onArrived: (_, _) {});
    expect(await files.fetch('https://x.test/missing.css'), isNull);
    files.request('https://x.test/missing.css');
    expect(await files.fetch('https://x.test/missing.css'), isNull);
    expect(fetcher.calls['https://x.test/missing.css'], 1);
    expect(files.isSettled('https://x.test/missing.css'), isTrue);
  });

  test('a new page lets go of what the last one fetched', () async {
    final fetcher = _SizedFetcher(100);
    final files = RemoteResources(fetcher: fetcher, onArrived: (_, _) {});
    await files.fetch('https://x.test/a.png', destination: 'image');
    files.seed('https://x.test/next.html', Uint8List(5));
    files.beginPage();
    expect(files.keptBytes, 5);
    expect(files.bytesIfDone('https://x.test/a.png'), isNull);
    expect(files.bytesIfDone('https://x.test/next.html'), hasLength(5));
    expect(files.requestedCount, files.arrivedCount);
  });
}
