import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

void main() {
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
