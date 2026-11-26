import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

// Every expectation here was recorded from Chrome.
const _page = '''
<form id=f>
<input id=t value=a>
<input id=c type=checkbox checked>
<input id=c2 type=checkbox>
<input id=r1 type=radio name=g checked><input id=r2 type=radio name=g>
<select id=s><option id=o1>1</option><option id=o2 selected>2</option></select>
<textarea id=ta>hi</textarea>
<input id=req required>
<input id=num type=number min=1 max=5 value=3>
<input id=ph placeholder=x>
<input id=ro readonly>
<input id=dis disabled>
<input id=em type=email value=bad>
<button id=b>b</button>
<fieldset id=fs disabled><input id=inner></fieldset>
</form>
<div id=ce contenteditable>x</div>
<input id=lone type=radio name=q required>
<select id=pick required><option id=blank value="">x</option><option>y</option></select>
<form id=f2><button id=s1>a</button><button id=s2>b</button><input type=submit id=s3></form>
''';

const _pseudos = [
  ':required',
  ':optional',
  ':valid',
  ':invalid',
  ':in-range',
  ':out-of-range',
  ':placeholder-shown',
  ':read-only',
  ':read-write',
  ':enabled',
  ':disabled',
  ':default',
  ':indeterminate',
  ':user-invalid',
  ':autofill',
  ':focus-within',
  ':focus-visible',
  ':checked',
];

void main() {
  late StyledDocument doc;
  late SelectorParser parser;
  late SelectorMatcher matcher;

  setUp(() {
    doc = StyledDocument(_page);
    parser = SelectorParser(doc.arena.atoms);
    matcher = SelectorMatcher(doc.arena);
  });

  int match(String id, String selector) {
    final parsed = parser.parseList(selector);
    expect(parsed, isNotEmpty, reason: selector);
    return switch (matcher.matches(parsed.first, doc.byId(id))) {
      true => 1,
      false => 0,
    };
  }

  String row(String id) =>
      [for (final pseudo in _pseudos) match(id, pseudo)].join();

  test('each control answers the form pseudo-classes as Chrome does', () {
    const expected = {
      't': '011000001100000000',
      'c': '011000010101000001',
      'req': '100100001100000000',
      'num': '011010001100000000',
      'ph': '011000101100000000',
      'ro': '010000010100000000',
      'dis': '010000010010000000',
      'em': '010100001100000000',
      'b': '011000010101000000',
      'inner': '010000010010000000',
      'fs': '001000010010000000',
      'f': '000100010000000000',
      'ce': '000000001000000000',
      's': '011000010100000000',
      'o1': '000000010100000000',
      'ta': '011000001100000000',
    };
    for (final MapEntry(key: id, value: answers) in expected.entries) {
      expect(row(id), answers, reason: id);
    }
  });

  test('live state from script moves the answers', () {
    final controls = doc.arena.controls;
    controls.setValue(doc.byId('num'), '9');
    expect(
      [match('num', ':in-range'), match('num', ':out-of-range')],
      [0, 1],
    );
    expect(match('num', ':invalid'), 1);
    controls.setValue(doc.byId('num'), '');
    expect(
      [match('num', ':in-range'), match('num', ':out-of-range')],
      [1, 0],
    );
    controls.setValue(doc.byId('ph'), 'x');
    expect(match('ph', ':placeholder-shown'), 0);
    controls.setIndeterminate(doc.byId('c2'), true);
    expect(match('c2', ':indeterminate'), 1);
    controls
      ..setCustomValidity(doc.byId('req'), 'no')
      ..setValue(doc.byId('req'), 'x');
    expect([match('req', ':invalid'), match('f', ':invalid')], [1, 1]);
    expect(match('fs', ':invalid'), 0);
    controls.setChecked(doc.byId('c'), false);
    expect([match('c', ':checked'), match('c', ':default')], [0, 1]);
    controls.markInteracted(doc.byId('em'));
    expect(match('em', ':user-invalid'), 1);
  });

  test('radio groups, required selects and default buttons', () {
    expect([match('lone', ':invalid'), match('lone', ':required')], [1, 1]);
    expect(match('lone', ':indeterminate'), 1);
    expect(match('r2', ':indeterminate'), 0);
    expect(match('pick', ':invalid'), 1);
    expect([match('blank', ':default'), match('blank', ':checked')], [0, 1]);
    expect([match('s1', ':default'), match('s2', ':default')], [1, 0]);
    expect(match('s3', ':default'), 0);
    expect([match('o1', ':checked'), match('o2', ':checked')], [0, 1]);
  });

  test('focus-within and focus-visible read their own state bits', () {
    final arena = doc.arena;
    arena.stateFlags[doc.byId('t')] |= StateFlags.focus;
    expect(match('f', ':focus-within'), 0);
    arena.stateFlags[doc.byId('f')] |= StateFlags.focusWithin;
    expect(match('f', ':focus-within'), 1);
    expect(match('t', ':focus-visible'), 0);
    arena.stateFlags[doc.byId('t')] |= StateFlags.focusVisible;
    expect(match('t', ':focus-visible'), 1);
  });

  test('a change of checkedness or value restyles what depends on it', () {
    final styled = StyledDocument(
      '<form id=f><input id=c type=checkbox><span id=l>x</span>'
      '<input id=q required></form>',
      extraCss:
          ':checked + span { color: red } '
          'form:invalid { color: blue } form:valid { color: green }',
    );
    final arena = styled.arena..clearDirty();
    arena.controls.setChecked(styled.byId('c'), true);
    styled.engine.resolveDirty();
    expect(styled.styleOfId('l').color, 0xFFFF0000);
    expect(styled.styleOfId('f').color, 0xFF0000FF);
    arena.controls.setValue(styled.byId('q'), 'filled');
    styled.engine.resolveDirty();
    expect(styled.styleOfId('f').color, 0xFF008000);
  });
}
