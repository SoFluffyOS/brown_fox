import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

const _page = '''
<html><body>
<button id="b" popovertarget="p">go</button>
<div id="p" popover>Pop</div>
<div id="q" popover>Q <div id="qc" popover>QC</div></div>
<div id="m" popover="manual">Man</div>
<div id="n">plain</div>
</body></html>
''';

DomHarness _load([String html = _page]) {
  final harness = DomHarness(html)..load();
  harness.run(
    'for (const id of ["b","p","q","qc","m","n"]) { window[id] = document.getElementById(id); }'
    'window.out = [];'
    'function ev(el, names) { names.forEach(n => el.addEventListener(n, e => out.push('
    'el.id + ":" + n + ":" + e.oldState + ">" + e.newState + (e.source ? "@" + e.source.id : "")))); }'
    'for (const id of ["p","q","qc","m"]) ev(document.getElementById(id), ["beforetoggle","toggle"]);'
    'function t(f) { try { return f(); } catch (e) { return e.name; } }',
  );
  return harness;
}

String _out(DomHarness harness) =>
    harness.show('result = out.splice(0).join()');

void main() {
  test('popover reads as its state and an invalid value is manual', () {
    final h = _load();
    expect(
      h.show(
        'result = [p.popover, m.popover, n.popover, '
        '(() => { var e = document.createElement("div"); '
        'e.popover = "bogus"; return [e.popover, e.getAttribute("popover")]; })()]',
      ),
      "[ 'auto', 'manual', null, [ 'manual', 'bogus' ] ]",
    );
  });

  test('showPopover shows at once, fires beforetoggle then toggle later', () {
    final h = _load();
    h.run('p.showPopover()');
    expect(h.show('result = p.matches(":popover-open")'), 'true');
    expect(_out(h), "'p:beforetoggle:closed>open'");
    h.advance(0);
    expect(_out(h), "'p:toggle:closed>open'");
  });

  test(
    'a popover shown twice, or hidden twice, does nothing the second time',
    () {
      final h = _load();
      h.run('p.showPopover()');
      _out(h);
      h.run('p.showPopover()');
      expect(_out(h), "''");
      h.run('p.hidePopover(); p.hidePopover()');
      expect(_out(h), "'p:beforetoggle:open>closed'");
    },
  );

  test(
    'toggles of one change are one event from the first state to the last',
    () {
      final h = _load();
      h.run('p.showPopover(); p.hidePopover(); p.showPopover()');
      _out(h);
      h.advance(0);
      expect(_out(h), "'p:toggle:closed>open'");
      h.run('p.hidePopover(); p.showPopover()');
      _out(h);
      h.advance(0);
      expect(_out(h), "'p:toggle:open>open'");
    },
  );

  test('a cancelled beforetoggle keeps the popover hidden', () {
    final h = _load();
    h.run(
      'p.addEventListener("beforetoggle", e => { if (e.newState == "open") e.preventDefault(); });'
      'p.showPopover();',
    );
    expect(h.show('result = p.matches(":popover-open")'), 'false');
    expect(
      h.show(
        'result = (() => { let c; p.addEventListener("beforetoggle", e => c = e.cancelable); '
        'm.showPopover(); p.hidePopover(); return 1; })()',
      ),
      '1',
    );
  });

  test('only a show can be cancelled', () {
    final h = _load();
    h.run(
      'window.c = []; p.addEventListener("beforetoggle", e => c.push(e.cancelable));'
      'p.showPopover(); p.hidePopover();',
    );
    expect(h.show('result = c.join()'), "'true,false'");
  });

  test(
    'showPopover throws for what is not a popover or not in the document',
    () {
      final h = _load();
      expect(
        h.show('result = t(() => n.showPopover())'),
        "'NotSupportedError'",
      );
      expect(
        h.show('result = t(() => n.hidePopover())'),
        "'NotSupportedError'",
      );
      expect(
        h.show(
          'result = t(() => { var e = document.createElement("div"); '
          'e.setAttribute("popover", ""); e.showPopover(); })',
        ),
        "'InvalidStateError'",
      );
    },
  );

  test('togglePopover answers whether the popover shows', () {
    final h = _load();
    expect(
      h.show(
        'result = [p.togglePopover(), p.togglePopover(), p.togglePopover(true), '
        'p.togglePopover(true), p.togglePopover(false)]',
      ),
      '[ true, false, true, true, false ]',
    );
  });

  test('opening an auto popover closes the others but not their ancestors', () {
    final h = _load();
    h.run('q.showPopover(); qc.showPopover();');
    expect(
      h.show(
        'result = [q.matches(":popover-open"), qc.matches(":popover-open")]',
      ),
      '[ true, true ]',
    );
    _out(h);
    h.run('p.showPopover()');
    expect(
      h.show(
        'result = [q.matches(":popover-open"), qc.matches(":popover-open"), '
        'p.matches(":popover-open")]',
      ),
      '[ false, false, true ]',
    );
    expect(
      _out(h),
      "'p:beforetoggle:closed>open,qc:beforetoggle:open>closed,"
      "q:beforetoggle:open>closed'",
    );
  });

  test('a manual popover stays when an auto one opens', () {
    final h = _load();
    h.run('m.showPopover(); p.showPopover();');
    expect(h.show('result = m.matches(":popover-open")'), 'true');
  });

  test('hiding a popover hides what is nested above it first', () {
    final h = _load();
    h.run('q.showPopover(); qc.showPopover();');
    _out(h);
    h.run('q.hidePopover()');
    expect(
      _out(h),
      "'qc:beforetoggle:open>closed,q:beforetoggle:open>closed'",
    );
  });

  test('a popover leaves when it is removed from the document', () {
    final h = _load();
    h.run('p.showPopover(); p.remove(); document.body.appendChild(p);');
    expect(h.show('result = p.matches(":popover-open")'), 'false');
  });

  test('a button with popovertarget toggles its popover as the source', () {
    final h = _load();
    h.run('b.click()');
    expect(_out(h), "'p:beforetoggle:closed>open@b'");
    h.advance(0);
    expect(_out(h), "'p:toggle:closed>open@b'");
    h.run('b.click()');
    expect(h.show('result = p.matches(":popover-open")'), 'false');
  });

  test('popovertargetaction picks show or hide', () {
    final h = _load();
    h.run('b.setAttribute("popovertargetaction", "hide"); b.click();');
    expect(h.show('result = p.matches(":popover-open")'), 'false');
    h.run(
      'b.setAttribute("popovertargetaction", "show"); b.click(); b.click();',
    );
    expect(h.show('result = p.matches(":popover-open")'), 'true');
    expect(
      h.show('result = [b.popoverTargetElement.id, b.popoverTargetAction]'),
      "[ 'p', 'show' ]",
    );
  });

  test('a submit button of a form does not invoke a popover', () {
    final h = _load(
      '<html><body><form onsubmit="return false"><button id="b" popovertarget="p">'
      'go</button></form><div id="p" popover>x</div></body></html>',
    );
    h.run('b.click()');
    expect(h.show('result = p.matches(":popover-open")'), 'false');
  });

  test('a press outside every popover dismisses the auto ones', () {
    final h = _load();
    h.run('p.showPopover(); m.showPopover();');
    final n = h.byId('n');
    h.dispatch('mousedown', n);
    h.dispatch('mouseup', n);
    expect(
      h.show(
        'result = [p.matches(":popover-open"), m.matches(":popover-open")]',
      ),
      '[ false, true ]',
    );
  });

  test('a press that starts inside a popover does not dismiss it', () {
    final h = _load();
    h.run('p.showPopover();');
    h.dispatch('mousedown', h.byId('p'));
    h.dispatch('mouseup', h.byId('n'));
    expect(h.show('result = p.matches(":popover-open")'), 'true');
    h.dispatch('mousedown', h.byId('n'));
    h.dispatch('mouseup', h.byId('p'));
    expect(h.show('result = p.matches(":popover-open")'), 'true');
  });

  test('a press on a popover keeps the ones it holds open', () {
    final h = _load();
    h.run('q.showPopover(); qc.showPopover();');
    h.dispatch('mousedown', h.byId('q'));
    h.dispatch('mouseup', h.byId('q'));
    expect(
      h.show(
        'result = [q.matches(":popover-open"), qc.matches(":popover-open")]',
      ),
      '[ true, false ]',
    );
  });

  test('a press on the invoker leaves its popover to the click', () {
    final h = _load();
    h.run('p.showPopover();');
    _out(h);
    h.dispatch('mousedown', h.byId('b'));
    h.dispatch('mouseup', h.byId('b'));
    expect(h.show('result = p.matches(":popover-open")'), 'true');
  });

  test('Escape closes the topmost auto popover and leaves manual ones', () {
    final h = _load();
    h.run('m.showPopover(); q.showPopover(); qc.showPopover();');
    expect(h.runtime.closeRequest(), isTrue);
    expect(
      h.show(
        'result = [q.matches(":popover-open"), qc.matches(":popover-open")]',
      ),
      '[ true, false ]',
    );
    expect(h.runtime.closeRequest(), isTrue);
    expect(h.runtime.closeRequest(), isFalse);
    expect(h.show('result = m.matches(":popover-open")'), 'true');
  });

  test('a popover turned manual while showing is hidden', () {
    final h = _load();
    h.run('p.showPopover(); p.setAttribute("popover", "manual");');
    expect(h.show('result = p.matches(":popover-open")'), 'false');
  });
}
