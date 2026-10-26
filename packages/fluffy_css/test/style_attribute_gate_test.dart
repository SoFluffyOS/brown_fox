import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

const _red = 0xFFFF0000;
const _green = 0xFF008000;
const _black = 0xFF000000;

(DocumentArena, StyleEngine) _styled(
  bool Function(int node, String text)? judge,
) {
  final arena = DocumentArena(AtomTable());
  HtmlParser(arena).parse(
    const StringSourceText(
      '<div id="a" style="color: red">a</div>'
      '<div id="b" style="color: green">b</div>',
    ),
  );
  final engine = StyleEngine(arena);
  engine.styleAttributes.judge = judge;
  engine.resolveAll();
  return (arena, engine);
}

int _byId(DocumentArena arena, String id) =>
    arena.elementById(arena.atoms.intern(id));

void main() {
  test('without a judge every style attribute applies', () {
    final (arena, engine) = _styled(null);
    expect(engine.styleOf(_byId(arena, 'a')).color, _red);
    expect(engine.styleOf(_byId(arena, 'b')).color, _green);
  });

  test('a style attribute the judge refuses does not apply', () {
    final asked = <String>[];
    final (arena, engine) = _styled((_, text) {
      asked.add(text);
      return text.contains('green');
    });
    expect(engine.styleOf(_byId(arena, 'a')).color, _black);
    expect(engine.styleOf(_byId(arena, 'b')).color, _green);
    expect(asked, containsAll(['color: red', 'color: green']));
  });

  test('a refused change keeps the style that applied before', () {
    final (arena, engine) = _styled((_, text) => text.contains('green'));
    final a = _byId(arena, 'a');
    final b = _byId(arena, 'b');
    arena.setAttribute(b, Atoms.style, 'color: red');
    arena.setAttribute(a, Atoms.style, 'color: blue');
    engine.resolveDirty();
    expect(engine.styleOf(b).color, _green);
    expect(engine.styleOf(a).color, _black);
    expect(arena.attribute(b, Atoms.style), 'color: red');
  });

  test('a change judged before the first resolve keeps the earlier text', () {
    final (arena, engine) = _styled((_, text) => text.contains('green'));
    final b = _byId(arena, 'b');
    arena.setAttribute(b, Atoms.style, 'color: green; margin: 1px');
    arena.setAttribute(b, Atoms.style, 'color: red');
    engine.resolveDirty();
    expect(engine.styleOf(b).color, _green);
  });

  test('removing the attribute drops what was kept', () {
    final (arena, engine) = _styled((_, text) => text.contains('green'));
    final b = _byId(arena, 'b');
    arena.setAttribute(b, Atoms.style, 'color: red');
    arena.removeAttribute(b, Atoms.style);
    arena.setAttribute(b, Atoms.style, 'color: red');
    engine.resolveDirty();
    expect(engine.styleOf(b).color, _black);
  });

  test('what script writes through the CSSOM applies', () {
    final (arena, engine) = _styled((_, text) => text.contains('green'));
    final a = _byId(arena, 'a');
    arena.setAttribute(a, Atoms.style, 'color: red; margin: 1px;');
    engine.styleAttributes.wroteByScript(a, 'color: red; margin: 1px;');
    engine.resolveDirty();
    expect(engine.styleOf(a).color, _red);
    arena.setAttribute(a, Atoms.style, 'color: blue;');
    engine.resolveDirty();
    expect(engine.styleOf(a).color, _red);
    arena.removeAttribute(a, Atoms.style);
    arena.setAttribute(a, Atoms.style, 'color: blue;');
    engine.resolveDirty();
    expect(engine.styleOf(a).color, _black);
  });
}
