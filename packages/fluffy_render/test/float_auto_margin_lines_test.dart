import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The lines of a block beside a float are shortened by as much of the
// float as reaches into the block, measured from where the block stands
// once its auto margins, or the slack an over-constrained block gives its
// left margin where its parent reads from the right, have moved it. They
// were measured from where its margins as written put it, so a centred
// block lost its left margin's worth of every line to the float (arwiki's
// centred quotations beside a figure took a line more than in Chrome).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('auto margins move where the floats meet the lines', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="width:500px;overflow:hidden">'
      '<div style="float:left;width:100px;height:100px;margin-right:20px">'
      '</div><div style="margin:0 auto;width:400px">'
      '<span id="a">xxxx xxxx</span></div></div>'
      '<div style="width:500px;overflow:hidden;direction:rtl">'
      '<div style="float:left;width:100px;height:100px;margin-right:20px">'
      '</div><div style="margin:0 50px 0 0;width:400px">'
      '<span id="b">xxxx xxxx xxxx xxxx xxxx xxxx xxxx xxxx</span>'
      '</div></div>',
    );
    final rects = ClientRects(doc.layout);
    // The block starts at 50; the float reaches to 120, so its lines
    // start at 120.
    expect(rects.of(doc.byId('a')).single.left, closeTo(120, 0.01));
    // Read from the right, the block's left margin takes the slack: it
    // stands from 50 to 450, and the float leaves its lines 330 of room,
    // six words of the eight on the first.
    final lines = rects.of(doc.byId('b'));
    expect(lines.first.width, closeTo(290, 0.01));
    expect(lines.first.right, closeTo(450, 0.01));
  });
}
