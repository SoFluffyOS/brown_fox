import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(DomHarness dom, String expression) =>
    '${dom.run('result = $expression;')}';

Future<void> settle(DomHarness dom) async {
  for (var round = 0; round < 6; round++) {
    await Future<void>.delayed(Duration.zero);
    dom.advance(5);
  }
}

DomHarness page() => DomHarness(
  '<html><body><div id="a" class="x">hi<br><b>b</b></div></body></html>',
);

void main() {
  group('XMLSerializer', () {
    test('closes every element and names the namespace once', () {
      final dom = page();
      expect(
        eval(
          dom,
          'new XMLSerializer().serializeToString(document.getElementById("a"))',
        ),
        '<div xmlns="http://www.w3.org/1999/xhtml" id="a" class="x">hi<br /><b>b</b></div>',
      );
    });

    test('empty HTML elements keep an end tag, svg children self-close', () {
      final dom = DomHarness('<html><body></body></html>');
      expect(
        dom.show(
          'const d = document.createElement("div"); d.innerHTML = "<p></p><svg><path d=\'M0 0\'></path></svg>"; result = new XMLSerializer().serializeToString(d)',
        ),
        '\'<div xmlns="http://www.w3.org/1999/xhtml"><p></p><svg xmlns="http://www.w3.org/2000/svg"><path d="M0 0"/></svg></div>\'',
      );
    });

    test('escapes text and attributes', () {
      final dom = page();
      dom.run('''
        const p = document.createElement('p');
        p.setAttribute('title', 'a"b<c');
        p.textContent = 'x < y & z';
        globalThis.out = new XMLSerializer().serializeToString(p);
      ''');
      expect(
        eval(dom, 'out'),
        '<p xmlns="http://www.w3.org/1999/xhtml" title="a&quot;b&lt;c">x &lt; y &amp; z</p>',
      );
    });

    test('svg gets the svg namespace and an existing xmlns is kept', () {
      final dom = page();
      dom.run('''
        const d = document.createElement('div');
        d.innerHTML = '<svg width="1"><path d="M0 0"/></svg>';
        globalThis.out = new XMLSerializer().serializeToString(d.firstChild);
      ''');
      expect(
        eval(dom, 'out'),
        '<svg xmlns="http://www.w3.org/2000/svg" width="1"><path d="M0 0"/></svg>',
      );
    });

    test('rejects non-nodes', () {
      final dom = page();
      expect(
        eval(
          dom,
          '(() => { try { new XMLSerializer().serializeToString({}); } catch (e) { return e.name; } })()',
        ),
        'TypeError',
      );
    });
  });

  test('Blob.stream yields the bytes', () async {
    final dom = page();
    dom.run('''
      globalThis.out = [];
      (async () => {
        const reader = new Blob(['abc']).stream().getReader();
        const { value } = await reader.read();
        out.push(value.length, value[0]);
      })();
    ''');
    await settle(dom);
    expect(eval(dom, 'out.join()'), '3,97');
  });

  test('CSS.supports accepts var() for known properties', () {
    final dom = page();
    expect(eval(dom, "CSS.supports('color', 'var(--x)')"), 'true');
    expect(eval(dom, "CSS.supports('nonsense-property', 'var(--x)')"), 'false');
    expect(eval(dom, "CSS.supports('(color: var(--x))')"), 'true');
  });

  test('entry and record classes exist before any entry is made', () {
    final dom = page();
    expect(eval(dom, 'typeof IntersectionObserverEntry'), 'function');
    expect(eval(dom, 'typeof ResizeObserverEntry'), 'function');
    expect(eval(dom, 'typeof MutationRecord'), 'function');
  });
}
