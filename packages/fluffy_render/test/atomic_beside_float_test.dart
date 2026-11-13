import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// An atomic inline wider than the room beside a float moves its line down to
/// where it fits, as Chrome places it (probe t910).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const box =
      '<div style="width:300px;overflow:hidden;font:10px/10px Ahem">'
      '<div style="float:left;width:100px;height:50px"></div>';

  test('an inline-block too wide beside a float moves below it', () {
    final laid = layoutHtml(
      '$box<span id="b" style="display:inline-block;width:250px;'
      'height:10px"></span></div>',
    );
    final b = laid.boxOf('b');
    expect((b.x, b.y), (0, 50));
  });

  test('the second of two inline-blocks moves below the float', () {
    final laid = layoutHtml(
      '$box<span id="a" style="display:inline-block;width:150px;'
      'height:10px"></span> <span id="b" style="display:inline-block;'
      'width:250px;height:10px"></span></div>',
    );
    final a = laid.boxOf('a');
    final b = laid.boxOf('b');
    expect((a.x, a.y), (100, 0));
    expect((b.x, b.y), (0, 50));
  });

  test('an image too wide steps down beside a narrower lower float', () {
    final laid = layoutHtml(
      '$box<div style="float:left;clear:left;width:30px;height:30px"></div>'
      '<img id="b" style="width:250px;height:10px"></div>',
    );
    final b = laid.boxOf('b');
    expect((b.x, b.y), (30, 50));
  });

  test('an inline-block too wide beside a right float moves below it', () {
    final laid = layoutHtml(
      '<div style="width:300px;overflow:hidden;font:10px/10px Ahem">'
      '<div style="float:right;width:100px;height:50px"></div>'
      '<span id="b" style="display:inline-block;width:250px;'
      'height:10px"></span></div>',
    );
    final b = laid.boxOf('b');
    expect((b.x, b.y), (0, 50));
  });
}
