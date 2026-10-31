import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

// Expectations recorded from Chrome 155 (`element.style`).
String _run(String source) {
  final dom = DomHarness('<div id="d"></div>');
  final shown = dom.run(
    "const el = document.createElement('div'); document.body.append(el);"
    '$source',
  );
  if (dom.reports.isNotEmpty) return dom.reports.first;
  return '$shown';
}

const _longhands =
    'animation-duration: 1s; animation-timing-function: ease; '
    'animation-delay: 0s; animation-iteration-count: 1; '
    'animation-direction: normal; animation-fill-mode: none; '
    'animation-play-state: running; animation-name: f;';

void main() {
  group('the animation shorthand of an inline style', () {
    test('resets the timeline and the range', () {
      expect(
        _run('''
          el.style.animationTimeline = 'scroll()';
          el.style.animationRange = 'entry 10% exit';
          el.style.animation = 'f 1s';
          result = [el.style.animationTimeline, el.style.animationRange,
            el.style.cssText].join('|');
        '''),
        'auto|normal|animation: 1s ease 0s 1 normal none running f;',
      );
    });

    test('is written as its longhands while a timeline is set', () {
      expect(
        _run('''
          el.style.animation = 'f 1s';
          el.style.animationTimeline = 'scroll(root x)';
          result = [JSON.stringify(el.style.animation), el.style.cssText].join('|');
        '''),
        '""|$_longhands animation-timeline: scroll(root x); '
        'animation-range: normal;',
      );
    });

    test('is written as a shorthand again when they are all initial', () {
      expect(
        _run('''
          el.style.animation = 'f 1s';
          el.style.animationTimeline = 'view()';
          el.style.animationTimeline = 'auto';
          result = el.style.cssText;
        '''),
        'animation: 1s ease 0s 1 normal none running f;',
      );
    });

    test('lists the longhands it sets', () {
      expect(
        _run('''
          el.style.animation = 'f 1s';
          const names = [];
          for (let i = 0; i < el.style.length; i++) names.push(el.style[i]);
          result = names.length + ' ' + names.slice(7).join();
        '''),
        '11 animation-name,animation-timeline,animation-range-start,'
        'animation-range-end',
      );
    });

    test('puts a timeline written after it at the end of a parsed block', () {
      expect(
        _run('''
          el.style.cssText = 'animation: f 1s; animation-timeline: none';
          result = el.style.cssText;
        '''),
        '$_longhands animation-range: normal; animation-timeline: none;',
      );
    });

    test(
      'keeps an important declaration over a later one, last in the block',
      () {
        expect(
          _run('''
          el.style.cssText = 'animation-timeline: scroll() !important; animation: f 1s';
          result = el.style.cssText + '|' + el.style.animation;
        '''),
          '$_longhands animation-range: normal; '
          'animation-timeline: scroll() !important;|',
        );
      },
    );

    test('removes its longhands, the timeline and the range with it', () {
      expect(
        _run('''
          el.style.cssText = 'animation: f 1s; animation-timeline: scroll(); animation-range: entry';
          el.style.removeProperty('animation');
          result = el.style.length + '|' + el.style.cssText;
        '''),
        '0|',
      );
    });

    test('writes animation-range as a shorthand of its edges', () {
      expect(
        _run('''
          el.style.cssText = 'animation-range-start: entry 10%; animation-range-end: exit 90%';
          result = [el.style.cssText, el.style.animationRange, el.style.length].join('|');
        '''),
        'animation-range: entry 10% exit 90%;|entry 10% exit 90%|2',
      );
    });

    test('writes scroll-timeline and view-timeline from their longhands', () {
      expect(
        _run('''
          el.style.cssText = 'scroll-timeline-name: --a; scroll-timeline-axis: inline; '
            + 'view-timeline-name: --b; view-timeline-axis: y; view-timeline-inset: 10px';
          result = [el.style.cssText, el.style.scrollTimeline, el.style.viewTimeline].join('|');
        '''),
        'scroll-timeline: --a inline; view-timeline: --b y 10px;|'
        '--a inline|--b y 10px',
      );
    });

    test('is empty in the computed style of an animation on a timeline', () {
      expect(
        _run('''
          el.style.cssText = 'animation: f 1s; animation-timeline: view()';
          const c = getComputedStyle(el);
          result = JSON.stringify([c.animation, c.animationTimeline]);
        '''),
        '["","view()"]',
      );
    });
  });

  test('a property set again keeps its place in the block', () {
    expect(
      _run('''
        el.style.cssText = 'width: 1px; height: 2px; color: red';
        el.style.width = '5px';
        result = el.style.cssText;
      '''),
      'width: 5px; height: 2px; color: red;',
    );
  });
}
