import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A table sized by its content is wide enough for each column that asks
// for a percentage to get that share of it, as Chrome sizes it: the other
// columns take what the percentages leave, and a percentage column is at
// least as wide as its content. 10px letters, no padding, no spacing, in
// a 600px block.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument layout(String cells) => layoutHtml(
    '<!DOCTYPE html><div style="width:600px"><table id="t"><tr>$cells</tr>'
    '</table></div>',
    css:
        'body { margin: 0 } table { border-spacing: 0; '
        'font: 10px/20px Ahem } td { padding: 0 }',
  );

  test('the other columns take what the percentages leave', () {
    final doc = layout(
      '<td id="a" style="width:50%">x</td><td id="b">xxxxxx</td>',
    );
    expect(doc.boxOf('t').width, 120);
    expect(doc.boxOf('a').width, 60);
    final three = layout(
      '<td style="width:20%">x</td><td style="width:30%">x</td>'
      '<td id="c">xxxxx</td>',
    );
    expect(three.boxOf('t').width, 100);
    expect(three.boxOf('c').width, 50);
  });

  test('a percentage column is as wide as its content needs', () {
    final doc = layout('<td id="a" style="width:25%">xxxx</td>');
    expect(doc.boxOf('t').width, 160);
  });

  test('all of the width in percentages takes all the room', () {
    final doc = layout('<td style="width:100%">x</td><td id="b">x</td>');
    expect(doc.boxOf('t').width, 600);
  });
}
