import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A button taller than its text centres the text and stands on its
// baseline where the text is, as Chrome lines it up (gov.uk's 50px search
// button left its line 54px tall, Chrome 50).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  double lineOf(String box) => layoutHtml(
    '<!DOCTYPE html><body style="margin:0;font:16px Ahem">'
    '<div id="d">$box</div></body>',
  ).boxOf('d').height;

  test('a button stands on its centred text', () {
    expect(
      lineOf(
        '<button style="width:50px;height:50px;padding:0;border:0">Go'
        '</button>x',
      ),
      50,
    );
  });
}
