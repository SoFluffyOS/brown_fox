import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

// Expectations recorded from Chrome.
const _page = '''
<form id=f>
<input id=req required>
<input id=num type=number min=1 max=5 value=3>
<input id=ph placeholder=x>
<input id=c2 type=checkbox>
<fieldset id=fs disabled><input id=inner></fieldset>
</form>
''';

void main() {
  test('element.matches follows the live state script sets', () {
    final dom = DomHarness(_page);
    final shown = dom.run(r'''
      const $ = (id) => document.getElementById(id);
      const m = (id, sel) => $(id).matches(sel) ? 1 : 0;
      const out = [];
      $('num').value = '9';
      out.push([m('num', ':in-range'), m('num', ':out-of-range'), m('num', ':invalid')].join(''));
      $('num').value = '';
      out.push([m('num', ':in-range'), m('num', ':out-of-range')].join(''));
      $('ph').value = 'x';
      out.push(m('ph', ':placeholder-shown'));
      $('c2').indeterminate = true;
      out.push(m('c2', ':indeterminate'));
      $('req').setCustomValidity('no');
      $('req').value = 'x';
      out.push([m('req', ':invalid'), m('f', ':invalid'), m('fs', ':invalid')].join(''));
      $('inner').required = true;
      out.push([m('fs', ':invalid'), m('inner', ':invalid'), m('inner', ':required')].join(''));
      const r3 = document.createElement('input');
      r3.type = 'radio'; r3.name = 'q'; r3.required = true;
      document.body.append(r3);
      out.push([r3.matches(':invalid') ? 1 : 0, r3.matches(':required') ? 1 : 0].join(''));
      const sel = document.createElement('select');
      sel.required = true;
      sel.innerHTML = '<option value="">x</option><option>y</option>';
      document.body.append(sel);
      out.push([sel.matches(':invalid') ? 1 : 0, sel.options[0].matches(':default') ? 1 : 0,
        sel.options[0].matches(':checked') ? 1 : 0].join(''));
      const sub = document.createElement('form');
      sub.innerHTML = '<button id=s1>a</button><button id=s2>b</button><input type=submit id=s3>';
      document.body.append(sub);
      out.push(['#s1', '#s2', '#s3'].map((id) => sub.querySelector(id).matches(':default') ? 1 : 0).join(''));
      result = out.join(' ');
    ''');
    expect(dom.reports, isEmpty);
    expect(shown, '011 10 0 1 110 001 11 101 100');
  });
}
