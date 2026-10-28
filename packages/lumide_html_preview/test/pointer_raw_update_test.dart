import 'dart:io';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

/// Headless Chrome 155 fires `pointerrawupdate` first for a move, before
/// the boundary events and `pointermove`, and only to a page in a secure
/// context that listens for it.
const _page = '''
<style>body{margin:0}</style>
<div id=b style="width:100px;height:50px"></div>
<script>
window.log = [];
const b = document.getElementById('b');
for (const t of ['pointerrawupdate','pointermove','pointerover','pointerenter','pointerdown','pointerup','gotpointercapture'])
  b.addEventListener(t, e => log.push(t + ' c=' + e.cancelable + ' bubbles=' + e.bubbles + ' co=' + e.getCoalescedEvents().length + ' x=' + e.clientX));
</script>
''';

void main() {
  late PreviewSession preview;
  late InteractionController interaction;

  setUp(() {
    final directory = Directory.systemTemp.createTempSync('pointer_raw');
    addTearDown(() => directory.deleteSync(recursive: true));
    preview = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: p.join(directory.path, 'page.html'),
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    )..reload(_page);
    preview.document.pump(400, 600);
    interaction = InteractionController(preview.document);
    preview.attachInteraction(interaction);
  });

  tearDown(() => preview.dispose());

  String drain() {
    final runtime = preview.runtime;
    if (runtime == null) throw StateError('no script');
    runtime.runScript("result = log.splice(0).join('\\n')");
    final value = runtime.vm.inspect(
      runtime.vm.globalObject.lookup('result'),
      top: false,
    );
    return value.substring(1, value.length - 1).replaceAll(r'\n', '\n');
  }

  test(
    'a mouse move: pointerrawupdate, then over and enter, then the move',
    () {
      interaction.pointerMove(50, 25, 0);
      expect(drain(), '''
pointerrawupdate c=false bubbles=true co=1 x=50
pointerover c=true bubbles=true co=0 x=50
pointerenter c=false bubbles=false co=0 x=50
pointermove c=true bubbles=true co=1 x=50''');
    },
  );

  test('a press and a release make no raw update', () {
    interaction.pointerMove(50, 25, 0);
    drain();
    interaction.pointerDown(50, 25, 0, buttons: 1);
    interaction.pointerUp(50, 25, 0);
    expect(drain(), isNot(contains('pointerrawupdate')));
  });

  test('a touch move: the raw update comes before the capture is settled', () {
    final touch = PointerInput(
      kind: PointerKind.touch,
      id: interaction.pointers.idFor(PointerKind.touch, 3),
      pressure: 1,
    );
    interaction.touchDown(touch, 50, 25, 0);
    drain();
    interaction.touchMove(touch, 60, 25, 0);
    expect(drain(), '''
pointerrawupdate c=false bubbles=true co=1 x=60
gotpointercapture c=false bubbles=true co=0 x=60
pointermove c=true bubbles=true co=1 x=60''');
  });

  test('a page that is not a secure context is sent no raw update', () {
    preview.document.arena.pointers.isSecure = () => false;
    interaction.pointerMove(50, 25, 0);
    expect(drain(), isNot(contains('pointerrawupdate')));
  });

  test('a page that never listens makes no raw update', () {
    preview.runtime?.runScript('window.log = []');
    final quiet = PointerRegistry();
    expect(quiet.wantsRawUpdates, isFalse);
  });
}
