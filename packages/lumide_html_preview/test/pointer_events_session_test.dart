import 'dart:io';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

/// The page of the Chrome comparisons: every event is logged as
/// `type id[(t=target)] ...`, the pointer ones with what they carry.
const _page = '''
<style>body{margin:0}</style>
<div id=a style="width:200px;height:100px"><div id=b style="width:100px;height:50px"></div></div>
<div id=c style="margin-top:20px;width:200px;height:100px"></div>
<input id=i style="width:150px;height:30px;display:block">
<script>
window.log = []; window.mode = {};
for (const id of ['a', 'b', 'c', 'i']) window[id] = document.getElementById(id);
const types = ['pointerdown','pointerup','pointermove','pointerover','pointerout','pointerenter','pointerleave','pointercancel','gotpointercapture','lostpointercapture','mousedown','mouseup','mousemove','mouseover','mouseout','mouseenter','mouseleave','click'];
for (const t of types) for (const id of ['a','b','c']) document.getElementById(id).addEventListener(t, e => {
  let s = t + ' ' + id + (e.target.id != id ? '(t=' + e.target.id + ')' : '');
  if (t.includes('pointer')) s += ' pid=' + e.pointerId + ' ' + e.pointerType + ' prim=' + e.isPrimary + ' b=' + e.button + ' bs=' + e.buttons + ' x=' + e.clientX + ' co=' + e.getCoalescedEvents().length;
  log.push(s);
  if (mode.prevent == t && id == 'b') e.preventDefault();
  if (mode.capture == t && id == 'b') b.setPointerCapture(e.pointerId);
});
</script>
''';

