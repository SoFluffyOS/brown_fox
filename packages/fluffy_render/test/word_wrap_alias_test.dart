import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `word-wrap` is the legacy name of `overflow-wrap`, which Chrome reads as
// the same property: 36 of the parity sites write `word-wrap: break-word`
// and nothing else, and a long word in such a box breaks to fit it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('word-wrap: break-word breaks a word too long for its line', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div id="d" style="width:50px;word-wrap:break-word">'
      'aaaaaaaaaaaaaaaaaaaa</div></body>',
    );
    expect(doc.boxOf('d').height, 40);
  });

  test('a later word-wrap: normal undoes an overflow-wrap before it', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div id="d" style="width:50px;overflow-wrap:break-word;'
      'word-wrap:normal">aaaaaaaaaaaaaaaaaaaa</div></body>',
    );
    expect(doc.boxOf('d').height, 10);
  });

  test('@supports knows word-wrap', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><style>@supports (word-wrap: break-word) '
      '{ #d { height: 30px } }</style>'
      '<body style="margin:0"><div id="d"></div></body>',
    );
    expect(doc.boxOf('d').height, 30);
  });
}
