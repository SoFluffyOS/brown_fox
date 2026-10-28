import 'dart:io';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

/// The page of the Chrome comparison (headless Chrome 155, touch input from
/// the DevTools protocol): every event of `b` is logged, the touch ones
/// with their lists.
const _page = '''
<style>body{margin:0}</style>
<div id=a style="width:200px;height:100px"><div id=b style="width:100px;height:50px"></div></div>
<div id=c style="margin-top:20px;width:200px;height:100px"></div>
<script>
window.log = []; window.mode = {};
const b = document.getElementById('b');
const types = ['pointerdown','pointerup','pointermove','pointerover','pointerout','pointerenter','pointerleave','pointercancel','gotpointercapture','lostpointercapture','mousedown','mouseup','mouseover','mouseenter','mousemove','click','touchstart','touchmove','touchend','touchcancel'];
for (const t of types) b.addEventListener(t, e => {
  let s = t;
  if (t.startsWith('touch')) s += ' t=' + e.touches.length + ' tt=' + e.targetTouches.length + ' ct=' + e.changedTouches.length + ' c=' + e.cancelable + ' x=' + e.changedTouches[0].clientX + ',' + e.changedTouches[0].clientY;
  log.push(s);
  if (mode[t]) e.preventDefault();
}, {passive: false});
</script>
''';

void main() {
  late PreviewSession preview;
  late InteractionController interaction;

  setUp(() {
    final directory = Directory.systemTemp.createTempSync('touch_events');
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

  void run(String source) => preview.runtime?.runScript(source);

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

  PointerInput finger(int key) => PointerInput(
    kind: PointerKind.touch,
    id: interaction.pointers.idFor(PointerKind.touch, key),
    pressure: 1,
    width: 2,
    height: 2,
    isPrimary: interaction.pointers.landsPrimary(key),
  );

  test(
    'a tap: touchstart after pointerdown, touchend after the pointer end',
    () {
      final touch = finger(7);
      interaction.touchDown(touch, 50, 25, 0);
      interaction.touchUp(touch, 50, 25, 0, tap: true);
      expect(drain(), '''
pointerover
pointerenter
pointerdown
touchstart t=1 tt=1 ct=1 c=true x=50,25
gotpointercapture
pointerup
lostpointercapture
pointerout
pointerleave
touchend t=0 tt=0 ct=1 c=true x=50,25
mouseover
mouseenter
mousemove
mousedown
mouseup
click''');
    },
  );

  test('a cancelled touchstart leaves the mouse events and click out', () {
    run('mode.touchstart = true');
    final touch = finger(7);
    final cancelled = interaction.touchDown(touch, 50, 25, 0);
    interaction.touchUp(touch, 50, 25, 0, tap: true);
    expect(cancelled, isTrue);
    expect(drain(), '''
pointerover
pointerenter
pointerdown
touchstart t=1 tt=1 ct=1 c=true x=50,25
gotpointercapture
pointerup
lostpointercapture
pointerout
pointerleave
touchend t=0 tt=0 ct=1 c=true x=50,25''');
  });

  test('a cancelled touchend leaves the mouse events and click out', () {
    run('mode.touchend = true');
    final touch = finger(7);
    interaction.touchDown(touch, 50, 25, 0);
    interaction.touchUp(touch, 50, 25, 0, tap: true);
    expect(drain().split('\n').last, 'touchend t=0 tt=0 ct=1 c=true x=50,25');
  });

  test('touchmove waits for the finger to leave its slop region', () {
    final touch = finger(7);
    interaction.touchDown(touch, 50, 25, 0);
    drain();
    expect(interaction.touchMove(touch, 54, 27, 0), isFalse);
    expect(interaction.touchMove(touch, 60, 25, 0), isFalse);
    expect(
      drain().split('\n').where((l) => l.startsWith('touchmove')),
      isEmpty,
    );
    interaction.touchMove(touch, 70, 25, 0);
    interaction.touchMove(touch, 72, 25, 0);
    expect(
      drain().split('\n').where((l) => l.startsWith('touchmove')).toList(),
      [
        'touchmove t=1 tt=1 ct=1 c=true x=70,25',
        'touchmove t=1 tt=1 ct=1 c=true x=72,25',
      ],
    );
  });

  test('a cancelled touchmove is reported so the page does not scroll', () {
    final touch = finger(7);
    interaction.touchDown(touch, 50, 25, 0);
    run('mode.touchmove = true');
    expect(interaction.touchMove(touch, 80, 25, 0), isTrue);
  });

  test('a scroll cancels the pointer and keeps the touch events going', () {
    final touch = finger(7);
    interaction.touchDown(touch, 50, 25, 0);
    interaction.touchMove(touch, 70, 25, 0);
    drain();
    interaction.touchCancel(touch, 70, 25, 0, scroll: true);
    interaction.touchScrolled(touch, 90, 25, 0);
    interaction.touchUp(touch, 92, 25, 0, tap: false, scrolled: true);
    expect(drain(), '''
pointercancel
lostpointercapture
pointerout
pointerleave
touchmove t=1 tt=1 ct=1 c=false x=90,25
touchend t=0 tt=0 ct=1 c=false x=92,25''');
  });

  test('a cancel by the system ends the touch with touchcancel', () {
    final touch = finger(7);
    interaction.touchDown(touch, 50, 25, 0);
    drain();
    interaction.touchCancel(touch, 50, 25, 0);
    expect(
      drain().split('\n').last,
      'touchcancel t=0 tt=0 ct=1 c=false x=50,25',
    );
  });

  test(
    'two fingers: touches holds both, targetTouches those on the target',
    () {
      final first = finger(1);
      final second = finger(2);
      interaction.touchDown(first, 50, 25, 0);
      interaction.touchDown(second, 60, 30, 0);
      interaction.touchUp(second, 60, 30, 0, tap: false);
      interaction.touchUp(first, 50, 25, 0, tap: false);
      expect(
        drain().split('\n').where((line) => line.startsWith('touch')).toList(),
        [
          'touchstart t=1 tt=1 ct=1 c=true x=50,25',
          'touchstart t=2 tt=2 ct=1 c=true x=60,30',
          'touchend t=1 tt=1 ct=1 c=true x=60,30',
          'touchend t=0 tt=0 ct=1 c=true x=50,25',
        ],
      );
    },
  );
}
