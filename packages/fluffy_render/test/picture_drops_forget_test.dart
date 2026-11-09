import 'package:fluffy_render/src/layout/layout_store.dart';
import 'package:flutter_test/flutter_test.dart';

// How far a generated picture stands below its placeholder is kept by node.
// When the document drops nodes to parse its markup again from them, the
// nodes that take their indices are laid out as new ones, and nothing of
// the old pictures may stay behind for them.
void main() {
  test('forgetting nodes forgets how far their pictures stand down', () {
    final store = LayoutStore()
      ..pictureDrops[3] = 2.5
      ..pictureDrops[7] = 1
      ..pictureDrops[12] = 4;
    store.forgetFrom(5, 10);
    expect(store.pictureDrops, {3: 2.5, 12: 4});
  });
}
