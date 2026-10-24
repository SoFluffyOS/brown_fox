import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

// Expectations recorded from Chrome.
const _page = '''
<form id="f">
<input id="t" value="a">
<input id="c" type="checkbox" checked>
<input id="c2" type="checkbox">
<input id="r1" type="radio" name="g" checked><input id="r2" type="radio" name="g">
<select id="s"><option id="o1">1</option><option id="o2" selected>2</option></select>
<textarea id="ta">hi</textarea>
</form>
''';

String _run(String source) {
  final dom = DomHarness(_page);
  final shown = dom.run(
    'const \$ = (id) => document.getElementById(id);$source',
  );
  if (dom.reports.isNotEmpty) return dom.reports.first;
  return '$shown';
}

void main() {
  test('value leaves the value attribute, which stays the default', () {
    expect(
      _run('''
        const t = \$('t');
        t.value = 'b';
        const first = [t.value, t.getAttribute('value'), t.defaultValue].join();
        t.setAttribute('value', 'z');
        const second = [t.value, t.defaultValue].join();
        t.defaultValue = 'q';
        const fresh = document.createElement('input');
        fresh.setAttribute('value', 'v');
        const followed = fresh.value;
        fresh.setAttribute('value', 'w');
        result = [first, second, t.value, t.getAttribute('value'), followed,
          fresh.value].join(' ');
      '''),
      'b,a,a b,z b q v w',
    );
  });

  test('checked leaves the checked attribute once set', () {
    expect(
      _run('''
        const c = \$('c'), c2 = \$('c2');
        c.checked = false;
        const first = [c.checked, c.hasAttribute('checked'), c.defaultChecked].join();
        c2.setAttribute('checked', '');
        const followed = c2.checked;
        c2.checked = false;
        c2.setAttribute('checked', '');
        c2.removeAttribute('checked');
        c2.setAttribute('checked', '');
        \$('r2').checked = true;
        result = [first, followed, c2.checked, \$('r1').checked,
          \$('r1').hasAttribute('checked'), \$('r2').hasAttribute('checked')].join(' ');
      '''),
      'false,true,true true false false true false',
    );
  });

  test('selected leaves the selected attribute once set', () {
    expect(
      _run('''
        \$('o1').selected = true;
        const first = [\$('o1').selected, \$('o1').hasAttribute('selected'),
          \$('o2').selected, \$('o2').defaultSelected, \$('s').value].join();
        \$('o2').setAttribute('selected', '');
        result = first + ' ' + [\$('o2').selected, \$('s').value].join();
      '''),
      'true,false,false,true,1 false,1',
    );
  });

  test('a textarea value leaves its text, which stays the default', () {
    expect(
      _run('''
        const ta = \$('ta');
        ta.value = 'yo';
        const first = [ta.value, ta.textContent, ta.defaultValue].join();
        ta.textContent = 'new';
        result = first + ' ' + [ta.value, ta.defaultValue].join();
      '''),
      'yo,hi,hi yo,new',
    );
  });

  test('reset puts the defaults back and clears the dirty flags', () {
    expect(
      _run('''
        const t = \$('t'), c = \$('c'), c2 = \$('c2'), ta = \$('ta');
        t.value = 'b'; t.defaultValue = 'q';
        c.checked = false;
        c2.checked = false; c2.setAttribute('checked', '');
        \$('r2').checked = true;
        \$('o1').selected = true;
        ta.value = 'yo'; ta.textContent = 'new';
        \$('f').reset();
        const after = [t.value, c.checked, c2.checked, \$('r1').checked,
          \$('r2').checked, \$('o1').selected, \$('o2').selected, ta.value,
          \$('s').value].join();
        t.value = 'c'; t.setAttribute('value', 'd');
        result = after + ' ' + t.value;
      '''),
      'q,true,true,true,false,false,true,new,2 c',
    );
  });

  test('cloning a control copies its live state', () {
    expect(
      _run('''
        const t = \$('t');
        t.value = 'live';
        \$('c').checked = false;
        result = [t.cloneNode().value, \$('c').cloneNode().checked].join();
      '''),
      'live,false',
    );
  });
}
