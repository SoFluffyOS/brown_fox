import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

// Expectations recorded from headless Chrome 155.
const _page = '''
<style>
#t::placeholder{color:red;font-style:italic;opacity:.5;font-size:20px;letter-spacing:3px;text-transform:uppercase}
#u{color:blue}
.v::placeholder{color:green}
</style>
<input id=a placeholder=hello><input id=t placeholder=hello><input id=u placeholder=x>
<textarea id=w placeholder=ta></textarea><input id=x class=v placeholder=x>
<div id=dv>d</div>
''';

void main() {
  test('getComputedStyle with ::placeholder reads the placeholder style', () {
    final dom = DomHarness(_page);
    final shown = dom.run(r'''
      const $ = (id) => document.getElementById(id);
      const read = (id) => {
        const s = getComputedStyle($(id), '::placeholder');
        return [s.color, s.fontStyle, s.opacity, s.fontSize, s.letterSpacing, s.textTransform].join('|');
      };
      var result = ['a', 't', 'u', 'w', 'x', 'dv'].map(read).join('\n');
    ''');
    expect(shown.toString().split('\n'), [
      'rgb(117, 117, 117)|normal|1|13.3333px|normal|none',
      'rgb(255, 0, 0)|italic|0.5|20px|3px|uppercase',
      'rgb(117, 117, 117)|normal|1|13.3333px|normal|none',
      'rgb(117, 117, 117)|normal|1|13.3333px|normal|none',
      'rgb(0, 128, 0)|normal|1|13.3333px|normal|none',
      'rgb(0, 0, 0)|normal|1|16px|normal|none',
    ]);
  });

  test('a pseudo-element selector matches no element', () {
    final dom = DomHarness(_page);
    final shown = dom.run(r'''
      const a = document.getElementById('a');
      var result = ['::placeholder', '::before', 'input::placeholder']
        .map((s) => a.matches(s) + '/' + document.querySelectorAll(s).length)
        .join(' ');
    ''');
    expect(shown, 'false/0 false/0 false/0');
  });
}
