import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

// Expectations recorded from headless Chrome 155.
const _page = '''
<table id=t><thead id=th><tr id=tr><th id=h>h</th></tr></thead>
<tbody id=tb><tr><td id=td>c</td></tr></tbody><tfoot id=tf></tfoot></table>
<div id=a style="line-height:1.8;font-size:16px">x</div>
<div id=k style="font-family:Foo   Bar,  baz">x</div>
<div id=d style="font-family:'Open Sans','Segoe UI',system-ui,-apple-system">x</div>
<span id=s>s</span><search id=se></search><bdo id=bd></bdo>
''';

void main() {
  test('table row groups report their display as written', () {
    final dom = DomHarness(_page);
    final shown = dom.run(r'''
      const d = (id) => getComputedStyle(document.getElementById(id)).display;
      var result = ['t', 'th', 'tr', 'tb', 'tf', 'td', 'h'].map(d).join(' ');
    ''');
    expect(
      shown,
      'table table-header-group table-row table-row-group '
      'table-footer-group table-cell table-cell',
    );
  });

  test('a row group set by a style rule is reported and still lays out', () {
    final dom = DomHarness(
      '<style>.g{display:table-footer-group}</style><div id=a class=g></div>',
    );
    expect(
      dom.run(
        "var result = getComputedStyle(document.getElementById('a')).display",
      ),
      'table-footer-group',
    );
  });

  test('a line height given as a number resolves to pixels', () {
    final dom = DomHarness(_page);
    expect(
      dom.run(
        "var result = getComputedStyle(document.getElementById('a')).lineHeight",
      ),
      '28.8px',
    );
  });

  test('font families keep one space inside a name and quote it', () {
    final dom = DomHarness(_page);
    final shown = dom.run(r'''
      const f = (id) => getComputedStyle(document.getElementById(id)).fontFamily;
      var result = ['k', 'd'].map(f).join('\n');
    ''');
    expect(
      shown,
      '"Foo Bar", baz\n"Open Sans", "Segoe UI", system-ui, -apple-system',
    );
  });

  test('block elements isolate their text direction, search is a block', () {
    final dom = DomHarness(_page);
    final shown = dom.run(r'''
      const u = (id) => {
        const s = getComputedStyle(document.getElementById(id));
        return s.unicodeBidi + '/' + s.display + '/' + s.boxSizing;
      };
      var result = ['a', 's', 'se', 'bd', 'tb', 't'].map(u).join(' ');
    ''');
    expect(
      shown,
      'isolate/block/content-box normal/inline/content-box '
      'isolate/block/content-box isolate-override/inline/content-box '
      'isolate/table-row-group/content-box isolate/table/border-box',
    );
  });

  test('letter spacing is normal until a rule gives it a length', () {
    final dom = DomHarness(
      '<div id=a>x</div><div id=b style="letter-spacing:0">x</div>'
      '<div id=c style="letter-spacing:normal;word-spacing:normal">x</div>'
      '<div id=d style="letter-spacing:2px;word-spacing:3px"><i id=e>y</i></div>',
    );
    final shown = dom.run(r'''
      const f = (id) => {
        const s = getComputedStyle(document.getElementById(id));
        return s.letterSpacing + ' ' + s.wordSpacing;
      };
      var result = ['a', 'b', 'c', 'd', 'e'].map(f).join('|');
    ''');
    expect(shown, 'normal 0px|0px 0px|normal 0px|2px 3px|2px 3px');
  });
}
