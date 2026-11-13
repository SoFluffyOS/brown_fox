import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

FluffyDocument _document(String html) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );
  document.extraSheets.add('body { margin: 0 }');
  document.loadString(html);
  document.pump(800, 600);
  return document;
}

/// The computed opacity, as script reads it: what animations only painted
/// is written into the style first.
double _opacity(FluffyDocument document, String id) {
  document
    ..commitAnimations()
    ..pump(800, 600);
  return document.styles.styleOf(document.byId(id)).opacity;
}

void _scroll(FluffyDocument document, String id, double top) {
  document.layout.setScroll(document.byId(id), 0, top);
  document.pump(800, 600);
}

/// Animations on scroll and view timelines take their progress from where
/// a scroll container is scrolled, as Chrome 155 draws them; every value
/// here is what Chrome reads at that scroll position.
void main() {
  const scroller =
      '<style>@keyframes f { from { opacity: 0.2 } to { opacity: 0.8 } }'
      '.sc { overflow: scroll; height: 100px; width: 100px }'
      '.in { height: 300px }'
      '.a { animation: f linear; width: 10px; height: 10px }'
      '#a1 { animation-timeline: scroll() }'
      '#a3 { animation-timeline: scroll(nearest); animation-range: 10% 50% }'
      '#v { margin-top: 150px; height: 40px; animation-timeline: view();'
      ' animation-range: contain }'
      '#n { overflow: hidden; height: 100px; width: 100px }</style>'
      '<div class="sc" id="s"><div class="in"><div class="a" id="a1"></div>'
      '<div class="a" id="a3"></div><div class="a" id="v"></div></div></div>'
      '<div id="n"><div class="a" id="a2" style="animation-timeline: scroll()">'
      '</div></div>';

  test('scroll() follows the progress of the nearest scroller', () {
    final document = _document(scroller);
    expect(document.animations.hasScrollDriven, isTrue);
    expect(_opacity(document, 'a1'), closeTo(0.2, 1e-6));
    _scroll(document, 's', 20);
    expect(_opacity(document, 'a1'), closeTo(0.26, 1e-6));
    _scroll(document, 's', 100);
    expect(_opacity(document, 'a1'), closeTo(0.5, 1e-6));
    _scroll(document, 's', 200);
    // The end of the timeline is still in the animation.
    expect(_opacity(document, 'a1'), closeTo(0.8, 1e-6));
  });

  test('a range shorter than the timeline has no effect outside it', () {
    final document = _document(scroller);
    expect(_opacity(document, 'a3'), 1);
    _scroll(document, 's', 20);
    expect(_opacity(document, 'a3'), closeTo(0.2, 1e-6));
    _scroll(document, 's', 60);
    expect(_opacity(document, 'a3'), closeTo(0.5, 1e-6));
    _scroll(document, 's', 100);
    expect(_opacity(document, 'a3'), 1);
  });

  test('view() follows its subject through the view, by named range', () {
    final document = _document(scroller);
    // contain runs from 110 to 170: the subject at 170, 40 tall, in a view
    // 100 tall.
    _scroll(document, 's', 150);
    expect(_opacity(document, 'v'), closeTo(0.6, 1e-6));
    _scroll(document, 's', 110);
    expect(_opacity(document, 'v'), closeTo(0.2, 1e-6));
    _scroll(document, 's', 200);
    expect(_opacity(document, 'v'), 1);
  });

  test('a scroller that cannot scroll drives nothing', () {
    final document = _document(scroller);
    expect(_opacity(document, 'a2'), 1);
  });

  test('rtl and vertical scrollers run their timelines from their start', () {
    // Chrome's progress is how far the scroller is from where it starts,
    // over its whole range, along block and inline axes as it writes them
    // (probe t991).
    String box(String id, String mode, String timeline) =>
        '<div class="sc" id="$id" style="$mode"><div class="in"></div>'
        '<div class="a" id="${id}a" style="animation-timeline: $timeline">'
        '</div></div>';
    final document = _document(
      '<style>@keyframes f { from { opacity: 0.2 } to { opacity: 0.8 } }'
      '.sc { overflow: auto; width: 100px; height: 60px; position: relative }'
      '.in { width: 200px; height: 100px }'
      '.a { position: absolute; left: 0; top: 0; width: 5px; height: 5px;'
      ' animation: f linear both }</style>'
      '${box('r', 'direction: rtl', 'scroll(nearest x)')}'
      '${box('b', 'writing-mode: vertical-rl', 'scroll(nearest block)')}'
      '${box('i', 'writing-mode: vertical-rl', 'scroll(nearest inline)')}'
      '${box('u', 'writing-mode: vertical-rl; direction: rtl', 'scroll(nearest y)')}',
    );
    void scrollTo(String id, double left, double top) {
      document.layout.setScroll(document.byId(id), left, top);
      document.pump(800, 600);
    }

    scrollTo('r', -75, 0);
    scrollTo('b', -50, 10);
    scrollTo('i', -50, 10);
    scrollTo('u', -25, -10);
    expect(_opacity(document, 'ra'), closeTo(0.65, 1e-6));
    expect(_opacity(document, 'ba'), closeTo(0.5, 1e-6));
    expect(_opacity(document, 'ia'), closeTo(0.35, 1e-6));
    expect(_opacity(document, 'ua'), closeTo(0.35, 1e-6));
  });

  test('a named view timeline on the page follows the page scroll', () {
    final document = _document(
      '<style>@keyframes f { from { opacity: 0 } to { opacity: 1 } }'
      'header { height: 300px; view-timeline: --head }'
      '#i { animation: f linear both; animation-timeline: --head;'
      ' animation-range: exit; height: 10px }'
      'main { height: 2000px }</style>'
      '<header><div id="i"></div></header><main></main>',
    );
    // The header leaves the view over the first 300px of the scroll.
    expect(_opacity(document, 'i'), 0);
    document.layout.setPageScroll(150);
    expect(_opacity(document, 'i'), closeTo(0.5, 1e-6));
    document.layout.setPageScroll(600);
    expect(_opacity(document, 'i'), 1);
  });

  test('timeline-scope lets a cousin follow a named timeline', () {
    final document = _document(
      '<style>@keyframes f { from { opacity: 0 } to { opacity: 1 } }'
      '#root { timeline-scope: --t }'
      '#s { overflow: auto; height: 100px; scroll-timeline: --t }'
      '#i { animation: f linear; animation-timeline: --t; height: 10px }'
      '#o { animation: f linear; animation-timeline: --t; height: 10px }'
      '</style><div id="root"><div id="s"><div style="height: 300px"></div>'
      '</div><div id="i"></div></div><div id="o"></div>',
    );
    _scroll(document, 's', 100);
    expect(_opacity(document, 'i'), closeTo(0.5, 1e-6));
    // Outside the scope the name means nothing.
    expect(_opacity(document, 'o'), 1);
  });

  test('a later animation shorthand resets the timeline', () {
    final document = _document(
      '<style>@keyframes f { from { opacity: 0 } to { opacity: 1 } }'
      '#s { overflow: auto; height: 100px }'
      '#i { animation-timeline: scroll(); animation: f 1s linear paused;'
      ' height: 10px }</style>'
      '<div id="s"><div id="i"></div><div style="height: 300px"></div></div>',
    );
    expect(document.animations.hasScrollDriven, isFalse);
    expect(_opacity(document, 'i'), 0);
  });

  test('translate and clip-path blend number by number', () {
    final document = _document(
      '<style>@keyframes m { from { translate: 0 -50%;'
      ' clip-path: inset(100% 100% 0% 0%) } to { translate: 0 0;'
      ' clip-path: inset(0% 0% 0% 0%) } }'
      '#s { overflow: auto; height: 100px }'
      '#i { animation: m linear; animation-timeline: scroll(); height: 10px }'
      '</style><div id="s"><div id="i"></div><div style="height: 300px">'
      '</div></div>',
    );
    _scroll(document, 's', 105);
    final style = document.styles.styleOf(document.byId('i'));
    final atoms = document.arena.atoms;
    expect(atoms.resolve(style.rawAtom(Prop.translate)), '0px -25%');
    expect(
      atoms.resolve(style.rawAtom(Prop.clipPath)),
      'inset(50% 50% 0% 0%)',
    );
  });

  test('a scroll frame moves its animations without laying out', () {
    // A translate and a clip path are restyled, an opacity only painted;
    // neither lays anything out.
    final document = _document(
      scroller
          .replaceFirst(
            '</style>',
            '@keyframes m { from { translate: 0 -50%; clip-path: inset(50%) }'
                ' to { translate: 0 0; clip-path: inset(0%) } }'
                '#t { animation: m linear; animation-timeline: scroll();'
                ' height: 10px }</style>',
          )
          .replaceFirst(
            '<div class="a" id="v">',
            '<div id="t"></div><div class="a" id="v">',
          ),
    );
    final passes = document.layout.pass;
    final translate = document.arena.atoms;
    for (final top in [10.0, 40.0, 90.0, 160.0]) {
      _scroll(document, 's', top);
    }
    expect(_opacity(document, 'a1'), closeTo(0.2 + 0.6 * 160 / 200, 1e-6));
    final style = document.styles.styleOf(document.byId('t'));
    expect(translate.resolve(style.rawAtom(Prop.translate)), '0px -10%');
    expect(document.layout.pass, passes);
  });

  test('a page without scroll timelines leaves scrolling to itself', () {
    final document = _document(
      '<style>@keyframes f { from { opacity: 0 } to { opacity: 1 } }'
      '#s { overflow: auto; height: 100px }'
      '#i { animation: f 1s linear; height: 10px }</style>'
      '<div id="s"><div id="i"></div><div style="height: 300px"></div></div>',
    );
    expect(document.animations.hasScrollDriven, isFalse);
    final changes = document.changeCount;
    document.layout.setScroll(document.byId('s'), 0, 50);
    expect(document.changeCount, changes);
  });
}
