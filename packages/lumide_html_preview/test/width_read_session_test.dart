import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css =
      '<style>body { margin: 0 } .row { display: flex } '
      '.row > div { flex: 1; border: 3px solid } '
      '.calendar i { display: block; height: 10px }</style>';
  const calendar = '<div class="calendar"><i></i><i></i><i></i></div>';
  const row =
      '<div class="row"><div>left</div><div id="half">right</div></div>';

  PreviewSession open(RecordingPreviewHost host, String body) {
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: '/page.html',
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    addTearDown(session.dispose);
    session.reload('$css<div id="main">$body</div>');
    return session;
  }

  test('clientWidth and offsetWidth of a box put in below a large fragment '
      'lay out only the boxes holding it', () {
    final host = RecordingPreviewHost();
    final session = open(host, '<p>a</p>');
    final document = session.document;
    final runtime = session.runtime;
    if (runtime == null) fail('the page has no scripts');
    document
      ..pump(400, 300, visibleBottom: 300)
      ..markPainted()
      ..restyleSlice = const Duration(milliseconds: 8);
    runtime.runScript(
      'const main = document.getElementById("main");'
      'main.innerHTML = "<p>a</p>" + ${_quoted(calendar * 50)} + '
      '${_quoted(row)};'
      'const half = document.getElementById("half");'
      'console.log(half.clientWidth + " " + half.offsetWidth + " " + '
      'half.clientWidth);',
    );
    expect(host.consoleLines, ['194 200 194']);
    expect(document.widthReads, 1);
    expect(document.fullReads, 0);
    // A read of where the box is still lays out what places it.
    runtime.runScript('console.log(half.offsetTop);');
    final fresh = open(
      RecordingPreviewHost(),
      '<p>a</p>${calendar * 50}$row',
    ).document..pump(400, 300);
    final top = fresh.layout.borderBoxInDocument(fresh.byId('half')).top;
    expect(host.consoleLines.last, '${top.round()}');
  });
}

String _quoted(String text) => "'$text'";
