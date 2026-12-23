import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

/// The largest whole number JavaScript counts up to without gaps.
const _largestExact = 0x1FFFFFFFFFFFFF;

void main() {
  test('the parts sort by origin, layer, specificity, then order', () {
    final keys = [
      CascadeKey.of(origin: 0, layerRank: 1, specificity: 1, order: 0),
      CascadeKey.of(origin: 0, layerRank: 255, specificity: 0, order: 9),
      CascadeKey.of(origin: 0, layerRank: 255, specificity: 1, order: 5),
      CascadeKey.baseSelect,
      CascadeKey.hint,
      CascadeKey.of(origin: 1, layerRank: 1, specificity: 0, order: 0),
      CascadeKey.of(origin: 2, layerRank: 1, specificity: 1023, order: 7),
      CascadeKey.of(origin: 2, layerRank: 1, specificity: 1 << 10, order: 0),
      CascadeKey.of(origin: 2, layerRank: 1, specificity: 1 << 20, order: 0),
      CascadeKey.of(origin: 2, layerRank: 1, specificity: 1 << 20, order: 1),
      CascadeKey.of(origin: 2, layerRank: 255, specificity: 0, order: 0),
    ];
    expect([...keys]..sort(), keys);
    expect(keys.toSet(), hasLength(keys.length));
  });

  test('the largest key is one JavaScript holds exactly', () {
    final largest = CascadeKey.of(
      origin: 2,
      layerRank: 255,
      specificity: 0x3FFFFFFF,
      order: CascadeKey.maxOrder,
    );
    expect(largest, lessThanOrEqualTo(_largestExact));
    expect(largest - 1, isNot(largest));
    expect(CascadeKey.originOf(largest), 2);
    expect(CascadeKey.layerRankOf(largest), 255);
  });

  test('importance turns origins and layers around, and nothing else', () {
    int turned(int origin, int layerRank, int order) => CascadeKey.important(
      CascadeKey.of(
        origin: origin,
        layerRank: layerRank,
        specificity: 1,
        order: order,
      ),
    );
    expect(turned(0, 255, 0), greaterThan(turned(2, 255, 0)));
    expect(turned(2, 1, 0), greaterThan(turned(2, 255, 0)));
    expect(turned(2, 1, 1), greaterThan(turned(2, 1, 0)));
  });

  test("a page's rule beats the browser's for the same element", () {
    final doc = StyledDocument(
      '<style>.cards { display: grid }</style><div id="d" class="cards"></div>',
    );
    expect(doc.styleOfId('d').display, Kw.grid);
  });

  test('every attribute name has a bit a browser keeps', () {
    for (var name = 0; name < 128; name++) {
      expect(RuleIndex.attributeBit(name), inInclusiveRange(1, 0x80000000));
    }
  });

  test('a table shares every name with itself', () {
    final atoms = AtomTable();
    final length = atoms.commonPrefix(atoms);
    expect(length, greaterThanOrEqualTo(atoms.intern('new-name')));
  });

  test('listeners of nodes far apart keep their own keys', () {
    final near = DocumentArena.listenerKey(1, 7);
    final far = DocumentArena.listenerKey(257, 7);
    expect(near, isNot(far));
    expect(
      DocumentArena.listenerKey(1 << 28, 0xFFFFFF),
      lessThan(_largestExact),
    );
  });
}