void main() {
  late PreviewSession preview;
  late InteractionController interaction;

  setUp(() {
    final directory = Directory.systemTemp.createTempSync('pointer_events');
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

  /// What the page logged since the last call, one event to a line.
  String drain() {
    final lines = js("log.splice(0).join('\\n')");
    return lines.substring(1, lines.length - 1).replaceAll(r'\n', '\n');
  }

  void move(double x, double y, {int buttons = 0}) {
    interaction.pointerMove(x, y, 0, buttons: buttons);
  }

  void down(double x, double y) => interaction.pointerDown(x, y, 0, buttons: 1);

  void up(double x, double y) => interaction.pointerUp(x, y, 0);

  test(
    'entering an element fires the pointer events before the mouse ones',
    () {
      move(50, 25);
      expect(drain(), '''
pointerover b pid=1 mouse prim=true b=-1 bs=0 x=50 co=0
pointerover a(t=b) pid=1 mouse prim=true b=-1 bs=0 x=50 co=0
pointerenter a pid=1 mouse prim=true b=-1 bs=0 x=50 co=0
pointerenter b pid=1 mouse prim=true b=-1 bs=0 x=50 co=0
mouseover b
mouseover a(t=b)
mouseenter a
mouseenter b
pointermove b pid=1 mouse prim=true b=-1 bs=0 x=50 co=1
pointermove a(t=b) pid=1 mouse prim=true b=-1 bs=0 x=50 co=1
mousemove b
mousemove a(t=b)''');
    },
  );

  test('a press and release: pointer event, mouse event, then the click', () {
    move(50, 25);
    drain();
    down(50, 25);
    up(50, 25);
    expect(drain(), '''
pointerdown b pid=1 mouse prim=true b=0 bs=1 x=50 co=0
pointerdown a(t=b) pid=1 mouse prim=true b=0 bs=1 x=50 co=0
mousedown b
mousedown a(t=b)
pointerup b pid=1 mouse prim=true b=0 bs=0 x=50 co=0
pointerup a(t=b) pid=1 mouse prim=true b=0 bs=0 x=50 co=0
mouseup b
mouseup a(t=b)
click b
click a(t=b)''');
  });

  test('leaving for a sibling fires out and leave, then over and enter', () {
    move(50, 25);
    drain();
    move(50, 150);
    expect(drain(), '''
pointerout b pid=1 mouse prim=true b=-1 bs=0 x=50 co=0
pointerout a(t=b) pid=1 mouse prim=true b=-1 bs=0 x=50 co=0
pointerleave b pid=1 mouse prim=true b=-1 bs=0 x=50 co=0
pointerleave a pid=1 mouse prim=true b=-1 bs=0 x=50 co=0
pointerover c pid=1 mouse prim=true b=-1 bs=0 x=50 co=0
pointerenter c pid=1 mouse prim=true b=-1 bs=0 x=50 co=0
mouseout b
mouseout a(t=b)
mouseleave b
mouseleave a
mouseover c
mouseenter c
pointermove c pid=1 mouse prim=true b=-1 bs=0 x=50 co=1
mousemove c''');
  });

  test(
    'cancelling pointerdown leaves out the mouse events but not the click',
    () {
      move(50, 25);
      js("mode.prevent = 'pointerdown'");
      drain();
      down(50, 25);
      move(60, 25, buttons: 1);
      up(60, 25);
      expect(drain(), '''
pointerdown b pid=1 mouse prim=true b=0 bs=1 x=50 co=0
pointerdown a(t=b) pid=1 mouse prim=true b=0 bs=1 x=50 co=0
pointermove b pid=1 mouse prim=true b=-1 bs=1 x=60 co=1
pointermove a(t=b) pid=1 mouse prim=true b=-1 bs=1 x=60 co=1
pointerup b pid=1 mouse prim=true b=0 bs=0 x=60 co=0
pointerup a(t=b) pid=1 mouse prim=true b=0 bs=0 x=60 co=0
click b
click a(t=b)''');
      move(70, 25);
      expect(drain(), contains('mousemove b'));
    },
  );

  test('cancelling pointerdown keeps the focus where it was', () {
    js(
      "document.getElementById('i').addEventListener('pointerdown', "
      'e => e.preventDefault())',
    );
    final box = preview.document.boxOf('i');
    down(box.x + 5, box.y + 5);
    up(box.x + 5, box.y + 5);
    expect(js('document.activeElement === document.body'), 'true');
  });

  test('a captured pointer keeps its events and releases after pointerup', () {
    move(50, 25);
    js("mode.capture = 'pointerdown'");
    drain();
    down(50, 25);
    move(60, 150, buttons: 1);
    up(60, 150);
    expect(drain(), '''
pointerdown b pid=1 mouse prim=true b=0 bs=1 x=50 co=0
pointerdown a(t=b) pid=1 mouse prim=true b=0 bs=1 x=50 co=0
mousedown b
mousedown a(t=b)
gotpointercapture b pid=1 mouse prim=true b=-1 bs=1 x=60 co=0
gotpointercapture a(t=b) pid=1 mouse prim=true b=-1 bs=1 x=60 co=0
pointermove b pid=1 mouse prim=true b=-1 bs=1 x=60 co=1
pointermove a(t=b) pid=1 mouse prim=true b=-1 bs=1 x=60 co=1
mousemove b
mousemove a(t=b)
pointerup b pid=1 mouse prim=true b=0 bs=0 x=60 co=0
pointerup a(t=b) pid=1 mouse prim=true b=0 bs=0 x=60 co=0
mouseup b
mouseup a(t=b)
lostpointercapture b pid=1 mouse prim=true b=0 bs=0 x=60 co=0
lostpointercapture a(t=b) pid=1 mouse prim=true b=0 bs=0 x=60 co=0
click b
click a(t=b)
pointerout b pid=1 mouse prim=true b=0 bs=0 x=60 co=0
pointerout a(t=b) pid=1 mouse prim=true b=0 bs=0 x=60 co=0
pointerleave b pid=1 mouse prim=true b=0 bs=0 x=60 co=0
pointerleave a pid=1 mouse prim=true b=0 bs=0 x=60 co=0
pointerover c pid=1 mouse prim=true b=0 bs=0 x=60 co=0
pointerenter c pid=1 mouse prim=true b=0 bs=0 x=60 co=0
mouseout b
mouseout a(t=b)
mouseleave b
mouseleave a
mouseover c
mouseenter c''');
  });

  test('capture methods answer for known pointers only', () {
    expect(js('b.hasPointerCapture(1)'), 'false');
    // The mouse is up, so the request is ignored.
    js('b.setPointerCapture(1)');
    expect(js('b.hasPointerCapture(1)'), 'false');
    expect(
      js(
        '(() => { try { b.setPointerCapture(99) } catch (e) { '
        'return e.name } })()',
      ),
      "'NotFoundError'",
    );
    expect(
      js(
        "(() => { try { document.createElement('div').setPointerCapture(1) } catch (e) { return e.name } })()",
      ),
      "'InvalidStateError'",
    );
  });

  test(
    'a tap: the pointer events as the finger moves, the mouse ones after',
    () {
      final touch = PointerInput(
        kind: PointerKind.touch,
        id: interaction.pointers.idFor(PointerKind.touch, 7),
        pressure: 1,
        width: 2,
        height: 2,
      );
      interaction.touchDown(touch, 50, 25, 0);
      interaction.touchUp(touch, 50, 25, 0, tap: true);
      expect(drain(), '''
pointerover b pid=2 touch prim=true b=0 bs=1 x=50 co=0
pointerover a(t=b) pid=2 touch prim=true b=0 bs=1 x=50 co=0
pointerenter a pid=2 touch prim=true b=0 bs=1 x=50 co=0
pointerenter b pid=2 touch prim=true b=0 bs=1 x=50 co=0
pointerdown b pid=2 touch prim=true b=0 bs=1 x=50 co=0
pointerdown a(t=b) pid=2 touch prim=true b=0 bs=1 x=50 co=0
gotpointercapture b pid=2 touch prim=true b=0 bs=0 x=50 co=0
gotpointercapture a(t=b) pid=2 touch prim=true b=0 bs=0 x=50 co=0
pointerup b pid=2 touch prim=true b=0 bs=0 x=50 co=0
pointerup a(t=b) pid=2 touch prim=true b=0 bs=0 x=50 co=0
lostpointercapture b pid=2 touch prim=true b=0 bs=0 x=50 co=0
lostpointercapture a(t=b) pid=2 touch prim=true b=0 bs=0 x=50 co=0
pointerout b pid=2 touch prim=true b=0 bs=0 x=50 co=0
pointerout a(t=b) pid=2 touch prim=true b=0 bs=0 x=50 co=0
pointerleave b pid=2 touch prim=true b=0 bs=0 x=50 co=0
pointerleave a pid=2 touch prim=true b=0 bs=0 x=50 co=0
mouseover b
mouseover a(t=b)
mouseenter a
mouseenter b
mousemove b
mousemove a(t=b)
mousedown b
mousedown a(t=b)
mouseup b
mouseup a(t=b)
click b
click a(t=b)''');
    },
  );

  test('a touch that scrolls is taken away with pointercancel, no tap', () {
    final touch = PointerInput(
      kind: PointerKind.touch,
      id: interaction.pointers.idFor(PointerKind.touch, 9),
      pressure: 1,
    );
    interaction.touchDown(touch, 50, 25, 0);
    drain();
    interaction.touchCancel(touch, 50, 25, 0);
    interaction.touchUp(touch, 50, 25, 0, tap: false);
    final lines = drain().split('\n');
    expect(lines.first, startsWith('gotpointercapture b'));
    expect(
      lines.where((line) => line.startsWith('pointercancel b')),
      isNotEmpty,
    );
    expect(lines.where((line) => line.startsWith('mouse')), isEmpty);
    expect(lines.where((line) => line.startsWith('click')), isEmpty);
  });

  test('a page with no pointer listener is not told of the pointer', () {
    final directory = Directory.systemTemp.createTempSync('pointer_quiet');
    addTearDown(() => directory.deleteSync(recursive: true));
    final quiet =
        PreviewSession(
          sources: FileSystemSources(),
          host: RecordingPreviewHost(),
          entryPath: p.join(directory.path, 'page.html'),
          fonts: FontResolver(
            sansSerif: 'Ahem',
            monospace: 'Ahem',
            serif: 'Ahem',
          ),
        )..reload(
          '<div id=a style="width:50px;height:50px"></div><script>'
          "document.getElementById('a').addEventListener('click', () => {})"
          '</script>',
        );
    addTearDown(quiet.dispose);
    quiet.document.pump(400, 600);
    final controller = InteractionController(quiet.document);
    quiet.attachInteraction(controller);
    controller
      ..pointerMove(10, 10, 0)
      ..pointerDown(10, 10, 0, buttons: 1)
      ..pointerUp(10, 10, 0);
    expect(quiet.document.arena.pointers.listened, isFalse);
    expect(preview.document.arena.pointers.listened, isTrue);
  });
}
