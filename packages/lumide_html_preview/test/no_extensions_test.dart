import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

/// A global of each optional web API group, which a session built without
/// the groups must not show.
const _optionalGlobals = [
  'WebSocket',
  'EventSource',
  'CloseEvent',
  'indexedDB',
  'caches',
  'IDBVersionChangeEvent',
  'Worker',
  'MessageChannel',
  'BroadcastChannel',
  'CompressionStream',
  'DecompressionStream',
];

void main() {
  test('a session without extensions builds and its page sees none of '
      'their globals', () {
    final host = RecordingPreviewHost();
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: '/page/index.html',
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    addTearDown(preview.dispose);
    final checks = [
      for (final name in _optionalGlobals) 'typeof globalThis.$name',
      "'clipboard' in navigator",
      "'startViewTransition' in document",
      "'requestFullscreen' in Element.prototype",
    ].join(', ');
    preview.reload(
      '<p>x</p><script>console.log([$checks].join(" "))</script>',
    );
    preview.document.pump(400, 300);
    expect(preview.runtime?.extensions, isEmpty);
    expect(host.consoleLines, [
      [
        for (final _ in _optionalGlobals) 'undefined',
        'false',
        'false',
        'false',
      ].join(' '),
    ]);
  });
}
