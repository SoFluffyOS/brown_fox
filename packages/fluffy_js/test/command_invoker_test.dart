import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

const _page = '''
<html><body>
<button id="b" commandfor="d" command="show-modal">go</button>
<dialog id="d"><button id="x" commandfor="d" command="close">x</button></dialog>
<div id="p" popover>pop</div>
<div id="o"></div>
</body></html>
''';

DomHarness _load([String html = _page]) {
  final harness = DomHarness(html)..load();
  harness.run(
    'for (const id of ["b","d","x","p","o"]) { window[id] = document.getElementById(id); }'
    'window.out = [];'
    'for (const el of [d, p, o]) {'
    '  el.addEventListener("command", e => out.push("command:" + e.command + "@" + el.id'
    '    + " src=" + (e.source && e.source.id) + " bubbles=" + e.bubbles'
    '    + " cancelable=" + e.cancelable + " composed=" + e.composed));'
    '}'
    'for (const el of [d, p]) {'
    '  el.addEventListener("beforetoggle", e => out.push("beforetoggle:" + e.oldState + ">" + e.newState + "@" + el.id));'
    '}'
    'd.addEventListener("cancel", () => out.push("cancel"));'
    'b.addEventListener("click", () => out.push("click"));',
  );
  return harness;
}

String _out(DomHarness harness) {
  final shown = harness.show('result = out.splice(0).join(" | ")');
  return shown.substring(1, shown.length - 1);
}

