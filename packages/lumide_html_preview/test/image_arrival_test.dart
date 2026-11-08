import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview/src/canvas/png_encoder.dart';
import 'package:path/path.dart' as p;

Uint8List _png(int width, int height) {
  final rgba = Uint8List(width * height * 4);
  for (var index = 0; index < rgba.length; index += 4) {
    rgba[index] = 200;
    rgba[index + 3] = 255;
  }
  return encodePng(rgba, width, height);
}

final class _Fetcher implements RemoteFetcher {
  _Fetcher(this.files);

  final Map<String, Uint8List> files;
  final List<String> requested = [];
  final Map<String, Completer<void>> gates = {};

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    final address = url.toString();
    requested.add(address);
    final gate = gates[address];
    if (gate != null) await gate.future;
    final bytes = files[address];
    return RemoteResponse(
      status: bytes == null ? 404 : 200,
      bytes: bytes ?? Uint8List(0),
      url: address,
    );
  }
}

Future<void> _wait(WidgetTester tester, [int milliseconds = 150]) async {
  await tester.runAsync(
    () => Future<void>.delayed(Duration(milliseconds: milliseconds)),
  );
}

void main() {
  group('a picture that arrives after the page', () {
    late PreviewSession session;
    late _Fetcher fetcher;

    tearDown(() => session.dispose());

    testWidgets('lays out its own box again and nothing else', (tester) async {
      fetcher = _Fetcher({'https://site.example/a.png': _png(40, 20)});
      final gate = fetcher.gates['https://site.example/a.png'] = Completer();
      session =
          PreviewSession(
            sources: FileSystemSources(),
            host: RecordingPreviewHost(),
            entryPath: 'https://site.example/',
            fonts: FontResolver(
              sansSerif: 'Ahem',
              monospace: 'Ahem',
              serif: 'Ahem',
            ),
            remote: fetcher,
            sharedImages: SharedImages(),
          )..reload(
            '<p id="before">before</p><img id="pic" src="a.png">'
            '<p id="after">after</p>',
          );
      final document = session.document..pump(400, 300);
      final picture = document.byId('pic');
      expect(document.layout.width(picture), 0);
      final epoch = document.layout.store.epoch;
      final afterTop = document.layout.y(document.byId('after'));
      gate.complete();
      await _wait(tester);
      expect(document.layout.store.epoch, epoch);
      expect(document.arena.pipelineDirtyMask & DirtyFlags.layout, isNot(0));
      document.pump(400, 300);
      expect(document.layout.width(picture), 40);
      expect(document.layout.height(picture), 20);
      expect(document.layout.y(document.byId('after')), afterTop + 20);
    });

    testWidgets(
      'a picture with a size of its own leaves the rest of the page alone',
      (
        tester,
      ) async {
        fetcher = _Fetcher({'https://site.example/a.png': _png(40, 20)});
        final gate = fetcher.gates['https://site.example/a.png'] = Completer();
        session = PreviewSession(
          sources: FileSystemSources(),
          host: RecordingPreviewHost(),
          entryPath: 'https://site.example/',
          fonts: FontResolver(
            sansSerif: 'Ahem',
            monospace: 'Ahem',
            serif: 'Ahem',
          ),
          remote: fetcher,
          sharedImages: SharedImages(),
        )..reload('<img id="pic" src="a.png" width="40" height="20">');
        final document = session.document..pump(400, 300);
        final picture = document.byId('pic');
        final laidOut = document.layoutMicros;
        gate.complete();
        await _wait(tester);
        document.pump(400, 300);
        expect(document.layout.width(picture), 40);
        // Only the box was visited, never the whole page.
        expect(document.layoutMicros - laidOut, lessThan(2000));
      },
    );

    testWidgets('a picture in a box of a set size is only painted again, '
        'not laid out with the line it sits in', (tester) async {
      fetcher = _Fetcher({
        'https://site.example/a.png': _png(40, 20),
        'https://site.example/b.png': _png(10, 10),
      });
      final gate = fetcher.gates['https://site.example/a.png'] = Completer();
      session =
          PreviewSession(
            sources: FileSystemSources(),
            host: RecordingPreviewHost(),
            entryPath: 'https://site.example/',
            fonts: FontResolver(
              sansSerif: 'Ahem',
              monospace: 'Ahem',
              serif: 'Ahem',
            ),
            remote: fetcher,
            sharedImages: SharedImages(),
          )..reload(
            '<p>${'<img src="b.png" width="10" height="10"> ' * 50}'
            '<img id="pic" src="a.png" width="40" height="20"></p>',
          );
      final document = session.document..pump(400, 300);
      // The other pictures come first.
      await _wait(tester);
      document.pump(400, 300);
      final laidOut = document.layout.blocksLaidOut;
      gate.complete();
      await _wait(tester);
      expect(document.arena.pipelineDirtyMask & DirtyFlags.layout, 0);
      expect(document.arena.pipelineDirtyMask & DirtyFlags.paint, isNot(0));
      document.pump(400, 300);
      expect(document.layout.blocksLaidOut, laidOut);
      expect(document.layout.width(document.byId('pic')), 40);
    });

    testWidgets('a picture of a set size in a flex row is laid out again, '
        'as the least width it may shrink to follows its own proportions', (
      tester,
    ) async {
      // Twice as tall as wide: held 60px tall it may shrink to 30px, as
      // Chrome lets it.
      fetcher = _Fetcher({'https://site.example/a.png': _png(20, 40)});
      final gate = fetcher.gates['https://site.example/a.png'] = Completer();
      session =
          PreviewSession(
            sources: FileSystemSources(),
            host: RecordingPreviewHost(),
            entryPath: 'https://site.example/',
            fonts: FontResolver(
              sansSerif: 'Ahem',
              monospace: 'Ahem',
              serif: 'Ahem',
            ),
            remote: fetcher,
            sharedImages: SharedImages(),
          )..reload(
            '<div style="display:flex;width:100px">'
            '<img id="pic" src="a.png" style="width:120px;height:60px">'
            '<div style="width:400px;height:10px"></div></div>',
          );
      final document = session.document..pump(400, 300);
      gate.complete();
      await _wait(tester);
      document.pump(400, 300);
      expect(document.layout.width(document.byId('pic')), 30);
    });

    testWidgets('a picture that fails puts its alt text in place', (
      tester,
    ) async {
      fetcher = _Fetcher({});
      session = PreviewSession(
        sources: FileSystemSources(),
        host: RecordingPreviewHost(),
        entryPath: 'https://site.example/',
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
        remote: fetcher,
        sharedImages: SharedImages(),
      )..reload('<img id="pic" src="gone.png" alt="missing">');
      final document = session.document..pump(400, 300);
      await _wait(tester);
      expect(document.arena.pipelineDirtyMask & DirtyFlags.layout, isNot(0));
    });
  });

  group('decoded pictures', () {
    testWidgets('a large file is decoded smaller but keeps its natural size', (
      tester,
    ) async {
      final fetcher = _Fetcher({
        'https://site.example/big.png': _png(300, 200),
      });
      final remote = RemoteResources(
        fetcher: fetcher,
        onArrived: (url, destination) {},
      );
      final images = PreviewImages(
        sources: FileSystemSources(),
        resolver: PathResolver(p.join('/tmp', 'index.html')),
        onLoaded: () {},
        remote: remote,
        remoteUrlOf: (source) => 'https://site.example/$source',
        maxDecodedSide: 100,
        shared: SharedImages(),
      );
      addTearDown(images.dispose);
      await tester.runAsync(() => images.whenLoaded('big.png'));
      final decoded = images.imageForUrl('big.png');
      expect(decoded?.width, 100);
      expect(decoded?.height, closeTo(67, 1));
      expect(images.decodedBytes, 100 * (decoded?.height ?? 0) * 4);
    });

    testWidgets('two pages on one address decode and fetch it once', (
      tester,
    ) async {
      final fetcher = _Fetcher({'https://site.example/logo.png': _png(30, 30)});
      final shared = SharedImages();
      PreviewImages open() => PreviewImages(
        sources: FileSystemSources(),
        resolver: PathResolver(p.join('/tmp', 'index.html')),
        onLoaded: () {},
        remote: RemoteResources(
          fetcher: fetcher,
          onArrived: (url, destination) {},
        ),
        remoteUrlOf: (source) => 'https://site.example/$source',
        shared: shared,
      );
      final first = open();
      final second = open();
      await tester.runAsync(() => first.whenLoaded('logo.png'));
      await tester.runAsync(() => second.whenLoaded('logo.png'));
      expect(fetcher.requested, ['https://site.example/logo.png']);
      expect(shared.length, 1);
      expect(shared.bytes, 30 * 30 * 4);
      final fromFirst = first.imageForUrl('logo.png');
      first.dispose();
      // The second page's copy outlives the first page's.
      expect(second.imageForUrl('logo.png')?.width, 30);
      expect(fromFirst, isNotNull);
      second.dispose();
      shared.clear();
    });

    testWidgets('pictures another page decoded are taken as boxes ask', (
      tester,
    ) async {
      final files = {
        for (var index = 0; index < 20; index++)
          'https://site.example/p$index.png': _png(8, 8),
      };
      final fetcher = _Fetcher(files);
      final shared = SharedImages();
      PreviewImages open() => PreviewImages(
        sources: FileSystemSources(),
        resolver: PathResolver(p.join('/tmp', 'index.html')),
        onLoaded: () {},
        remote: RemoteResources(
          fetcher: fetcher,
          onArrived: (url, destination) {},
        ),
        remoteUrlOf: (source) => 'https://site.example/$source',
        shared: shared,
      );
      final first = open();
      for (var index = 0; index < 20; index++) {
        await tester.runAsync(() => first.whenLoaded('p$index.png'));
      }
      expect(shared.length, 20);
      final second = open();
      for (var index = 0; index < 20; index++) {
        second.preload('p$index.png');
      }
      expect(second.decodedBytes, 0);
      expect(second.imageForUrl('p3.png')?.width, 8);
      expect(second.naturalSizeForUrl('p3.png'), const ui.Size(8, 8));
      expect(second.decodedBytes, 8 * 8 * 4);
      expect(fetcher.requested.length, 20);
      first.dispose();
      second.dispose();
      shared.clear();
    });

    test('the shared cache drops the oldest picture past its budget', () async {
      final shared = SharedImages(maxBytes: 3 * 10 * 10 * 4);
      final images = <ui.Image>[];
      Future<ui.Image> make() async {
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder).drawRect(
          const ui.Rect.fromLTWH(0, 0, 10, 10),
          ui.Paint(),
        );
        return recorder.endRecording().toImage(10, 10);
      }

      for (var index = 0; index < 4; index++) {
        final image = await make();
        images.add(image);
        shared.put('u$index', image, const ui.Size(10, 10));
      }
      expect(shared.length, 3);
      expect(shared.take('u0'), isNull);
      expect(shared.take('u3'), isNotNull);
      shared.clear();
      for (final image in images) {
        image.dispose();
      }
    });
  });
}
