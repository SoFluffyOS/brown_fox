import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String _run(String source) {
  final dom = DomHarness(
    '<style>.red { color: rgb(255, 0, 0); } #box::before { content: "x"; '
    'color: rgb(1, 2, 3); }</style><div id="box"><span id="s1">one</span></div>',
  );
  final shown = dom.show(source);
  if (dom.reports.isNotEmpty) return dom.reports.first;
  return shown;
}

void main() {
  test('a style a script just set reads back at once', () {
    expect(
      _run('''
        const box = document.getElementById('box');
        const style = getComputedStyle(box);
        box.style.color = 'rgb(10, 20, 30)';
        const inline = style.color;
        box.style.color = '';
        box.classList.add('red');
        const byClass = style.color;
        box.style.fontSize = '2em';
        box.hidden = true;
        result = [inline, byClass, getComputedStyle(document.getElementById('s1')).color,
          style.fontSize, style.display].join(' | ');
      '''),
      "'rgb(10, 20, 30) | rgb(255, 0, 0) | rgb(255, 0, 0) | 32px | none'",
    );
  });

  test('a sheet a script adds applies before the next read', () {
    expect(
      _run('''
        const sheet = document.createElement('style');
        sheet.textContent = '#s1 { color: rgb(9, 8, 7) }';
        document.head.appendChild(sheet);
        result = getComputedStyle(document.getElementById('s1')).color;
      '''),
      "'rgb(9, 8, 7)'",
    );
  });

  test('pseudo-elements have their own computed style', () {
    expect(
      _run('''
        const box = document.getElementById('box');
        result = [getComputedStyle(box, '::before').content,
          getComputedStyle(box, ':before').color,
          getComputedStyle(box, '::after').content].join(' | ');
      '''),
      "'\"x\" | rgb(1, 2, 3) | none'",
    );
  });

  test('a computed style lists its properties and cannot be changed', () {
    expect(
      _run('''
        const style = getComputedStyle(document.getElementById('box'));
        let write, set;
        try { style.color = 'red'; } catch (e) { write = e.name; }
        try { style.setProperty('color', 'red'); } catch (e) { set = e.name; }
        style.custom = 1;
        result = [style.length > 50, typeof style.item(0), write, set, style.custom,
          getComputedStyle(document.createElement('div')).display].join();
      '''),
      "'true,string,NoModificationAllowedError,NoModificationAllowedError,1,'",
    );
  });

  test('a box shorthand reads back the shortest way', () {
    expect(
      _run('''
        const box = document.getElementById('box');
        const style = getComputedStyle(box);
        const read = (value) => { box.style.margin = value; return style.margin; };
        result = [read('1px'), read('1px 2px'), read('1px 2px 3px'), read('1px 2px 3px 4px'),
          style.marginRight].join(' | ');
      '''),
      "'1px | 1px 2px | 1px 2px 3px | 1px 2px 3px 4px | 2px'",
    );
  });
}