void main() {
  test('command reads as a known command in lower case, or a custom one', () {
    final h = _load();
    expect(
      h.show(
        'result = ["bogus", "SHOW-MODAL", "--Custom", "", "  close", "Show-Popover"]'
        '.map(v => { b.setAttribute("command", v); return b.command; })',
      ),
      "[ '', 'show-modal', '--Custom', '', '', 'show-popover' ]",
    );
  });

  test('commandForElement names an element and clears with null', () {
    final h = _load();
    expect(
      h.show(
        'result = (() => { const r = []; b.commandForElement = p;'
        'r.push(b.getAttribute("commandfor"), b.commandForElement === p);'
        'b.setAttribute("commandfor", "nope"); r.push(b.commandForElement);'
        'b.commandForElement = null; r.push(b.getAttribute("commandfor"));'
        'return r; })()',
      ),
      "[ '', true, null, null ]",
    );
  });

  test('show-modal: the click, then the command, then the dialog opens', () {
    final h = _load();
    h.run('b.click()');
    expect(
      _out(h),
      'click | command:show-modal@d src=b bubbles=false cancelable=true '
      'composed=true | beforetoggle:closed>open@d',
    );
    expect(h.show('result = [d.open, d.matches(":modal")]'), '[ true, true ]');
  });

  test('close takes the value of the button, when it has one', () {
    final h = _load();
    h.run('d.showModal(); d.returnValue = "prev";');
    h.run('x.click()');
    expect(h.show('result = [d.open, d.returnValue]'), "[ false, 'prev' ]");
    h.run('d.showModal(); x.setAttribute("value", "ok"); x.click();');
    expect(h.show('result = [d.open, d.returnValue]'), "[ false, 'ok' ]");
  });

  test('request-close asks first, and does nothing to a closed dialog', () {
    final h = _load();
    h.run('b.setAttribute("command", "request-close"); b.click();');
    expect(
      _out(h),
      'click | command:request-close@d src=b bubbles=false '
      'cancelable=true composed=true',
    );
    h.run('d.showModal(); out.length = 0; b.click();');
    expect(
      _out(h),
      'click | command:request-close@d src=b bubbles=false cancelable=true '
      'composed=true | cancel | beforetoggle:open>closed@d',
    );
    expect(h.show('result = d.open'), 'false');
  });

  test(
    'the popover commands show, hide and toggle, with the button as source',
    () {
      final h = _load();
      h.run(
        'b.setAttribute("commandfor", "p"); b.setAttribute("command", "show-popover");'
        'b.click();',
      );
      expect(h.show('result = p.matches(":popover-open")'), 'true');
      h.run(
        'b.setAttribute("command", "show-popover"); out.length = 0; b.click();',
      );
      expect(
        _out(h),
        'click | command:show-popover@p src=b bubbles=false cancelable=true '
        'composed=true',
      );
      h.run('b.setAttribute("command", "hide-popover"); b.click();');
      expect(h.show('result = p.matches(":popover-open")'), 'false');
      h.run(
        'b.setAttribute("command", "toggle-popover"); b.click(); b.click();',
      );
      expect(h.show('result = p.matches(":popover-open")'), 'false');
    },
  );

  test('a custom command only fires the event', () {
    final h = _load();
    h.run(
      'b.setAttribute("commandfor", "o"); b.setAttribute("command", "--my-cmd"); b.click();',
    );
    expect(
      _out(h),
      'click | command:--my-cmd@o src=b bubbles=false cancelable=true '
      'composed=true',
    );
  });

  test('a command a page cancels is not run', () {
    final h = _load();
    h.run(
      'b.setAttribute("commandfor", "p"); b.setAttribute("command", "toggle-popover");'
      'p.addEventListener("command", e => e.preventDefault()); b.click();',
    );
    expect(h.show('result = p.matches(":popover-open")'), 'false');
  });

  test('a dialog command at an element that is not a dialog is not sent', () {
    final h = _load();
    h.run(
      'b.setAttribute("commandfor", "p"); b.click(); out.length = 0;'
      'b.setAttribute("command", "close"); b.click();',
    );
    expect(_out(h), 'click');
    // A popover command at any HTML element is sent, and fails quietly.
    h.run(
      'b.setAttribute("commandfor", "o"); b.setAttribute("command", "toggle-popover"); b.click();',
    );
    expect(_out(h), contains('command:toggle-popover@o'));
  });

  test('no command, no target or a disabled button does nothing', () {
    final h = _load();
    h.run('b.setAttribute("command", "bogus"); b.click();');
    expect(_out(h), 'click');
    h.run(
      'b.setAttribute("command", "--x"); b.removeAttribute("commandfor"); b.click();',
    );
    expect(_out(h), 'click');
    h.run('b.setAttribute("commandfor", "o"); b.disabled = true; b.click();');
    expect(_out(h), '');
  });

  test('in a form only a button of type button invokes, and the rest submit', () {
    final h = _load();
    h.run(
      'const f = document.createElement("form"); document.body.appendChild(f);'
      'window.sent = []; f.addEventListener("submit", e => { e.preventDefault(); sent.push("submit"); });'
      'o.addEventListener("command", () => sent.push("command"));'
      'function mk(attrs) { const k = document.createElement("button");'
      ' for (const n in attrs) k.setAttribute(n, attrs[n]); f.appendChild(k); return k; }'
      'window.mk = mk;',
    );
    String run(String attrs) => h.show(
      'sent.length = 0; mk($attrs).click(); result = sent.join()',
    );
    expect(run('{ command: "--z", commandfor: "o" }'), "''");
    expect(
      run('{ type: "button", command: "--z", commandfor: "o" }'),
      "'command'",
    );
    expect(
      run('{ type: "submit", command: "--z", commandfor: "o" }'),
      "'submit'",
    );
    expect(run('{}'), "'submit'");
  });

  test('only a button invokes; an input or a link does not', () {
    final h = _load();
    h.run(
      'o.addEventListener("command", () => out.push("command"));'
      'for (const tag of ["input", "a"]) { const k = document.createElement(tag);'
      ' k.setAttribute("command", "--z"); k.setAttribute("commandfor", "o");'
      ' document.body.appendChild(k); k.click(); }',
    );
    expect(_out(h), isEmpty);
  });

  test('the target is looked for when the button is pressed, in its own tree', () {
    final h = _load();
    h.run(
      'const late = document.createElement("div"); late.id = "late";'
      'late.addEventListener("command", e => out.push("late:" + e.command));'
      'b.setAttribute("commandfor", "late"); b.setAttribute("command", "--r"); b.click();',
    );
    expect(_out(h), 'click');
    h.run('document.body.appendChild(late); b.click();');
    expect(_out(h), 'click | late:--r');
    h.run(
      'const host = document.createElement("div"); document.body.appendChild(host);'
      'const root = host.attachShadow({ mode: "open" });'
      'root.innerHTML = "<div id=inner></div>";'
      'root.getElementById("inner").addEventListener("command", () => out.push("inner"));'
      'b.setAttribute("commandfor", "inner"); b.click();',
    );
    expect(_out(h), 'click');
  });
}
