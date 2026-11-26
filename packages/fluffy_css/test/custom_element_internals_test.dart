import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

const _page = '''
<form id=f><x-face id=face></x-face><input id=plain></form>
<fieldset id=fs><x-face id=boxed></x-face></fieldset>
<x-plain id=plain2></x-plain>
''';

void main() {
  late StyledDocument doc;
  late SelectorParser parser;
  late SelectorMatcher matcher;

  setUp(() {
    doc = StyledDocument(_page);
    parser = SelectorParser(doc.arena.atoms);
    matcher = SelectorMatcher(doc.arena);
    doc.arena.internals
      ..markFormAssociated(doc.byId('face'))
      ..markFormAssociated(doc.byId('boxed'));
  });

  bool matches(String id, String selector) {
    final list = parser.parseList(selector);
    return list.isNotEmpty && matcher.matches(list.first, doc.byId(id));
  }

  test('a custom state is matched by :state() and by nothing else', () {
    expect(matches('face', ':state(on)'), isFalse);
    doc.arena.internals.statesFor(doc.byId('face')).add('on');
    expect(matches('face', ':state(on)'), isTrue);
    expect(matches('face', ':state(off)'), isFalse);
    expect(matches('face', ':not(:state(on))'), isFalse);
    expect(matches('plain2', ':state(on)'), isFalse);
  });

  test(':state() takes one identifier', () {
    for (final text in const [':state()', ':state(a b)', ':state(1a)']) {
      expect(parser.parseList(text), isEmpty, reason: text);
    }
    expect(parser.parseList(':state(--a)'), isNotEmpty);
    expect(parser.parseList(':state(on)'), isNotEmpty);
  });

  test('a form-associated element is listed, disabled and validated '
      'like a control', () {
    final forms = FormControls(doc.arena);
    final face = doc.byId('face');
    expect(forms.isListed(face), isTrue);
    expect(forms.isListed(doc.byId('plain2')), isFalse);
    expect(forms.formOwner(face), doc.byId('f'));
    expect(matches('face', ':enabled'), isTrue);
    expect(matches('plain2', ':enabled'), isFalse);
    expect(matches('face', ':valid'), isTrue);
    doc.arena.internals.setValidity(face, ValidityFlag.valueMissing, 'm');
    expect(matches('face', ':invalid'), isTrue);
    expect(matches('f', ':invalid'), isTrue);
    expect(matches('f', ':valid'), isFalse);
    doc.arena.setAttribute(face, Atoms.disabled, '');
    expect(matches('face', ':disabled'), isTrue);
    expect(matches('face', ':invalid'), isFalse);
    expect(matches('f', ':valid'), isTrue);
  });

  test('a disabled fieldset disables the custom elements in it', () {
    final forms = FormControls(doc.arena);
    final boxed = doc.byId('boxed');
    expect(forms.isDisabled(boxed), isFalse);
    doc.arena.setAttribute(doc.byId('fs'), Atoms.disabled, '');
    expect(forms.isDisabled(boxed), isTrue);
  });

  test('a change of state restyles the element', () {
    final styled = StyledDocument(
      '<x-a id=a></x-a>',
      extraCss: 'x-a { color: blue } x-a:state(hot) { color: red }',
    );
    final arena = styled.arena..clearDirty();
    expect(styled.styleOfId('a').color, 0xFF0000FF);
    arena.internals.statesFor(styled.byId('a')).add('hot');
    arena.internals.statesChanged(styled.byId('a'));
    styled.engine.resolveDirty();
    expect(styled.styleOfId('a').color, 0xFFFF0000);
  });
}
