import 'dart:io';

import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

const _page = '''
<style>
  body { margin: 0 }
  #b { position: absolute; left: 10px; top: 10px; width: 80px; height: 30px }
  #p { inset: auto; left: 200px; top: 100px; margin: 0; width: 100px; height: 50px; padding: 0; border: 0 }
  #out { position: absolute; left: 300px; top: 300px; width: 80px; height: 30px }
  #dd { width: 100px; height: 50px; padding: 0; border: 0 }
</style>
<button id="b" popovertarget="p">go</button>
<div id="p" popover><button id="pb">in</button></div>
<button id="out">out</button>
<dialog id="dd"><button id="db">x</button><button id="db2">y</button></dialog>
<script>
  for (const id of ['b', 'p', 'pb', 'out', 'dd', 'db', 'db2']) {
    window[id] = document.getElementById(id);
  }
  window.log = [];
  for (const n of ['beforetoggle', 'cancel', 'close', 'click']) {
    document.addEventListener(n, e => log.push(n + ':' + (e.target.id || e.target.nodeName)), true);
  }
</script>
''';

void main() {
  late PreviewSession preview;
  late InteractionController interaction;

  setUp(() {
    final directory = Directory.systemTemp.createTempSync('top_layer');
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

  String js(String source) {
    final runtime = preview.runtime;
    if (runtime == null) throw StateError('no script');
    runtime.runScript('result = $source');
    final value = runtime.vm.globalObject.lookup('result');
    return runtime.vm.inspect(value, top: false);
  }

  void settle() => preview.document.pump(400, 600);

  void press(String id) {
    final box = preview.document.boxOf(id);
    final x = box.x + box.width / 2;
    final y = box.y + box.height / 2;
    interaction
      ..pointerDown(x, y, 0)
      ..pointerUp(x, y, 0);
    settle();
  }

  void pressAt(double x, double y) {
    interaction
      ..pointerDown(x, y, 0)
      ..pointerUp(x, y, 0);
    settle();
  }

  test('pressing an invoker opens its popover where its box is', () {
    press('b');
    expect(js('p.matches(":popover-open")'), 'true');
    final box = preview.document.boxOf('p');
    expect((box.x, box.y, box.width, box.height), (200, 100, 100, 50));
  });

  test(
    'pressing the page outside a popover dismisses it, before the click',
    () {
      press('b');
      js('log.length = 0');
      pressAt(350, 315);
      expect(js('p.matches(":popover-open")'), 'false');
      expect(js('log.join()'), "'beforetoggle:p,click:out'");
    },
  );

  test('a page that cancels pointerdown still dismisses a popover', () {
    js(
      "document.getElementById('out').addEventListener('pointerdown', "
      'e => e.preventDefault())',
    );
    press('b');
    js('log.length = 0');
    pressAt(350, 315);
    expect(js('p.matches(":popover-open")'), 'false');
    // The cancelled press leaves out its mouse events, not the click.
    expect(js('log.join()'), "'beforetoggle:p,click:out'");
  });

  test('pressing inside a popover leaves it open', () {
    press('b');
    pressAt(250, 125);
    expect(js('p.matches(":popover-open")'), 'true');
  });

  test('Escape closes a popover and the key is the page\'s first', () {
    press('b');
    js('log.length = 0');
    interaction.keyDown('Escape');
    expect(js('p.matches(":popover-open")'), 'false');
    expect(js('log.join()'), "'beforetoggle:p'");
  });

  test('a modal dialog takes focus, shuts out the rest and gives it back', () {
    js('document.getElementById("out").focus()');
    expect(js('document.activeElement.id'), "'out'");
    js('dd.showModal()');
    settle();
    expect(js('document.activeElement.id'), "'db'");
    js('document.getElementById("out").focus()');
    expect(js('document.activeElement.id'), "'db'");
    interaction.keyDown('Tab');
    expect(js('document.activeElement.id'), "'db2'");
    js('dd.close()');
    expect(js('document.activeElement.id'), "'out'");
  });

  test('Escape asks a modal dialog to cancel, then closes it', () {
    js('dd.showModal()');
    js('log.length = 0');
    interaction.keyDown('Escape');
    expect(js('dd.open'), 'false');
    expect(js('log.join()'), "'cancel:dd,beforetoggle:dd'");
  });

  test('a press on the backdrop is a press on the dialog', () {
    js('dd.showModal()');
    settle();
    js('log.length = 0');
    pressAt(5, 5);
    expect(js('log.join()'), "'click:dd'");
    expect(js('dd.open'), 'true');
  });

  test('a modal dialog without anything to focus holds focus itself', () {
    js('dd.innerHTML = "text"; dd.showModal()');
    settle();
    expect(js('document.activeElement.id'), "'dd'");
  });

  test(
    'closedby="any": a press on the backdrop asks a modal dialog to close',
    () {
      js('dd.setAttribute("closedby", "any"); dd.showModal()');
      settle();
      js('log.length = 0');
      pressAt(5, 5);
      expect(js('dd.open'), 'false');
      expect(
        js('log.join()'),
        startsWith("'cancel:dd,beforetoggle:dd,click:dd"),
      );
    },
  );

  test('a press that began on the backdrop and ended in the dialog stays', () {
    js('dd.setAttribute("closedby", "any"); dd.showModal()');
    settle();
    interaction
      ..pointerDown(5, 5, 0, buttons: 1)
      ..pointerUp(200, 300, 0);
    expect(js('dd.open'), 'true');
    interaction
      ..pointerDown(200, 300, 0, buttons: 1)
      ..pointerUp(5, 5, 0);
    expect(js('dd.open'), 'true');
    pressAt(200, 300);
    expect(js('dd.open'), 'true');
  });

  test('a right press on the backdrop leaves the dialog open', () {
    js('dd.setAttribute("closedby", "any"); dd.showModal()');
    settle();
    interaction
      ..pointerDown(5, 5, 0, button: 2, buttons: 2)
      ..pointerUp(5, 5, 0, button: 2);
    expect(js('dd.open'), 'true');
  });

  test(
    'closedby="any" closes a dialog that is not modal by a press outside',
    () {
      js('dd.setAttribute("closedby", "any"); dd.show()');
      settle();
      expect(js('dd.open'), 'true');
      press('out');
      expect(js('dd.open'), 'false');
    },
  );

  test('a dialog that does not close by it is left open', () {
    js('dd.show()');
    settle();
    press('out');
    expect(js('dd.open'), 'true');
  });
}
