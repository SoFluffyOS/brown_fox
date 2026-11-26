import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

// Values recorded from Chrome 155 on a desktop page, where the safe area and
// the virtual keyboard leave no inset. nextra.site pads its navigation with
// `max(env(safe-area-inset-left), 1.5rem)`, which a parser without env()
// dropped whole.
void main() {
  double paddingLeft(String value, {String extra = ''}) {
    final doc = StyledDocument(
      '<div id="d">x</div>',
      extraCss: '#d { padding-left: 3px } #d { padding-left: $value } $extra',
    );
    return doc.styleOf(doc.byId('d')).pxOf(Prop.paddingLeft);
  }

  test('a safe-area inset is zero', () {
    expect(paddingLeft('env(safe-area-inset-left)'), 0);
    expect(paddingLeft('max(env(safe-area-inset-left), 1.5rem)'), 24);
    expect(paddingLeft('calc(env(safe-area-inset-top) + 7px)'), 7);
  });

  test('a keyboard inset is zero', () {
    expect(paddingLeft('env(keyboard-inset-height, 9px)'), 0);
  });

  test('an unknown name takes its fallback', () {
    expect(paddingLeft('env(no-such-inset, 11px)'), 11);
    expect(paddingLeft('env(no-such-inset, env(safe-area-inset-right))'), 0);
  });

  test('an unknown name without fallback sets nothing', () {
    final doc = StyledDocument(
      '<div id="d">x</div>',
      extraCss: '#d { padding-left: env(no-such-inset) }',
    );
    expect(doc.styleOf(doc.byId('d')).pxOf(Prop.paddingLeft), 0);
  });

  test('the function name is not case-sensitive', () {
    expect(paddingLeft('ENV(safe-area-inset-left, 5px)'), 0);
  });

  test('env() in a custom property resolves where it is used', () {
    expect(
      paddingLeft(
        'var(--edge)',
        extra: ':root { --edge: max(env(safe-area-inset-left), 2px) }',
      ),
      2,
    );
  });
}
