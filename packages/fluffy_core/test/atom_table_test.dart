import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

void main() {
  sliceTests();
  sharedTableTests();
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

    test('only indexes a fixed list of names by their place in it', () {
      final names = [for (var i = 0; i < 300; i++) 'name-$i'];
      final table = AtomTable.only(names);
      for (var i = 0; i < names.length; i++) {
        expect(table.lookup('name-$i'), i);
      }
      expect(table.lookup('name-300'), -1);
      expect(table.lookup('div'), -1);
      expect(AtomTable.only(const []).lookup('a'), -1);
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

void sharedTableTests() {
  group('a table copied from the shared one', () {
    test('keeps the ids of the names the shared table holds', () {
      final id = AtomTable.shared.intern('shared-name-for-test');
      final copy = AtomTable.fromShared();
      expect(copy.lookup('shared-name-for-test'), id);
      expect(copy.resolve(id), 'shared-name-for-test');
      expect(copy.hasPrefixOf(AtomTable.shared, id + 1), isTrue);
    });

    test('interns on its own without touching the shared table', () {
      final copy = AtomTable.fromShared();
      final before = AtomTable.shared.length;
      final id = copy.intern('only-in-the-copy');
      expect(copy.resolve(id), 'only-in-the-copy');
      expect(AtomTable.shared.lookup('only-in-the-copy'), -1);
      expect(AtomTable.shared.length, before);
    });

    test('a table made before the names were added is not a prefix', () {
      final early = AtomTable.fromShared();
      final id = AtomTable.shared.intern('added-after-the-early-copy');
      expect(early.hasPrefixOf(AtomTable.shared, id + 1), isFalse);
      expect(AtomTable().hasPrefixOf(AtomTable.shared, 1), isFalse);
    });

    test('slices find names the copy inherited', () {
      AtomTable.shared.intern('inherited-slice');
      final copy = AtomTable.fromShared();
      const source = StringSourceText('xx inherited-slice yy');
      expect(
        copy.internSlice(source, 3, 18),
        copy.lookup('inherited-slice'),
      );
    });
  });
}
