import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_page_extras/fluffy_page_extras.dart';
import 'package:fluffy_page_extras/src/compression/compression.dart';
import 'package:test/test.dart';

Uint8List _text(String text) => Uint8List.fromList(utf8.encode(text));

/// Streams settle on timers and microtasks, so the test runs the page and
/// advances the clock until the script stores its answer.
String evalAsync(String body) {
  final dom = DomHarness(
    '<html></html>',
    extensions: const [PageExtrasExtension()],
  );
  dom.runtime.runScript('(async () => { $body })().then(v => { result = v });');
  for (var step = 0; step < 20; step++) {
    dom.advance(10);
  }
  return dom.show('result');
}

void main() {
  // Produced with Python's gzip and zlib so the decoder is checked against
  // another implementation, dynamic Huffman blocks included.
  final text = '${'hello world ' * 40}tail';
  const gzipFixture =
      'H4sIAAAAAAAA/8tIzcnJVyjPL8pJUcgYZQ87dkliZg4AGqzv6OQBAAA=';
  const zlibFixture = 'eNrLSM3JyVcozy/KSVHIGGUPO3ZJYmYOAJa6tQs=';
  const rawFixture = 'y0jNyclXKM8vyklRyBhlDzt2SWJmDgA=';

  group('codecs', () {
    test('decode what Python produced', () {
      expect(
        utf8.decode(decompressBytes('gzip', base64.decode(gzipFixture))),
        text,
      );
      expect(
        utf8.decode(decompressBytes('deflate', base64.decode(zlibFixture))),
        text,
      );
      expect(
        utf8.decode(decompressBytes('deflate-raw', base64.decode(rawFixture))),
        text,
      );
    });

    test('round trip every format over awkward inputs', () {
      final samples = <Uint8List>[
        Uint8List(0),
        _text('a'),
        _text('abc' * 1000),
        Uint8List.fromList(List<int>.generate(70000, (i) => (i * 7919) % 251)),
        Uint8List.fromList(List<int>.generate(300000, (i) => (i * i) % 256)),
      ];
      for (final sample in samples) {
        for (final format in compressionFormats) {
          final packed = compressBytes(format, sample);
          expect(
            decompressBytes(format, packed),
            sample,
            reason: '$format ${sample.length}',
          );
        }
      }
    });

    test(
      'repetitive text shrinks and gzip carries its magic and checksums',
      () {
        final data = _text('the quick brown fox ' * 200);
        final packed = compressBytes('gzip', data);
        expect(packed.length, lessThan(data.length ~/ 5));
        expect(packed.sublist(0, 3), [0x1F, 0x8B, 8]);
        expect(compressBytes('deflate', data).sublist(0, 2), [0x78, 0x9C]);
      },
    );

    test('corrupt input is reported', () {
      final packed = compressBytes('gzip', _text('payload payload'));
      final broken = Uint8List.fromList(packed)..[packed.length - 6] ^= 0xFF;
      expect(
        () => decompressBytes('gzip', broken),
        throwsA(isA<InflateException>()),
      );
      expect(
        () => decompressBytes('gzip', _text('not gzip at all, sorry')),
        throwsA(isA<InflateException>()),
      );
      expect(
        () => decompressBytes('deflate', packed.sublist(0, 12)),
        throwsA(isA<InflateException>()),
      );
    });

    test('concatenated gzip members decode to concatenated data', () {
      final both = Uint8List.fromList([
        ...compressBytes('gzip', _text('one ')),
        ...compressBytes('gzip', _text('two')),
      ]);
      expect(utf8.decode(decompressBytes('gzip', both)), 'one two');
    });
  });

  group('streams', () {
    test('CompressionStream then DecompressionStream restores the text', () {
      expect(
        evalAsync('''
          const input = new TextEncoder().encode('hello hello hello hello');
          const cs = new CompressionStream('gzip');
          const writer = cs.writable.getWriter();
          writer.write(input); writer.close();
          const packed = new Uint8Array(await new Response(cs.readable).arrayBuffer());
          const ds = new DecompressionStream('gzip');
          const back = ds.writable.getWriter();
          back.write(packed); back.close();
          return [packed[0], packed[1], await new Response(ds.readable).text(), Object.prototype.toString.call(cs), cs instanceof TransformStream].join('|');
        '''),
        "'31|139|hello hello hello hello|[object CompressionStream]|true'",
      );
    });

    test('pipeThrough works from a Blob stream', () {
      expect(
        evalAsync('''
          const blob = new Blob(['abc'.repeat(500)]);
          const packed = blob.stream().pipeThrough(new CompressionStream('deflate'));
          const bytes = new Uint8Array(await new Response(packed).arrayBuffer());
          const text = await new Response(new Blob([bytes]).stream().pipeThrough(new DecompressionStream('deflate'))).text();
          return [bytes[0], bytes.length < 100, text.length].join();
        '''),
        "'120,true,1500'",
      );
    });

    test('a corrupt stream rejects the read', () {
      expect(
        evalAsync('''
          const ds = new DecompressionStream('gzip');
          const w = ds.writable.getWriter();
          w.write(new Uint8Array([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20])).catch(() => {});
          w.close().catch(() => {});
          try { await new Response(ds.readable).text(); return 'read'; } catch (e) { return e.name; }
        '''),
        "'TypeError'",
      );
    });

    test('unknown formats and non-binary chunks are TypeErrors', () {
      expect(
        evalAsync('''
          const out = [];
          try { new CompressionStream('brotli') } catch (e) { out.push(e.name) }
          try { new DecompressionStream() } catch (e) { out.push(e.name) }
          const cs = new CompressionStream('gzip');
          try { await cs.writable.getWriter().write('text') } catch (e) { out.push(e.name) }
          return out.join();
        '''),
        "'TypeError,TypeError,TypeError'",
      );
    });

    test('a Response wraps any ReadableStream', () {
      expect(
        evalAsync('''
          const rs = new ReadableStream({ start(c) { c.enqueue(new TextEncoder().encode('ab')); c.enqueue(new TextEncoder().encode('cd')); c.close() } });
          const res = new Response(rs);
          return [res.body === rs, await res.text(), res.bodyUsed].join();
        '''),
        "'true,abcd,true'",
      );
    });
  });
}
