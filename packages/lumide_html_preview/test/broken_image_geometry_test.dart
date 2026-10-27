import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

/// A server that has none of the files asked for.
final class _Gone implements RemoteFetcher {
  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async => RemoteResponse(
    status: 404,
    bytes: Uint8List(0),
    url: url.toString(),
  );
}

void main() {
  testWidgets('a script reads the box of a picture that failed as Chrome '
      'gives it', (tester) async {
    final host = RecordingPreviewHost();
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: 'https://site.example/',
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: _Gone(),
      sharedImages: SharedImages(),
    );
    addTearDown(session.dispose);
    session.reload(
      '<body style="margin:0"><div style="width:300px">x<img id="a" '
      'src="gone1.png">y</div><div style="width:300px">'
      '<img id="b" src="gone2.png" style="display:block"></div>'
      '<div style="width:300px"><img id="c" src="gone3.png" width="40" '
      'height="30" style="display:block"></div>',
    );
    final document = session.document..pump(400, 300);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    document.pump(400, 300);
    session.runtime?.runScript(
      'for (const id of ["a", "b", "c"]) {'
      ' const r = document.getElementById(id).getBoundingClientRect();'
      ' console.log(id, r.width, r.height); }',
    );
    // A picture in a line without a size is its icon, a block takes the
    // room there is, and one with both sizes keeps its box.
    expect(host.consoleLines, ['a 16 16', 'b 300 16', 'c 40 30']);
  });
}
