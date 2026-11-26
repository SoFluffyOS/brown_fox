import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

void main() {
  test('XML reads its five names and numeric references', () {
    expect(
      decodeXmlEntities('&lt;a&gt; &amp; &quot;b&quot; &apos;c&apos;'),
      '<a> & "b" \'c\'',
    );
    expect(decodeXmlEntities('&#65;&#x42;&#x410;'), 'ABА');
    // Numeric references read as HTML's tokenizer reads them.
    expect(decodeXmlEntities('&#128;&#0;'), decodeHtmlEntities('&#128;&#0;'));
  });

  test('a name XML does not predefine stays as written', () {
    expect(decodeXmlEntities('&nbsp;&copy;&amp'), '&nbsp;&copy;&amp');
    expect(decodeHtmlEntities('&nbsp;&copy;'), ' ©');
    expect(decodeXmlEntities('a & b; &;'), 'a & b; &;');
  });

  test('an XML arena reads its source with XML references', () {
    for (final (arena, text) in [
      (DocumentArena.xml(AtomTable()), '&nbsp;<'),
      (DocumentArena(AtomTable()), ' <'),
    ]) {
      final buffer = arena.registerSource(
        const StringSourceText('&nbsp;&lt;'),
      );
      final node = arena.addLeaf(
        tag: Atoms.text,
        parent: DocumentArena.noNode,
        buffer: buffer,
        start: 0,
        length: 10,
      );
      expect(arena.textOf(node), text);
    }
  });
}
