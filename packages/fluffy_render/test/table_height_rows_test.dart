import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A table taller than its rows gives them the room left, as Chrome does:
// rows of a percentage height first, then the rows of no set height
// (numbers from headless Chrome; troyhunt.com's page, a table 100% tall
// whose first row is 100% tall, left its footer at the top of the view).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<double> heights(String rows, List<String> ids) {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:16px/18px Ahem">'
      '<table style="height:300px" cellspacing="0">$rows</table></body>',
    );
    return [for (final id in ids) doc.boxOf(id).height];
  }

  test('rows of no set height share what the table leaves', () {
    expect(
      heights('<tr id="a"><td>a</td></tr><tr id="b"><td>b</td></tr>', [
        'a',
        'b',
      ]),
      [150, 150],
    );
    expect(
      heights(
        '<tr id="a" style="height:50px"><td>a</td></tr>'
        '<tr id="b"><td>b</td></tr>',
        ['a', 'b'],
      ),
      [50, 250],
    );
  });

  test('a row of a percentage height takes its share first', () {
    expect(
      heights(
        '<tr id="a" style="height:100%"><td>a</td></tr>'
        '<tr id="b" style="height:1px"><td>b</td></tr>',
        ['a', 'b'],
      ),
      [280, 20],
    );
  });
}
