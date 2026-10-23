import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

void main() {
  sliceTests();
  group('AtomTable', () {
    test('seeded atoms match their constants', () {
      final table = AtomTable();
      expect(table.resolve(Atoms.div), 'div');
      expect(table.resolve(Atoms.text), '#text');
      expect(table.intern('div'), Atoms.div);
      expect(table.intern('class'), Atoms.classAttr);
      expect(table.intern('style'), Atoms.style);
      expect(table.intern('textContent'), Atoms.textContent);
      for (var id = 0; id < Atoms.seed.length; id++) {
        expect(table.intern(Atoms.seed[id]), id);
      }
    });

    test('interns once and resolves back', () {
      final table = AtomTable();
      final first = table.intern('card-header');
      expect(table.intern('card-header'), first);
      expect(table.resolve(first), 'card-header');
      expect(table.lookup('missing'), -1);
    });

    test('internLower lowercases ASCII only', () {
      final table = AtomTable();
      expect(table.internLower('DIV'), Atoms.div);
      expect(table.internLower('Div'), Atoms.div);
      expect(table.internLower('div'), Atoms.div);
    });
  });
}

void sliceTests() {
  group('AtomTable.internSliceLower', () {
    test('finds known names without a string and lowercases', () {
      final table = AtomTable();
      const source = StringSourceText('xx<DIV class=a>');
      expect(table.internSliceLower(source, 3, 6), Atoms.div);
      expect(table.internSliceLower(source, 7, 12), Atoms.classAttr);
    });

    test('interns unknown names once', () {
      final table = AtomTable();
      const source = StringSourceText('my-Widget my-widget');
      final first = table.internSliceLower(source, 0, 9);
      expect(table.resolve(first), 'my-widget');
      expect(table.internSliceLower(source, 10, 19), first);
    });

    test('survives growth past the initial slot table', () {
      final table = AtomTable();
      final ids = <int>[];
      for (var index = 0; index < 3000; index++) {
        ids.add(table.intern('name-$index'));
      }
      for (var index = 0; index < 3000; index += 97) {
        final text = 'NAME-$index';
        expect(
          table.internSliceLower(StringSourceText(text), 0, text.length),
          ids[index],
        );
      }
    });
  });
}
