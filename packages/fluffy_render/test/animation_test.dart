import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart' hide HitTester;

/// The computed opacity, as script reads it: animations that only paint
/// write their values into styles first.
double opacityOf(FluffyDocument doc, String id) {
  doc
    ..commitAnimations()
    ..pump(400, 300);
  return doc.styles.styleOf(doc.byId(id)).opacity;
}

void step(FluffyDocument doc, double ms) {
  doc.animations.tick(ms);
  doc.pump(400, 300);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('keyframe animations', () {
    const css =
        '@keyframes fade { from { opacity: 0 } to { opacity: 1 } }'
        '#a { animation: fade 1s linear }';

    test('opacity follows the keyframes over the duration', () {
      final doc = layoutHtml('<div id="a">x</div>', css: css);
      step(doc, 0);
      expect(opacityOf(doc, 'a'), closeTo(0, 0.001));
      step(doc, 500);
      expect(opacityOf(doc, 'a'), closeTo(0.5, 0.01));
      expect(doc.animations.active, isTrue);
    });

    test('letter spacing blends from normal as from no spacing', () {
      final doc = layoutHtml(
        '<div id="a">x</div>',
        css:
            '@keyframes grow { from { letter-spacing: 0 } to { letter-spacing: 10px } }'
            '#a { animation: grow 1s linear }',
      );
      step(doc, 0);
      step(doc, 500);
      doc.commitAnimations();
      expect(
        doc.styles.styleOf(doc.byId('a')).letterSpacing,
        closeTo(5, 0.1),
      );
    });

    test('letter spacing blends from a keyframe that says normal', () {
      final doc = layoutHtml(
        '<div id="a">x</div>',
        css:
            '@keyframes grow { from { letter-spacing: normal } to { letter-spacing: 10px } }'
            '#a { animation: grow 1s linear }',
      );
      step(doc, 0);
      step(doc, 500);
      doc.commitAnimations();
      expect(
        doc.styles.styleOf(doc.byId('a')).letterSpacing,
        closeTo(5, 0.1),
      );
    });

    test('a keyframe value takes the element\'s variables, and one whose '
        'variable is missing is unset', () {
      final doc = layoutHtml(
        '<div id="a">x</div>',
        css:
            '@keyframes slide { from { margin-bottom: var(--none) } '
            'to { margin-bottom: var(--end) } }'
            '#a { --end: 40px; margin-bottom: 100px; '
            'animation: slide 1s linear both }',
      );
      step(doc, 0);
      step(doc, 500);
      doc.commitAnimations();
      expect(
        doc.styles.styleOf(doc.byId('a')).pxOf(Prop.marginBottom),
        closeTo(20, 0.1),
      );
    });

    test('without a fill mode the end returns to the style', () {
      final doc = layoutHtml(
        '<div id="a" style="opacity:0.8">x</div>',
        css: css,
      );
      step(doc, 0);
      step(doc, 1500);
      expect(opacityOf(doc, 'a'), closeTo(0.8, 0.001));
      expect(doc.animations.active, isFalse);
    });

    test('fill-mode forwards holds the last keyframe', () {
      final doc = layoutHtml(
        '<div id="a">x</div>',
        css:
            '@keyframes fade { from { opacity: 0 } to { opacity: 0.3 } }'
            '#a { animation: fade 1s linear forwards }',
      );
      step(doc, 0);
      step(doc, 2000);
      expect(opacityOf(doc, 'a'), closeTo(0.3, 0.001));
    });

    test('an animation that holds its end writes it into the style and '
        'asks for no more frames', () {
      final doc = layoutHtml(
        '<div id="a">x</div>',
        css:
            '@keyframes fade { from { opacity: 0 } to { opacity: 0.3 } }'
            '#a { animation: fade 1s linear both }',
      );
      step(doc, 0);
      step(doc, 500);
      expect(doc.animations.active, isTrue);
      step(doc, 2000);
      expect(doc.styles.styleOf(doc.byId('a')).opacity, closeTo(0.3, 0.001));
      expect(doc.layout.animated.of(doc.byId('a'))?.opacity ?? 0.3, 0.3);
      expect(doc.animations.active, isFalse);
      step(doc, 3000);
      expect(doc.styles.styleOf(doc.byId('a')).opacity, closeTo(0.3, 0.001));
    });

    test('infinite alternate keeps going and turns around', () {
      final doc = layoutHtml(
        '<div id="a">x</div>',
        css:
            '@keyframes pulse { from { opacity: 0 } to { opacity: 1 } }'
            '#a { animation: pulse 1s linear infinite alternate }',
      );
      step(doc, 0);
      step(doc, 1250);
      expect(opacityOf(doc, 'a'), closeTo(0.75, 0.01));
      step(doc, 2250);
      expect(opacityOf(doc, 'a'), closeTo(0.25, 0.01));
      expect(doc.animations.active, isTrue);
    });

    test('lengths animate and move the layout', () {
      final doc = layoutHtml(
        '<div id="a">x</div>',
        css:
            '@keyframes grow { from { width: 10px } to { width: 110px } }'
            '#a { animation: grow 1s linear forwards }',
      );
      step(doc, 0);
      step(doc, 500);
      expect(doc.layout.width(doc.byId('a')), closeTo(60, 0.5));
    });

    test('a delay holds back the start', () {
      final doc = layoutHtml(
        '<div id="a" style="opacity:0.9">x</div>',
        css:
            '@keyframes fade { from { opacity: 0 } to { opacity: 1 } }'
            '#a { animation: fade 1s linear 1s }',
      );
      step(doc, 0);
      step(doc, 500);
      expect(opacityOf(doc, 'a'), closeTo(0.9, 0.001));
      step(doc, 1500);
      expect(opacityOf(doc, 'a'), closeTo(0.5, 0.01));
    });

    test('colors and transforms blend', () {
      final doc = layoutHtml(
        '<div id="a">x</div>',
        css:
            '@keyframes move { from { background-color: #000000; transform: translate(0px, 0px) } '
            'to { background-color: #ffffff; transform: translate(100px, 0px) } }'
            '#a { animation: move 1s linear forwards }',
      );
      step(doc, 0);
      step(doc, 500);
      doc.commitAnimations();
      doc.pump(400, 300);
      final style = doc.styles.styleOf(doc.byId('a'));
      final gray = style.backgroundColor & 0xFF;
      expect(gray, inInclusiveRange(125, 130));
      expect(
        doc.arena.atoms.resolve(style.rawAtom(Prop.transform)),
        contains('50.0000px'),
      );
    });
  });

  group('transitions', () {
    const css =
        '#a { opacity: 0.2; transition: opacity 1s linear } #a.on { opacity: 1 }';

    void toggle(FluffyDocument doc) {
      doc.arena.setAttribute(
        doc.byId('a'),
        doc.arena.atoms.intern('class'),
        'on',
      );
      doc.pump(400, 300);
    }

    test('a changed property eases to its new value', () {
      final doc = layoutHtml('<div id="a">x</div>', css: css);
      step(doc, 0);
      toggle(doc);
      expect(opacityOf(doc, 'a'), closeTo(0.2, 0.01));
      step(doc, 500);
      expect(opacityOf(doc, 'a'), closeTo(0.6, 0.02));
      step(doc, 1200);
      expect(opacityOf(doc, 'a'), closeTo(1.0, 0.001));
      expect(doc.animations.active, isFalse);
    });

    test('the first style of an element does not transition', () {
      final doc = layoutHtml('<div id="a">x</div>', css: css);
      expect(opacityOf(doc, 'a'), closeTo(0.2, 0.001));
      expect(doc.animations.active, isFalse);
    });

    test('reversing mid-way starts from the current value', () {
      final doc = layoutHtml('<div id="a">x</div>', css: css);
      step(doc, 0);
      toggle(doc);
      step(doc, 500);
      doc.arena.removeAttribute(doc.byId('a'), doc.arena.atoms.intern('class'));
      doc.pump(400, 300);
      expect(opacityOf(doc, 'a'), closeTo(0.6, 0.03));
      step(doc, 1500);
      expect(opacityOf(doc, 'a'), closeTo(0.2, 0.01));
    });

    test('a change before the first frame does not transition', () {
      final doc = FluffyDocument(
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
      );
      doc.extraSheets.add(css);
      doc.loadString('<div id="a">x</div>');
      // Script in the page or a late sheet changes the style before
      // anything was shown or read: there is no style to start from.
      doc.arena.setAttribute(
        doc.byId('a'),
        doc.arena.atoms.intern('class'),
        'on',
      );
      doc.pump(400, 300);
      expect(doc.animations.active, isFalse);
      expect(opacityOf(doc, 'a'), closeTo(1, 0.001));
      // Once a frame styled the page, a change transitions.
      doc.arena.removeAttribute(doc.byId('a'), doc.arena.atoms.intern('class'));
      doc.pump(400, 300);
      expect(doc.animations.active, isTrue);
    });

    test('no transition without a duration', () {
      final doc = layoutHtml(
        '<div id="a">x</div>',
        css: '#a { opacity: 0.2 } #a.on { opacity: 1 }',
      );
      toggle(doc);
      expect(opacityOf(doc, 'a'), closeTo(1, 0.001));
    });

    test('hover starts a transition through the interaction controller', () {
      final doc = layoutHtml(
        '<div id="a" style="width:100px;height:50px">x</div>',
        css:
            '#a { opacity: 0.2; transition: opacity 1s linear } #a:hover { opacity: 1 }',
      );
      step(doc, 0);
      final controller = InteractionController(doc);
      controller.pointerMove(10, 10, 0);
      doc.pump(400, 300);
      expect(opacityOf(doc, 'a'), closeTo(0.2, 0.05));
      step(doc, 600);
      expect(opacityOf(doc, 'a'), greaterThan(0.5));
    });
  });

  group('animations that only paint', () {
    const css =
        '@keyframes slide { from { transform: translateX(0px) } '
        'to { transform: translateX(100px) } }'
        '@keyframes fade { from { opacity: 1 } to { opacity: 0 } }'
        '#a { width: 20px; height: 20px; background: #000;'
        ' animation: slide 1s linear infinite }'
        '#b { width: 20px; height: 20px; background: #000;'
        ' animation: fade 1s linear infinite }';
    const html = '<div id="a"></div><div id="b"></div>';

    test('a tick neither restyles nor lays out, and asks for a repaint', () {
      final doc = layoutHtml(html, css: css);
      step(doc, 0);
      doc.animations.takeRepaint();
      final changes = doc.changeCount;
      doc.animations.tick(500);
      final waiting =
          doc.arena.pipelineDirtyMask & (DirtyFlags.style | DirtyFlags.layout);
      expect(waiting, 0);
      expect(doc.animations.takeRepaint(), isTrue);
      var repainted = 0;
      doc.repaints.addListener(() => repainted++);
      doc.animations.tick(600);
      doc.notifyTick();
      expect(repainted, 1);
      expect(doc.changeCount, changes);
    });

    test('painting and hit testing see the animated values', () async {
      final doc = layoutHtml(html, css: css);
      step(doc, 0);
      doc.animations.tick(500);
      final a = doc.byId('a');
      final b = doc.byId('b');
      expect(doc.layout.animated.of(b)?.opacity, closeTo(0.5, 0.01));
      final hits = HitTester(doc.layout);
      expect(hits.hitTest(55, 10), a);
      expect(hits.hitTest(5, 10), isNot(a));
      final pixels = await renderPixels(doc, width: 200, height: 60);
      expect(pixels.at(55, 10), 0xFF000000);
      expect(pixels.at(5, 10), 0xFFFFFFFF);
      final faded = pixels.at(10, 30) & 0xFF;
      expect(faded, inInclusiveRange(120, 135));
    });

    test('script reads the values painted once they are committed', () {
      final doc = layoutHtml(html, css: css);
      step(doc, 0);
      doc.animations.tick(250);
      doc
        ..commitAnimations()
        ..pump(400, 300);
      final style = doc.styles.styleOf(doc.byId('a'));
      expect(
        doc.arena.atoms.resolve(style.rawAtom(Prop.transform)),
        contains('25.0000px'),
      );
      expect(opacityOf(doc, 'b'), closeTo(0.75, 0.01));
    });

    test('an animation that also moves layout restyles on every tick', () {
      final doc = layoutHtml(
        '<div id="a">x</div>',
        css:
            '@keyframes grow { from { width: 10px; opacity: 0 } '
            'to { width: 110px; opacity: 1 } }'
            '#a { animation: grow 1s linear infinite }',
      );
      step(doc, 0);
      doc.animations.tick(500);
      expect(doc.layout.animated.of(doc.byId('a')), isNull);
      expect(doc.arena.pipelineDirtyMask & DirtyFlags.style, isNot(0));
      doc.pump(400, 300);
      expect(doc.layout.width(doc.byId('a')), closeTo(60, 0.5));
    });

    test('the end of the animation goes back to the style', () {
      final doc = layoutHtml(
        '<div id="a" style="opacity:0.8">x</div>',
        css:
            '@keyframes fade { from { opacity: 0 } to { opacity: 1 } }'
            '#a { animation: fade 1s linear }',
      );
      step(doc, 0);
      step(doc, 400);
      step(doc, 1500);
      expect(doc.layout.animated.of(doc.byId('a')), isNull);
      expect(opacityOf(doc, 'a'), closeTo(0.8, 0.001));
    });
  });
}
