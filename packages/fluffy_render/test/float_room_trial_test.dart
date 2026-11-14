import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Twenty blocks, each a float of [floatHeight] and a run of text after it
/// in 20px lines.
String _page(double floatHeight, String text) {
  final block =
      '<div style="display:flow-root;width:300px;font-size:20px">'
      '<div style="float:left;width:12px;height:${floatHeight}px"></div>'
      '$text</div>';
  return List.filled(20, block).join();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('text beside a float', () {
    test('is laid out once when the float ends within its first line', () {
      final document = layoutHtml(
        _page(14, 'Title words<br>'),
        width: 600,
        height: 100000,
      );
      expect(document.layout.runsLaidOut, 20);
    });

    test('is laid out once when the float starts within its first line', () {
      final document = layoutHtml(
        List.filled(
          20,
          '<div style="display:flow-root;width:300px;font-size:20px">'
          '<div style="float:left;width:12px;height:30px;margin-top:5px">'
          '</div>Title words<br></div>',
        ).join(),
        width: 600,
        height: 100000,
      );
      expect(document.layout.runsLaidOut, 20);
    });

    test('takes the room of a float as tall as all its lines at once', () {
      final document = layoutHtml(
        _page(100, 'Title words'),
        width: 600,
        height: 100000,
      );
      expect(document.layout.runsLaidOut, 20);
    });

    test(
      'below a float that ends within its first line uses the full width',
      () {
        final document = layoutHtml(
          '<div id="b" style="width:120px;font-size:20px">'
          '<div style="float:left;width:30px;height:14px"></div>'
          'aaaa bbbb cccc dddd</div>',
          width: 600,
          height: 100000,
        );
        final block = document.byId('b');
        // Ahem: 20px a letter. The first line has 90px beside the float, so
        // holds "aaaa"; below it the lines hold one word each in 120px.
        expect(document.layout.height(block), 80);
      },
    );
  });
}
