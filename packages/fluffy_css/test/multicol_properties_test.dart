import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('columns sets a width, a count or both, and leaves the rest auto', () {
    final doc = StyledDocument(
      '<div id="w"></div><div id="c"></div><div id="b"></div>'
      '<div id="r"></div><div id="l"></div><div id="n"></div>',
      extraCss:
          '#w { columns: 12em } #c { columns: 3 } #b { columns: 3 10px } '
          '#r { columns: 10px auto } #l { column-count: 2; column-width: 5px } '
          '#n { columns: 2 3 }',
    );
    String of(String id) {
      final style = doc.styleOfId(id);
      final width = switch (style.isAuto(Prop.columnWidth)) {
        true => 'auto',
        false => '${style.pxOf(Prop.columnWidth)}',
      };
      final count = switch (style.isAuto(Prop.columnCount)) {
        true => 'auto',
        false => '${style.numberOf(Prop.columnCount).toInt()}',
      };
      return '$width $count';
    }

    expect(of('w'), '192.0 auto');
    expect(of('c'), 'auto 3');
    expect(of('b'), '10.0 3');
    expect(of('r'), '10.0 auto');
    expect(of('l'), '5.0 2');
    expect(of('n'), 'auto auto');
  });
}
