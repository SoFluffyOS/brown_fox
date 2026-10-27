import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source) =>
    DomHarness('<html><body><div id="d"></div></body></html>').show(source);

void main() {
  group('DOMRect', () {
    test('computes edges, even for negative sizes', () {
      expect(
        eval('''
          const r = new DOMRect(10, 20, 30, 40); const n = new DOMRect(10, 10, -4, -6);
          result = [r.left, r.right, r.top, r.bottom, n.left, n.right, n.top, n.bottom,
            r instanceof DOMRectReadOnly, JSON.stringify(DOMRect.fromRect({ x: 1, width: 2 }))].join('|');
        '''),
        "'10|40|20|60|6|10|4|10|true|{\"x\":1,\"y\":0,\"width\":2,\"height\":0,\"top\":0,\"right\":3,\"bottom\":0,\"left\":1}'",
      );
    });

    test('getBoundingClientRect returns a DOMRect', () {
      expect(
        eval('''
          const r = document.getElementById('d').getBoundingClientRect();
          result = [r instanceof DOMRect, r.width, typeof r.toJSON, document.getElementById('d').getClientRects().length].join();
        '''),
        "'true,0,function,1'",
      );
    });
  });

  test('the root element is as big as the viewport, read without layout', () {
    final dom = DomHarness(
      '<html><body><div id="d"></div></body></html>',
    ).load();
    dom.environment
      ..viewportWidth = 1024
      ..viewportHeight = 700;
    final reads = dom.environment.layoutReads;
    expect(
      '${dom.run('result = [document.documentElement.clientWidth, '
          'document.documentElement.clientHeight].join();')}',
      '1024,700',
    );
    expect(dom.environment.layoutReads, reads);
  });

  group('DOMPoint', () {
    test('defaults, fromPoint and matrixTransform', () {
      expect(
        eval('''
          const p = new DOMPoint(1, 2);
          const t = p.matrixTransform(new DOMMatrix().translate(10, 20));
          result = [p.z, p.w, t.x, t.y, DOMPoint.fromPoint({ x: 5 }).w].join();
        '''),
        "'0,1,11,22,1'",
      );
    });
  });

  group('DOMMatrix', () {
    test('identity, translate, scale and toString', () {
      expect(
        eval('''
          const m = new DOMMatrix();
          const a = m.translate(10, 5).scale(2);
          result = [m.isIdentity, m.is2D, a.toString(), a.a, a.d, a.e, a.f, String(m)].join('|');
        '''),
        "'true|true|matrix(2, 0, 0, 2, 10, 5)|2|2|10|5|matrix(1, 0, 0, 1, 0, 0)'",
      );
    });

    test('parses CSS transform strings', () {
      expect(
        eval('''
          const m = new DOMMatrix('translate(10px, 20px) scale(2)');
          const r = new DOMMatrix('rotate(90deg)');
          result = [m.toString(), r.a.toFixed(3), r.b.toFixed(3), new DOMMatrix('matrix(1,2,3,4,5,6)').toString(),
            new DOMMatrix('none').isIdentity].join('|');
        '''),
        "'matrix(2, 0, 0, 2, 10, 20)|0.000|1.000|matrix(1, 2, 3, 4, 5, 6)|true'",
      );
    });

    test('multiply, inverse and transformPoint', () {
      expect(
        eval('''
          const m = new DOMMatrix().translate(5, 6).rotate(90);
          const inv = m.inverse();
          const back = inv.multiply(m);
          const p = m.transformPoint({ x: 1, y: 0 });
          result = [back.isIdentity || Math.abs(back.a - 1) < 1e-9, Math.round(p.x), Math.round(p.y)].join();
        '''),
        "'true,5,7'",
      );
    });

    test('3D matrices serialize as matrix3d', () {
      expect(
        eval('''
          const m = new DOMMatrix().translate(1, 2, 3);
          result = [m.is2D, m.toString(), m.m43].join('|');
        '''),
        "'false|matrix3d(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 1, 2, 3, 1)|3'",
      );
    });

    test('mutating *Self methods change the matrix', () {
      expect(
        eval('''
          const m = new DOMMatrix([1, 0, 0, 1, 0, 0]);
          m.translateSelf(3, 4).scaleSelf(2); m.e = 9;
          result = [m.toString(), new DOMMatrix([1, 2, 3, 4, 5, 6]).inverse().is2D].join('|');
        '''),
        "'matrix(2, 0, 0, 2, 9, 4)|true'",
      );
    });

    test('invalid strings throw', () {
      expect(
        eval(
          "try { new DOMMatrix('banana(1)') } catch (e) { result = e.name }",
        ),
        "'SyntaxError'",
      );
    });
  });
}
