import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_page_extras/fluffy_page_extras.dart';
import 'package:test/test.dart';

DomHarness _page({bool supported = true}) {
  final harness = DomHarness(
    '<html><body><div id="box">video</div><button id="b">go</button></body></html>',
    extensions: const [PageExtrasExtension()],
  )..load();
  harness.environment.supportsFullscreen = supported;
  harness.run(
    'window.out = [];'
    'document.addEventListener("fullscreenchange", e => out.push("change:" + e.target.id + ":" + (document.fullscreenElement && document.fullscreenElement.id)));'
    'document.getElementById("b").addEventListener("mousedown", () => window.action());',
  );
  return harness;
}

FullscreenApi fullscreenOf(DomHarness harness) =>
    harness.runtime.extension<FullscreenApi>() ?? fail('no fullscreen');

Future<void> _settle(DomHarness harness) async {
  await Future<void>.delayed(Duration.zero);
  harness.advance(0);
}

String _out(DomHarness harness) => harness.show('result = out.join()');

void main() {
  test(
    'a page without host support sees none and requests are refused',
    () async {
      final harness = _page(supported: false);
      expect(harness.show('result = document.fullscreenEnabled'), 'false');
      harness.run(
        'window.action = () => document.getElementById("box").requestFullscreen()'
        '.then(() => out.push("ok"), e => out.push(e.name));',
      );
      harness.dispatch('mousedown', harness.byId('b'));
      await _settle(harness);
      expect(_out(harness), "'TypeError'");
      expect(harness.environment.fullscreenCalls, isEmpty);
      expect(harness.show('result = document.fullscreenElement'), 'null');
    },
  );

  test(
    'a click can show an element fullscreen and the page hears of it',
    () async {
      final harness = _page();
      expect(harness.show('result = document.fullscreenEnabled'), 'true');
      harness.run(
        'window.action = () => document.getElementById("box").requestFullscreen()'
        '.then(() => out.push("ok"), e => out.push(e.name));',
      );
      harness.dispatch('mousedown', harness.byId('b'));
      expect(harness.environment.fullscreenCalls, [true]);
      expect(harness.show('result = document.fullscreenElement'), 'null');
      await _settle(harness);
      expect(_out(harness), "'change:box:box,ok'");
      expect(
        harness.show(
          'result = document.fullscreenElement.id + document.fullscreen',
        ),
        "'boxtrue'",
      );
      expect(
        harness.show('result = document.querySelector(":fullscreen").id'),
        "'box'",
      );
      expect(
        harness.show(
          'result = document.getElementById("b").matches(":fullscreen")',
        ),
        'false',
      );
    },
  );

  test('a request outside a user gesture is refused', () async {
    final harness = _page();
    harness.run(
      'document.getElementById("box").requestFullscreen()'
      '.then(() => out.push("ok"), e => out.push(e.name));',
    );
    await _settle(harness);
    expect(_out(harness), "'TypeError'");
    expect(harness.environment.fullscreenCalls, isEmpty);
  });

  test('a host that declines leaves the page as it was', () async {
    final harness = _page();
    harness.environment.fullscreenAnswer = false;
    harness.run(
      'window.action = () => document.getElementById("box").requestFullscreen()'
      '.then(() => out.push("ok"), e => out.push(e.name));',
    );
    harness.dispatch('mousedown', harness.byId('b'));
    await _settle(harness);
    expect(_out(harness), "'TypeError'");
    expect(harness.show('result = document.fullscreenElement'), 'null');
  });

  test('exitFullscreen leaves and fires the event once', () async {
    final harness = _page();
    harness.run(
      'window.action = () => document.getElementById("box").requestFullscreen();',
    );
    harness.dispatch('mousedown', harness.byId('b'));
    await _settle(harness);
    harness.run(
      'document.exitFullscreen().then(() => out.push("exited"), e => out.push(e.name));',
    );
    expect(harness.environment.fullscreenCalls, [true, false]);
    await _settle(harness);
    expect(_out(harness), "'change:box:box,change:box:null,exited'");
    expect(harness.show('result = document.fullscreenElement'), 'null');
    expect(
      harness.show('result = document.querySelector(":fullscreen")'),
      'null',
    );

    harness.run(
      'out.length = 0; document.exitFullscreen().then(() => out.push("ok"), e => out.push(e.name));',
    );
    await _settle(harness);
    expect(_out(harness), "'TypeError'");
  });

  test('when the host leaves on its own the page is told', () async {
    final harness = _page();
    harness.run(
      'window.action = () => document.getElementById("box").requestFullscreen();',
    );
    harness.dispatch('mousedown', harness.byId('b'));
    await _settle(harness);
    fullscreenOf(harness).hostLeft();
    expect(
      harness.show('result = document.fullscreenElement'),
      'null',
      reason: 'cleared at once, the event follows',
    );
    await _settle(harness);
    expect(_out(harness), "'change:box:box,change:box:null'");
    fullscreenOf(harness).hostLeft();
    await _settle(harness);
    expect(harness.show('result = out.length'), '2');
  });

  test('a second element replaces the first without leaving', () async {
    final harness = _page();
    harness.run(
      'window.action = () => document.getElementById("box").requestFullscreen();',
    );
    harness.dispatch('mousedown', harness.byId('b'));
    await _settle(harness);
    harness.run('document.body.requestFullscreen();');
    await _settle(harness);
    expect(harness.environment.fullscreenCalls, [true]);
    expect(
      harness.show('result = document.fullscreenElement === document.body'),
      'true',
    );
  });
}
