import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

void main() {
  test('a page just shown is handled as one that moves for a while: its '
      'tasks take short turns, as when it scrolls', () async {
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: '/page.html',
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      taskSlice: const Duration(milliseconds: 6),
    );
    addTearDown(session.dispose);
    session.reload('<html><body><script>var x = 1;</script></body></html>');
    final runtime = session.runtime;
    if (runtime == null) fail('the page has no scripts');
    final wanted = runtime.turnWanted;
    if (wanted == null) fail('no turn rule');
    expect(wanted(), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(wanted(), isFalse);
  });
}
