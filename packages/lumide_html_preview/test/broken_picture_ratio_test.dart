import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

final class _Missing implements RemoteFetcher {
  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async => RemoteResponse(status: 404, bytes: Uint8List(0), url: '$url');
}

// A picture that did not load, laid out as a block, takes the height its
// width and aspect-ratio give, whatever it shows (headless Chrome; the
// figures of ahmadshadeed's guide, display: block with aspect-ratio: 4/3,
// stood 0px tall where Chrome has 131).
void main() {
  testWidgets('a block picture that did not load keeps its aspect ratio', (
    tester,
  ) async {
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: 'https://site.example/',
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: _Missing(),
      sharedImages: SharedImages(),
    );
    addTearDown(session.dispose);
    const styles = {
      'a': '',
      'b': 'aspect-ratio:4/3',
      'c': 'aspect-ratio:4/3;width:100px',
      'd': 'aspect-ratio:2;max-width:100%;height:auto',
    };
    session.reload(
      '<!DOCTYPE html><body style="margin:0">'
      '${[for (final MapEntry(:key, :value) in styles.entries) '<div style="width:200px"><img id="$key" src="$key.png" alt="" style="display:block;$value"></div>'].join()}'
      '</body>',
    );
    final document = session.document..pump(800, 600);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    document.pump(800, 600);
    List<double> size(String id) {
      final node = document.byId(id);
      return [document.layout.width(node), document.layout.height(node)];
    }

    expect(size('a'), [200, 0]);
    expect(size('b'), [200, 150]);
    expect(size('c'), [100, 75]);
    expect(size('d'), [200, 100]);
  });
}
