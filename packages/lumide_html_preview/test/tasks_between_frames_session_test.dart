import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

void main() {
  test('a page runs zero-delay timers and messages without a frame', () async {
    final host = RecordingPreviewHost();
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: '/tmp/page.html',
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    addTearDown(session.dispose);
    session.reload(
      '<p id="p">x</p><script>'
      'setTimeout(() => {'
      '  console.log("timeout");'
      '  setImmediate(() => console.log("immediate"));'
      '  const channel = new MessageChannel();'
      '  channel.port1.onmessage = () => console.log("message");'
      '  channel.port2.postMessage(1);'
      '}, 0);'
      '</script>',
    );
    expect(host.consoleLines, isEmpty);
    for (var turn = 0; turn < 20; turn++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(host.consoleLines.map((line) => line.split(' ').last), [
      'timeout',
      'immediate',
      'message',
    ]);
  });
}
