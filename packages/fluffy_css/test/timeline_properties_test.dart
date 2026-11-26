import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

String _text(StyledDocument doc, String id, int prop) {
  final style = doc.styleOfId(id);
  if (style.kindOf(prop) != ValueKind.atom) return '';
  return doc.engine.arena.atoms.resolve(style.numberOf(prop).toInt());
}

void main() {
  test('the timeline properties are kept as Chrome writes them', () {
    final doc = StyledDocument(
      '<div id="a"></div><div id="b"></div><div id="c"></div>',
      extraCss:
          '#a { animation-timeline: scroll(nearest block), VIEW(10px X), --Name;'
          ' animation-range: entry 0% exit 100%; timeline-scope: --Name }'
          '#b { scroll-timeline: --s x, --t; view-timeline: --v 10px 10px }'
          '#c { animation-timeline: scroll(foo); animation-range: normal 10%;'
          ' view-timeline-inset: 1px 2px 3px }',
    );
    expect(
      _text(doc, 'a', Prop.animationTimeline),
      'scroll(), view(x 10px), --Name',
    );
    expect(_text(doc, 'a', Prop.animationRangeStart), 'entry');
    expect(_text(doc, 'a', Prop.animationRangeEnd), 'exit');
    expect(_text(doc, 'a', Prop.timelineScope), '--Name');
    expect(_text(doc, 'b', Prop.scrollTimelineName), '--s, --t');
    expect(_text(doc, 'b', Prop.scrollTimelineAxis), 'x, block');
    expect(_text(doc, 'b', Prop.viewTimelineName), '--v');
    expect(_text(doc, 'b', Prop.viewTimelineInset), '10px');
    // Values the properties do not take are dropped.
    expect(doc.styleOfId('c').isNone(Prop.animationTimeline), isTrue);
    expect(_text(doc, 'c', Prop.animationRangeStart), 'normal');
    expect(_text(doc, 'c', Prop.animationRangeEnd), '10%');
    expect(doc.styleOfId('c').isNone(Prop.viewTimelineInset), isTrue);
  });

  test('the animation shorthand resets the timeline and the range', () {
    final doc = StyledDocument(
      '<div id="a"></div><div id="b"></div>',
      extraCss:
          '#a { animation-timeline: --t; animation-range: contain;'
          ' animation: f 1s }'
          '#b { animation: f 1s; animation-timeline: --t }',
    );
    expect(doc.styleOfId('a').isNone(Prop.animationTimeline), isTrue);
    expect(doc.styleOfId('a').isNone(Prop.animationRangeStart), isTrue);
    expect(_text(doc, 'b', Prop.animationTimeline), '--t');
  });

  test('the shorthands write out the longhands and back', () {
    expect(TimelineValues.ranges('cover 50% normal'), ('cover 50%', 'normal'));
    expect(
      TimelineValues.joinRange('entry, 10%', 'exit, normal'),
      'entry exit, 10%',
    );
    expect(
      TimelineValues.viewTimelines('--a x auto 5px, --b'),
      (names: '--a, --b', axes: 'x, block', insets: 'auto 5px, auto'),
    );
    expect(TimelineValues.joinViewTimeline('--a', 'block', 'auto'), '--a');
    expect(TimelineValues.scope('all'), isNull);
  });
}
