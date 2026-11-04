import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_page_extras/fluffy_page_extras.dart';
import 'package:test/test.dart';

final class _Clipboard implements ClipboardAccess {
  final List<String> written = [];
  final List<bool> readGestures = [];
  String text = 'from the system';
  bool allowsRead = true;
  bool failsWrite = false;

  @override
  Future<void> writeText(String text) async {
    if (failsWrite) throw StateError('no clipboard');
    written.add(text);
  }

  @override
  Future<String?> readText({required bool userGesture}) async {
    readGestures.add(userGesture);
    if (!allowsRead || !userGesture) return null;
    return text;
  }
}

DomHarness _page(_Clipboard? clipboard) {
  final harness = DomHarness(
    '<html><body><button id="b">copy</button></body></html>',
    extensions: const [PageExtrasExtension()],
  )..load();
  harness.runtime.hostServices.clipboard = clipboard;
  harness.run(
    'window.out = [];'
    'document.getElementById("b").addEventListener("mousedown", () => {'
    ' window.action(); });',
  );
  return harness;
}

Future<void> _settle(DomHarness harness) async {
  await Future<void>.delayed(Duration.zero);
  harness.advance(0);
}

void main() {
  test('clipboard is an event target with read and write', () {
    final harness = _page(null);
    expect(
      harness.show(
        'result = [navigator.clipboard instanceof EventTarget, '
        'typeof navigator.clipboard.write, typeof navigator.clipboard.read, '
        'String(navigator.clipboard)]',
      ),
      "[ true, 'function', 'function', '[object Clipboard]' ]",
    );
  });

  test('writeText in a click puts the text on the host clipboard', () async {
    final clipboard = _Clipboard();
    final harness = _page(clipboard);
    harness.run(
      'window.action = () => navigator.clipboard.writeText("copied")'
      '.then(() => out.push("done"), e => out.push(e.name));',
    );
    harness.dispatch('mousedown', harness.byId('b'));
    await _settle(harness);
    expect(clipboard.written, ['copied']);
    expect(harness.show('result = out.join()'), "'done'");
  });

  test('writeText with no gesture is refused with NotAllowedError', () async {
    final clipboard = _Clipboard();
    final harness = _page(clipboard);
    harness.run(
      'navigator.clipboard.writeText("sneaky")'
      '.then(() => out.push("done"), e => out.push(e.name));',
    );
    await _settle(harness);
    expect(clipboard.written, isEmpty);
    expect(harness.show('result = out.join()'), "'NotAllowedError'");
  });

  test(
    'a gesture lets writeText through for five seconds, not longer',
    () async {
      final clipboard = _Clipboard();
      final harness = _page(clipboard);
      harness.run('window.action = () => {};');
      harness.dispatch('mousedown', harness.byId('b'));
      harness.advance(4000);
      harness.run(
        'navigator.clipboard.writeText("late enough")'
        '.then(() => out.push("a"), e => out.push(e.name));',
      );
      harness.advance(2000);
      harness.run(
        'navigator.clipboard.writeText("too late")'
        '.then(() => out.push("b"), e => out.push(e.name));',
      );
      await _settle(harness);
      // The refusal is immediate; the write waits for the host.
      expect(clipboard.written, ['late enough']);
      expect(harness.show('result = out.join()'), "'NotAllowedError,a'");
    },
  );

  test('a host that fails the write rejects the promise', () async {
    final clipboard = _Clipboard()..failsWrite = true;
    final harness = _page(clipboard);
    harness.run(
      'window.action = () => navigator.clipboard.writeText("x")'
      '.then(() => out.push("done"), e => out.push(e.name));',
    );
    harness.dispatch('mousedown', harness.byId('b'));
    await _settle(harness);
    expect(harness.show('result = out.join()'), "'NotAllowedError'");
  });

  test('readText gives the clipboard text when the host allows it', () async {
    final clipboard = _Clipboard();
    final harness = _page(clipboard);
    harness.run(
      'window.action = () => navigator.clipboard.readText()'
      '.then(text => out.push(text), e => out.push(e.name));',
    );
    harness.dispatch('mousedown', harness.byId('b'));
    await _settle(harness);
    expect(clipboard.readGestures, [true]);
    expect(harness.show('result = out.join()'), "'from the system'");
  });

  test('readText is refused when the host says no', () async {
    final clipboard = _Clipboard();
    final harness = _page(clipboard);
    harness.run(
      'navigator.clipboard.readText()'
      '.then(text => out.push(text), e => out.push(e.name));',
    );
    await _settle(harness);
    expect(clipboard.readGestures, [false]);
    expect(harness.show('result = out.join()'), "'NotAllowedError'");

    clipboard.allowsRead = false;
    harness.run(
      'window.action = () => navigator.clipboard.readText()'
      '.then(text => out.push(text), e => out.push("denied"));',
    );
    harness.dispatch('mousedown', harness.byId('b'));
    await _settle(harness);
    expect(harness.show('result = out.join()'), "'NotAllowedError,denied'");
  });

  test('without a host the clipboard accepts writes and reads nothing', () async {
    final harness = _page(null);
    harness.run(
      'navigator.clipboard.writeText("x").then(() => out.push("w"));'
      'navigator.clipboard.readText().then(text => out.push("r" + text.length));',
    );
    await _settle(harness);
    expect(harness.show('result = out.join()'), "'w,r0'");
  });
}
