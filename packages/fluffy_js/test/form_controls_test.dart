import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

const _page = '''
<form id="f" action="/go" method="post">
  <input id="i1" name="user" value="v1" required>
  <input id="i2" type="number" name="n" value="5" min="1" max="10">
  <input id="cb" type="checkbox" name="c" value="on1" checked>
  <input id="r1" type="radio" name="r" value="x">
  <input id="r2" type="radio" name="r" value="y" checked>
  <select id="sel" name="s"><option value="a">A</option>
    <option value="b" selected>B</option>
    <optgroup label="g"><option>  C  c </option></optgroup></select>
  <select id="msel" name="m" multiple><option value="1" selected>1</option>
    <option value="2">2</option><option value="3" selected>3</option></select>
  <textarea id="ta" name="t">hello</textarea>
  <button id="btn" name="b" value="bv">Go</button>
  <fieldset id="fs" disabled><input id="i3" name="inner" value="iv"></fieldset>
  <output id="out" name="o">0</output>
</form>
<input id="email" type="email" value="bad">
<input id="txt" value="abcdef">
<input id="dt" type="date" value="2024-03-05">
<input id="file" type="file">
<label id="lab" for="i1">L</label>
''';

String _run(String source) {
  final dom = DomHarness(_page);
  final shown = dom.show(source);
  if (dom.reports.isNotEmpty) return dom.reports.first;
  return shown;
}

