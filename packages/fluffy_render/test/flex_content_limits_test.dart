import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// max-width: max-content and fit-content hold a growing flex item to its
// content, as in Chrome (lego.com's menu labels, flex: 1 0 6ch with
// max-width: max-content, grew to 6ch where Chrome keeps them to the word).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a content keyword limits a flex item', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="display:flex;width:400px"><span id="a" '
      'style="flex:1 0 6ch;max-width:max-content">Shop</span>'
      '<span>x</span></div>'
      '<div style="display:flex;width:400px"><span id="b" '
      'style="flex:1 0 0;max-width:fit-content">Shop more</span>'
      '<span>x</span></div></body>',
    );
    expect(doc.boxOf('a').width, 40);
    expect(doc.boxOf('b').width, 90);
  });
}
