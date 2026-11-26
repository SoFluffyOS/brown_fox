import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

String positionOf(
  StyledDocument doc,
  String id, [
  int prop = Prop.backgroundPosition,
]) {
  final atom = doc.styleOfId(id).rawAtom(prop);
  return switch (atom < 0) {
    true => '',
    false => doc.arena.atoms.resolve(atom),
  };
}

void main() {
  group('PositionValue', () {
    test('computes keywords to percentages and zero to a length', () {
      expect(PositionValue.computed('left top'), '0% 0%');
      expect(PositionValue.computed('center'), '50% 50%');
      expect(PositionValue.computed('top'), '50% 0%');
      expect(PositionValue.computed('bottom right'), '100% 100%');
      expect(PositionValue.computed('0 0'), '0px 0px');
      expect(PositionValue.computed('10px 20%'), '10px 20%');
      expect(
        PositionValue.computed('right 10px bottom 20px'),
        'calc(100% - 10px) calc(100% - 20px)',
      );
      expect(
        PositionValue.computed('left 10px top, 1px 2px'),
        'calc(0% + 10px) 0%, 1px 2px',
      );
    });

    test('keeps the percentage of a calc() at zero', () {
      expect(
        PositionValue.computed('calc(0% + 5px) 20px'),
        'calc(0% + 5px) 20px',
      );
    });

    test('gives back what it cannot read', () {
      expect(PositionValue.computed('1em 2em'), '1em 2em');
      expect(PositionValue.computed('wat'), 'wat');
    });

    test('splits a position into its axes', () {
      expect(
        PositionValue.axisText('right 10px top, 5px 6px', 'x'),
        'calc(100% - 10px), 5px',
      );
      expect(PositionValue.axisText('right 10px top, 5px 6px', 'y'), '0%, 6px');
    });

    test('a partial value names the axis and checks the words', () {
      final x = PositionValue.partial('x', '10px');
      expect(x, isNotNull);
      expect(PositionValue.isPartial(x ?? ''), isTrue);
      expect(PositionValue.partial('x', 'top'), isNull);
      expect(PositionValue.partial('y', 'left'), isNull);
      expect(PositionValue.partial('y', 'bottom'), isNotNull);
      expect(PositionValue.partial('x', 'nonsense'), isNull);
      expect(PositionValue.partial('x', ''), isNull);
    });

    test('merging sets one axis and keeps the other', () {
      final x = PositionValue.partial('x', '20px') ?? '';
      final y = PositionValue.partial('y', '30%') ?? '';
      expect(PositionValue.merge('5px 7px', x), '20px 7px');
      expect(PositionValue.merge(null, y), '0% 30%');
      expect(PositionValue.merge('left top', y), '0% 30%');
      expect(PositionValue.merge('1px 2px, 3px 4px', x), '20px 2px, 20px 4px');
      final two = PositionValue.partial('x', '1px, 2px') ?? '';
      expect(PositionValue.merge('0px 9px', two), '1px 9px, 2px 9px');
    });
  });

  group('background-position-x and -y in the cascade', () {
    test('lay one axis over the position set before them', () {
      final doc = StyledDocument(
        '<div id=a></div><div id=b></div><div id=c></div>',
        extraCss:
            '#a { background-position: 5px 7px } #a { background-position-x: 20px }'
            '#b { background-position-y: 30% }'
            '#c { background-position-x: 1px; background-position-y: 2px;'
            ' background-position: 9px 9px }',
      );
      expect(positionOf(doc, 'a'), '20px 7px');
      expect(positionOf(doc, 'b'), '0% 30%');
      expect(positionOf(doc, 'c'), '9px 9px');
    });

    test('the later of the position and its axis wins, and an inline axis '
        'beats a sheet', () {
      final doc = StyledDocument(
        '<div id=a style="background-position-x: 50px"></div>',
        extraCss: '#a { background-position: 1px 2px }',
      );
      expect(positionOf(doc, 'a'), '50px 2px');
    });

    test('mask-position has its axes too', () {
      final doc = StyledDocument(
        '<div id=a></div>',
        extraCss: '#a { mask-position: 1px 2px; mask-position-y: 40% }',
      );
      expect(positionOf(doc, 'a', Prop.maskPosition), '1px 40%');
    });

    test('a value that is no position of the axis is ignored', () {
      final doc = StyledDocument(
        '<div id=a></div>',
        extraCss:
            '#a { background-position: 1px 2px; background-position-x: top }',
      );
      expect(positionOf(doc, 'a'), '1px 2px');
    });
  });
}
