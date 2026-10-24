import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

// Expectations recorded from Chrome.
const _page = '''
<style>
@property --len { syntax: '<length>'; inherits: false; initial-value: 4px; }
@property --col { syntax: '<color>'; inherits: true; initial-value: red; }
@property --num { syntax: '<number>'; inherits: false; initial-value: 0; }
@property --pct { syntax: '<percentage>'; inherits: false; initial-value: 0%; }
@property --ang { syntax: '<angle>'; inherits: false; initial-value: 0deg; }
@property --int { syntax: '<integer>'; inherits: false; initial-value: 0; }
@property --any { syntax: '*'; inherits: false; }
@property --lp { syntax: '<length-percentage>'; inherits: false; initial-value: 0px; }
@property --time { syntax: '<time>'; inherits: false; initial-value: 0s; }
:root { --a: 1px; --b:   spaced  value  ; --c: var(--a) var(--a); }
#x { --len: 2em; --col: rgb(0 128 0); --num: calc(1 + 2); --pct: 50%;
  --ang: 0.5turn; --int: calc(2.6); --lp: calc(10px + 5%); --time: 200ms;
  --empty:; --d: { a: b }; font-size: 10px; --upper: Red; --n: 3.50; }
#y { --len: 1in; }
</style>
<div id=x><span id=y></span></div>
''';

String _run(String source) {
  final dom = DomHarness(_page);
  final shown = dom.run(source);
  if (dom.reports.isNotEmpty) return dom.reports.first;
  return '$shown';
}

void main() {
  test('getPropertyValue reads custom properties as Chrome computes them', () {
    expect(
      _run(r'''
        const cs = getComputedStyle(document.getElementById('x'));
        result = ['--a', '--b', '--c', '--empty', '--d', '--upper', '--n',
          '--missing', '--A'].map((p) => p + '=[' + cs.getPropertyValue(p) + ']').join(' ');
      '''),
      '--a=[1px] --b=[spaced  value] --c=[1px 1px] --empty=[] --d=[{ a: b }] '
      '--upper=[Red] --n=[3.50] --missing=[] --A=[]',
    );
  });

  test('registered properties compute to their type', () {
    expect(
      _run(r'''
        const cs = getComputedStyle(document.getElementById('x'));
        const cy = getComputedStyle(document.getElementById('y'));
        result = [
          ...['--len', '--col', '--num', '--pct', '--ang', '--int', '--lp',
            '--time', '--any'].map((p) => p + '=[' + cs.getPropertyValue(p) + ']'),
          ...['--len', '--col', '--num'].map((p) => 'y' + p + '=[' + cy.getPropertyValue(p) + ']'),
        ].join(' ');
      '''),
      '--len=[20px] --col=[rgb(0, 128, 0)] --num=[3] --pct=[50%] '
      '--ang=[180deg] --int=[3] --lp=[calc(5% + 10px)] --time=[0.2s] --any=[] '
      'y--len=[96px] y--col=[rgb(0, 128, 0)] y--num=[0]',
    );
  });

  test('custom properties are listed after the standard ones', () {
    expect(
      _run(r'''
        const cy = getComputedStyle(document.getElementById('y'));
        const names = [];
        for (let i = 0; i < cy.length; i++) if (cy[i].startsWith('--')) names.push(cy[i]);
        const spread = [...cy].filter((n) => n.startsWith('--')).length;
        result = names.sort().join(',') + ' ' + spread + ' ' + cy[cy.length - 1].startsWith('--');
      '''),
      '--a,--ang,--b,--c,--col,--d,--empty,--int,--len,--lp,--n,--num,--pct,'
      '--time,--upper 15 true',
    );
  });

  test('an inline custom property reads back trimmed', () {
    expect(
      _run(r'''
        const el = document.getElementById('x');
        el.style.setProperty('--inl', ' 5px ');
        result = '[' + getComputedStyle(el).getPropertyValue('--inl') + '] [' +
          el.style.getPropertyValue('--inl') + ']';
      '''),
      '[5px] [5px]',
    );
  });
}
