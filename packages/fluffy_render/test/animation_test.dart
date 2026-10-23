import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

double opacityOf(FluffyDocument doc, String id) =>
    doc.styles.styleOf(doc.byId(id)).opacity;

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
}
