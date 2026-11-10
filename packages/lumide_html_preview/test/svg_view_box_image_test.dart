import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

final class _Fetcher implements RemoteFetcher {
  _Fetcher(this.files);

  final Map<String, Uint8List> files;

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    final address = url.toString();
    final bytes = files[address];
    return RemoteResponse(
      status: bytes == null ? 404 : 200,
      bytes: bytes ?? Uint8List(0),
      url: address,
    );
  }
}

Uint8List _svg(String attributes) => Uint8List.fromList(
  utf8.encode(
    '<svg xmlns="http://www.w3.org/2000/svg" $attributes>'
    '<rect width="48" height="24"/></svg>',
  ),
);

// An SVG picture whose root gives a viewBox but no width or height has no
// natural size, only the viewBox's ratio, as Chrome sizes it: in flow it
// takes the width there is, its height from that ratio, in a flex row as
// in a block; shrink-wrapped it asks for no room; a `width` attribute
// gives it a width. One whose root gives its size keeps it (go's case
// study logos, 48 by 48 here where Chrome makes them 64 by 64 in their
// flex column; probe t510).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('an svg picture with only a viewBox has no natural size', (
    tester,
  ) async {
    final session =
        PreviewSession(
          sources: FileSystemSources(),
          host: RecordingPreviewHost(),
          entryPath: 'https://site.example/page/',
          fonts: FontResolver(
            sansSerif: 'Ahem',
            monospace: 'Ahem',
            serif: 'Ahem',
          ),
          remote: _Fetcher({
            'https://site.example/page/box.svg': _svg('viewBox="0 0 48 24"'),
            'https://site.example/page/sized.svg': _svg(
              'width="48" height="24" viewBox="0 0 48 24"',
            ),
          }),
          sharedImages: SharedImages(),
        )..reload(
          '<body style="margin:0">'
          '<div style="width:400px"><img id="a" src="box.svg"></div>'
          '<div style="width:400px"><img id="b" src="sized.svg"></div>'
          '<div style="float:left"><img id="c" src="box.svg"></div>'
          '<div style="width:400px;clear:both">'
          '<img id="d" src="box.svg" style="height:20px"></div>'
          '<div style="width:400px"><img id="e" src="box.svg" width="100"></div>'
          '<div style="display:flex;width:300px"><img id="f" src="box.svg"></div>',
        );
    addTearDown(session.dispose);
    session.document.pump(800, 600);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    final document = session.document..pump(800, 600);
    String size(String id) {
      final node = document.byId(id);
      final width = document.layout.width(node).round();
      final height = document.layout.height(node).round();
      return '${width}x$height';
    }

    expect(
      [
        for (final id in ['a', 'b', 'c', 'd', 'e', 'f']) size(id),
      ],
      ['400x200', '48x24', '0x0', '40x20', '100x50', '300x150'],
    );
  });
}
