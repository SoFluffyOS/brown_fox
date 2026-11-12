import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// `text-align-last` puts the last line of a paragraph and each line a
/// forced break ends on its own side, whatever `text-align` does with the
/// others, as Chrome has it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 10px letters in 100px: "aa bb cc" then "dd ee", 50px wide.
  double leftOf(
    String style, {
    String text = 'aa bb cc dd <i id=s style=display:inline-block>ee</i>',
  }) {
    final page = layoutHtml(
      '<div style="font:10px/10px x;width:100px;$style">$text</div>',
    );
    return page.boxOf('s').x;
  }

  test('the last line stands on the side text-align-last names', () {
    expect(leftOf(''), 30);
    expect(leftOf('text-align-last:right'), 80);
    expect(leftOf('text-align-last:end'), 80);
    expect(leftOf('text-align-last:center'), 55);
    expect(leftOf('text-align:right;text-align-last:left'), 30);
    expect(leftOf('text-align:right;text-align-last:start'), 30);
    expect(leftOf('text-align:justify;text-align-last:right'), 80);
  });

  test('a line a forced break ends is a last line too', () {
    expect(
      leftOf(
        'text-align-last:right',
        text: '<i id=s style=display:inline-block>aa</i><br>bb cc',
      ),
      80,
    );
    expect(
      leftOf(
        'text-align-last:center',
        text: '<i id=s style=display:inline-block>aa</i><br>b',
      ),
      40,
    );
  });

  test('other lines keep text-align, and the value is inherited', () {
    expect(
      leftOf(
        'text-align-last:right',
        text: '<i id=s style=display:inline-block>aa</i> bb cc dd ee',
      ),
      0,
    );
    final page = layoutHtml(
      '<div style="font:10px/10px x;width:100px;text-align-last:right">'
      '<p style="margin:0">aa <i id=s style=display:inline-block>bb</i></p></div>',
    );
    expect(page.boxOf('s').x, 80);
  });
}
