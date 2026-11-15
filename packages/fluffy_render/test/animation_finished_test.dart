import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart' hide HitTester;

const _css =
    '@keyframes slide { from { transform: translateX(100px) } }'
    '@keyframes drop { from { transform: translateY(100px) } }'
    '#a { width: 50px; height: 50px; animation: slide 1s linear }'
    '#a.late { background-color: rgb(255, 200, 0) }'
    '#a.other { animation: drop 1s linear }'
    '#a.hidden { display: none }';

void _step(FluffyDocument doc, double ms) {
  doc.animations.tick(ms);
  doc.pump(400, 300);
}

void _setClass(FluffyDocument doc, String value) {
  doc.arena.setAttribute(doc.byId('a'), doc.arena.atoms.intern('class'), value);
  doc.pump(400, 300);
}

List<String> _running(FluffyDocument doc) => [
  for (final state in doc.animations.timedOf(doc.byId('a')))
    '${state.name} ${state.playState}',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a finished animation does not start again when another property of '
      'its element changes', () {
    final doc = layoutHtml('<div id="a">x</div>', css: _css);
    _step(doc, 0);
    _step(doc, 500);
    expect(_running(doc), ['slide running']);
    _step(doc, 1200);
    expect(doc.animations.active, isFalse);

    _setClass(doc, 'late');
    _step(doc, 1500);
    expect(_running(doc), isEmpty);
    expect(doc.animations.active, isFalse);
  });

  test('a new animation name starts it, and so does showing the element '
      'again after display: none', () {
    final doc = layoutHtml('<div id="a">x</div>', css: _css);
    _step(doc, 0);
    _step(doc, 1200);
    expect(doc.animations.active, isFalse);

    _setClass(doc, 'other');
    _step(doc, 1300);
    expect(_running(doc), ['drop running']);
    _step(doc, 2500);
    expect(doc.animations.active, isFalse);

    _setClass(doc, 'other hidden');
    _step(doc, 2600);
    _setClass(doc, 'other');
    _step(doc, 2700);
    expect(_running(doc), ['drop running']);
  });
}
