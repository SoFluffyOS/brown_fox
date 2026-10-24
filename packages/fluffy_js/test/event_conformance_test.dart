import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String _run(String source) {
  final dom = DomHarness(
    '<a id="lnk" href="#x">link</a><div id="box" onclick="return false"></div>',
  ).load();
  final shown = dom.show(source);
  if (dom.reports.isNotEmpty) return dom.reports.first;
  return shown;
}

void main() {
  test('event classes inherit the defaults of the classes above them', () {
    expect(
      _run('''
        const mouse = new MouseEvent('click', { clientX: 10, clientY: 20, button: 2 });
        const bare = new MouseEvent('click');
        const key = new KeyboardEvent('keydown', { keyCode: 65 });
        const press = new KeyboardEvent('keypress', { charCode: 97, keyCode: 0 });
        const pointer = new PointerEvent('pointermove');
        result = [mouse.x, mouse.y, mouse.pageX, mouse.which, bare.which, bare.view,
          bare.detail, key.which, press.which, new UIEvent('x').which,
          pointer.pointerId, pointer.clientX, pointer.getCoalescedEvents().length,
          new InputEvent('input').dataTransfer, new FocusEvent('focus').detail].join();
      '''),
      "'10,20,10,3,1,,0,65,97,0,0,0,0,,0'",
    );
  });

  test('modifier state, constants and lists', () {
    expect(
      _run('''
        const key = new KeyboardEvent('keyup', { shiftKey: true });
        result = [key.getModifierState('Shift'), key.getModifierState('Alt'),
          KeyboardEvent.DOM_KEY_LOCATION_NUMPAD, WheelEvent.DOM_DELTA_LINE,
          new MessageEvent('message').ports.length,
          new TouchEvent('touchstart').touches.length].join();
      '''),
      "'true,false,3,1,0,0'",
    );
  });

  test('an event needs a type, and its time stamp is on the page clock', () {
    expect(
      _run('''
        let missing;
        try { new Event(); } catch (e) { missing = e.name; }
        const event = new Event('x');
        result = [missing, event.timeStamp <= performance.now(), event.timeStamp >= 0].join();
      '''),
      "'TypeError,true,true'",
    );
  });

  test('createEvent makes the interface asked for, ready for init', () {
    expect(
      _run('''
        const mouse = document.createEvent('MouseEvents');
        mouse.initMouseEvent('click', true, true, window, 1, 0, 0, 5, 6, false, false, true, false, 0, null);
        const ui = document.createEvent('UIEvents');
        ui.initUIEvent('resize', false, false, window, 3);
        let unknown;
        try { document.createEvent('Nope'); } catch (e) { unknown = e.name; }
        result = [mouse instanceof MouseEvent, mouse.type, mouse.bubbles, mouse.clientX,
          mouse.shiftKey, ui.detail, document.createEvent('HTMLEvents') instanceof Event,
          unknown].join();
      '''),
      "'true,click,true,5,true,3,true,NotSupportedError'",
    );
  });

  test('an on-handler that returns false cancels the event', () {
    expect(
      _run('''
        const link = document.getElementById('lnk');
        link.onclick = () => false;
        const byProperty = new MouseEvent('click', { cancelable: true });
        link.dispatchEvent(byProperty);
        const byAttribute = new MouseEvent('click', { cancelable: true });
        document.getElementById('box').dispatchEvent(byAttribute);
        link.onclick = null;
        link.addEventListener('click', () => false);
        const byListener = new MouseEvent('click', { cancelable: true });
        link.dispatchEvent(byListener);
        result = [byProperty.defaultPrevented, byAttribute.defaultPrevented,
          byListener.defaultPrevented].join();
      '''),
      "'true,true,false'",
    );
  });

  test('the on-property of a handler attribute is its function', () {
    expect(
      _run('''
        const box = document.getElementById('box');
        result = [typeof box.onclick, box.onclick.call(box, new Event('click')),
          document.getElementById('lnk').onclick].join();
      '''),
      "'function,false,'",
    );
  });
}
