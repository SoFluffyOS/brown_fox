import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a resize observer brings layout up to date for its target alone, '
      'leaving the rest of a restyle to the frames', () {
    final host = RecordingPreviewHost();
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: '/page.html',
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    addTearDown(session.dispose);
    session.reload(
      '<style>body { margin: 0 }</style>'
      '<div id="top" style="width:20px;height:10px"></div>'
      '<div id="after" style="height:5px"></div>'
      '<script>'
      'new ResizeObserver((entries) => {'
      '  for (const e of entries) console.log("width " + e.contentRect.width);'
      '}).observe(document.getElementById("top"));'
      '</script>',
    );
    final document = session.document;
    final runtime = session.runtime;
    if (runtime == null) fail('the page has no scripts');
    document
      ..pump(400, 300)
      ..markPainted();
    runtime.tick(const Duration(milliseconds: 16));
    expect(host.consoleLines, ['width 20']);
    final style = document.arena.atoms.intern('style');
    document.arena
      ..setAttribute(document.byId('top'), style, 'width:50px;height:10px')
      ..setAttribute(document.byId('after'), style, 'height:7px');
    runtime.tick(const Duration(milliseconds: 32));
    expect(host.consoleLines, ['width 20', 'width 50']);
    final after = document.styles.styleOf(document.byId('after'));
    expect(after.pxOf(Prop.height), 5);
    document.pump(400, 300);
    expect(
      document.styles.styleOf(document.byId('after')).pxOf(Prop.height),
      7,
    );
  });
}