void main() {
  group('select', () {
    test('lists its options and the selected one', () {
      expect(
        _run('''
          const s = document.getElementById('sel');
          result = [s.type, s.length, s.options.length, s.selectedIndex, s.value,
            s.options[2].text, s.options[2].index, s.item(0).value,
            Object.prototype.toString.call(s.options), s.options === s.options,
            document.getElementById('msel').type,
            [...document.getElementById('msel').selectedOptions].map(o => o.value).join('+'),
          ].join();
        '''),
        "'select-one,3,3,1,b,C c,2,a,[object HTMLOptionsCollection],true,"
        "select-multiple,1+3'",
      );
    });

    test('add and remove options by index or element', () {
      expect(
        _run('''
          const s = document.getElementById('sel');
          s.add(new Option('D', 'd'));
          s.add(new Option('Z', 'z'), 0);
          s.add(new Option('Y', 'y'), s.options[1]);
          s.options.add(new Option('E', 'e'));
          const afterAdd = [...s.options].map(o => o.value).join('');
          s.remove(0);
          s.options.remove(0);
          result = [afterAdd, [...s.options].map(o => o.value).join(''), s.value].join(' ');
        '''),
        "'zyabC cde abC cde b'",
      );
    });

    test('length and index assignment add, replace and drop options', () {
      expect(
        _run('''
          const s = document.getElementById('sel');
          s.options[0] = new Option('N', 'n');
          const replaced = s.options[0].value + s.length;
          s.options[1] = null;
          const dropped = s.length;
          s.length = 4;
          const grown = s.length + ':' + s.options[3].value;
          s.options.length = 1;
          result = [replaced, dropped, grown, s.length].join(' ');
        '''),
        "'n3 2 4: 1'",
      );
    });

    test('a value or index that matches nothing selects nothing', () {
      expect(
        _run('''
          const s = document.getElementById('sel');
          s.value = 'nope';
          const none = [s.selectedIndex, s.value].join('/');
          s.selectedIndex = 0;
          const first = s.value;
          s.selectedIndex = -1;
          result = [none, first, s.value, s.selectedIndex].join(' ');
        '''),
        "'-1/ a  -1'",
      );
    });

    test('Option arguments set the default and the current selection', () {
      expect(
        _run('''
          const a = new Option('T', 'v', true, false);
          const b = new Option('T', 'v', false, true);
          result = [a.text, a.value, a.defaultSelected, a.selected,
            b.defaultSelected, b.selected, a instanceof HTMLOptionElement].join();
        '''),
        "'T,v,true,false,false,true,true'",
      );
    });

    test('add rejects what is not an option', () {
      expect(
        _run('''
          let name;
          try { document.getElementById('sel').add(document.createElement('div')); }
          catch (error) { name = error.name; }
          result = name;
        '''),
        "'TypeError'",
      );
    });
  });

  group('form', () {
    test('elements and named access', () {
      expect(
        _run('''
          const f = document.getElementById('f');
          const radios = f.elements.r;
          result = [f.elements.length, f.length, f[0].id, f.user.id, f.elements.n.id,
            Object.prototype.toString.call(f.elements),
            Object.prototype.toString.call(radios), radios.length, radios.value,
            f.elements.namedItem('s').id, f.action.endsWith('/go'), f.method,
            f.enctype].join();
        '''),
        "'12,12,i1,i1,i2,[object HTMLFormControlsCollection],"
        '[object RadioNodeList],2,y,sel,true,post,'
        "application/x-www-form-urlencoded'",
      );
    });

    test('a RadioNodeList value checks the matching radio', () {
      expect(
        _run('''
          document.getElementById('f').elements.r.value = 'x';
          result = [document.getElementById('r1').checked, document.getElementById('r2').checked].join();
        '''),
        "'true,false'",
      );
    });

    test('reset fires a cancelable event and restores the defaults', () {
      expect(
        _run('''
          const f = document.getElementById('f');
          const byId = (id) => document.getElementById(id);
          byId('i1').value = 'changed'; byId('cb').checked = false; byId('r1').checked = true;
          byId('sel').selectedIndex = 0; byId('ta').value = 'zz'; byId('out').value = '9';
          let cancel = true;
          f.addEventListener('reset', (event) => { if (cancel) event.preventDefault(); });
          f.reset();
          const kept = byId('i1').value;
          cancel = false;
          f.reset();
          result = [kept, byId('i1').value, byId('cb').checked, byId('r1').checked, byId('r2').checked,
            byId('sel').value, byId('ta').value, byId('out').value].join();
        '''),
        "'changed,v1,true,false,true,b,hello,0'",
      );
    });

    test('requestSubmit checks the controls and names the submitter', () {
      expect(
        _run('''
          const f = document.getElementById('f');
          const log = [];
          f.addEventListener('submit', (event) => {
            log.push([event.submitter && event.submitter.id, event instanceof SubmitEvent,
              event.cancelable].join(':'));
            event.preventDefault();
          });
          f.requestSubmit();
          f.requestSubmit(document.getElementById('btn'));
          document.getElementById('i1').value = '';
          f.requestSubmit();
          let error;
          try { f.requestSubmit(document.getElementById('i2')); } catch (e) { error = e.name; }
          result = log.concat(error).join(' ');
        '''),
        "':true:true btn:true:true TypeError'",
      );
    });

    test('a submit button click is blocked by an invalid control', () {
      expect(
        _run('''
          const f = document.getElementById('f');
          let submitted = 0, invalid = 0;
          f.addEventListener('submit', (event) => { submitted++; event.preventDefault(); });
          document.getElementById('i1').addEventListener('invalid', () => invalid++);
          document.getElementById('i1').value = '';
          document.getElementById('btn').click();
          result = [submitted, invalid].join();
        '''),
        "'0,1'",
      );
    });
  });

  group('input', () {
    test('types fall back to text and values are sanitized', () {
      expect(
        _run('''
          const make = (type, value) => { const i = document.createElement('input');
            i.setAttribute('type', type); i.value = value; return i.value; };
          const bogus = document.createElement('input'); bogus.type = 'Bogus';
          result = [bogus.type, make('CHECKBOX', 'q'), make('number', 'abc'),
            make('number', '1e3'), make('range', '150'), make('range', 'x'),
            make('color', '#ABCDEF'), make('email', '  a@b.c '), make('date', '2024-02-30'),
            make('text', 'a\\nb')].join();
        '''),
        "'text,q,,1e3,100,50,#abcdef,a@b.c,,ab'",
      );
    });

    test('defaultValue keeps the attribute after the value changes', () {
      expect(
        _run('''
          const i = document.getElementById('i1');
          const before = i.defaultValue;
          i.value = 'typed';
          i.defaultValue = 'dv';
          result = [before, i.value, i.defaultValue].join();
        '''),
        "'v1,typed,dv'",
      );
    });

    test('valueAsNumber, valueAsDate and stepping', () {
      expect(
        _run('''
          const n = document.getElementById('i2');
          const d = document.getElementById('dt');
          const before = n.valueAsNumber;
          n.stepUp(); n.stepUp(2); const up = n.value;
          n.stepUp(100); const capped = n.value;
          n.valueAsNumber = 3;
          const date = d.valueAsDate;
          d.valueAsDate = new Date(Date.UTC(2020, 0, 2));
          let text;
          try { document.getElementById('i1').valueAsNumber = 1; } catch (e) { text = e.name; }
          result = [before, up, capped, n.value, d.valueAsNumber, date.getUTCDate(), d.value,
            isNaN(document.getElementById('i1').valueAsNumber), text].join();
        '''),
        "'5,8,10,3,1577923200000,5,2020-01-02,true,InvalidStateError'",
      );
    });

    test('text selection', () {
      expect(
        _run('''
          const t = document.getElementById('txt');
          t.select(); const all = [t.selectionStart, t.selectionEnd].join('-');
          t.setSelectionRange(1, 3, 'backward');
          const range = [t.selectionStart, t.selectionEnd, t.selectionDirection].join('-');
          t.setSelectionRange(2, 100);
          const clamped = t.selectionEnd;
          t.setRangeText('XY', 1, 3, 'select');
          const replaced = [t.value, t.selectionStart, t.selectionEnd].join('-');
          const e = document.getElementById('email');
          let error;
          try { e.setSelectionRange(0, 1); } catch (x) { error = x.name; }
          result = [all, range, clamped, replaced, e.selectionStart, error].join();
        '''),
        "'0-6,1-3-backward,6,aXYdef-1-3,,InvalidStateError'",
      );
    });

    test('files, labels and checkbox defaults', () {
      expect(
        _run('''
          const file = document.getElementById('file');
          const cb = document.getElementById('cb');
          cb.checked = false;
          const r1 = document.getElementById('r1');
          r1.defaultChecked = true;
          result = [Object.prototype.toString.call(file.files), file.files.length,
            document.getElementById('i1').files, cb.defaultChecked,
            r1.checked, document.getElementById('r2').checked,
            document.getElementById('i1').labels.length,
            document.getElementById('lab').control.id,
            document.getElementById('i1').size, document.getElementById('i1').maxLength].join();
        '''),
        "'[object FileList],0,,true,true,false,1,i1,20,-1'",
      );
    });
  });

  group('textarea and button', () {
    test('textarea value, default and length', () {
      expect(
        _run('''
          const t = document.getElementById('ta');
          t.value = 'a\\r\\nb';
          result = [t.type, t.value.length, t.textLength, t.defaultValue, t.rows, t.cols].join();
        '''),
        "'textarea,3,3,hello,2,20'",
      );
    });

    test('button type defaults to submit', () {
      expect(
        _run('''
          const b = document.createElement('button');
          const odd = document.createElement('button'); odd.type = 'bogus';
          const btn = document.getElementById('btn');
          result = [b.type, odd.type, btn.value, btn.form.id, btn.labels.length,
            btn.formNoValidate].join();
        '''),
        "'submit,submit,bv,f,0,false'",
      );
    });
  });

  group('constraint validation', () {
    test('required, type, pattern, range and step', () {
      expect(
        _run('''
          const i = (html) => { const d = document.createElement('div'); d.innerHTML = html; return d.firstChild; };
          const flags = (el) => ['valueMissing', 'typeMismatch', 'patternMismatch',
            'rangeUnderflow', 'rangeOverflow', 'stepMismatch'].filter(k => el.validity[k]).join('+') || 'ok';
          result = [
            flags(i('<input required>')), flags(i('<input type=email value=bad>')),
            flags(i('<input type=email value=a@b>')), flags(i('<input pattern="[a-z]+" value=ABC>')),
            flags(i('<input type=number min=1 max=3 value=9>')), flags(i('<input type=number min=1 value=0>')),
            flags(i('<input type=number value=2.5>')), flags(i('<input type=checkbox required>')),
            flags(i('<input type=url value=nope>')),
          ].join(' ');
        '''),
        "'valueMissing typeMismatch ok patternMismatch rangeOverflow "
        "rangeUnderflow stepMismatch valueMissing typeMismatch'",
      );
    });

    test('messages, custom validity and the invalid event', () {
      expect(
        _run('''
          const i1 = document.getElementById('i1');
          const email = document.getElementById('email');
          let fired = 0;
          i1.addEventListener('invalid', (event) => { fired++; });
          i1.value = '';
          const missing = [i1.checkValidity(), i1.validity.valueMissing, i1.validationMessage].join('|');
          i1.value = 'ok';
          i1.setCustomValidity('nope');
          const custom = [i1.checkValidity(), i1.validity.customError, i1.validationMessage].join('|');
          i1.setCustomValidity('');
          result = [missing, custom, i1.checkValidity(), fired, email.validationMessage,
            Object.prototype.toString.call(i1.validity)].join(' ');
        '''),
        '"false|true|Please fill out this field. false|true|nope true 2 '
        "Please include an '@' in the email address. 'bad' is missing an '@'. "
        '[object ValidityState]"',
      );
    });

    test(
      'willValidate skips disabled, read-only and non-submitting controls',
      () {
        expect(
          _run('''
          const make = (html) => { const d = document.createElement('div'); d.innerHTML = html; return d.firstChild; };
          result = [document.getElementById('i3').willValidate, make('<input readonly>').willValidate,
            make('<input type=hidden>').willValidate, make('<button type=button></button>').willValidate,
            make('<input type=submit>').willValidate, make('<select></select>').willValidate,
            document.getElementById('out').willValidate].join();
        '''),
          "'false,false,false,false,true,true,false'",
        );
      },
    );

    test('a form checks all its controls', () {
      expect(
        _run('''
          const f = document.getElementById('f');
          const before = f.checkValidity();
          document.getElementById('i1').value = '';
          result = [before, f.checkValidity(), f.reportValidity()].join();
        '''),
        "'true,false,false'",
      );
    });
  });

  group('FormData from a form', () {
    test('takes the submitter and fires formdata', () {
      expect(
        _run('''
          const f = document.getElementById('f');
          let seen;
          f.addEventListener('formdata', (event) => { seen = event.formData.get('user'); });
          const data = new FormData(f, document.getElementById('btn'));
          result = [data.get('b'), data.get('s'), data.getAll('m').join('+'), seen].join();
        '''),
        "'bv,b,1+3,v1'",
      );
    });
  });

  test('li, meter and progress values are numbers', () {
    expect(
      _run('''
        const li = document.createElement('li'); li.setAttribute('value', '3');
        const meter = document.createElement('meter'); meter.value = 0.25;
        const progress = document.createElement('progress');
        const bare = progress.position;
        progress.max = 4; progress.value = 1;
        result = [li.value, meter.value, meter.max, bare, progress.position,
          document.createElement('div').value].join();
      '''),
      "'3,0.25,1,-1,0.25,'",
    );
  });
}
