import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  group('Node constants', () {
    test('exist on the constructor and on every node', () {
      final dom = DomHarness('<div id="a"></div>');
      expect(
        dom.run(
          'const d = document.getElementById("a");'
          'result = [Node.ELEMENT_NODE, Node.ATTRIBUTE_NODE, Node.TEXT_NODE,'
          'Node.CDATA_SECTION_NODE, Node.PROCESSING_INSTRUCTION_NODE,'
          'Node.COMMENT_NODE, Node.DOCUMENT_NODE, Node.DOCUMENT_TYPE_NODE,'
          'Node.DOCUMENT_FRAGMENT_NODE, d.ELEMENT_NODE, document.DOCUMENT_NODE,'
          'd.firstChild, Node.DOCUMENT_POSITION_DISCONNECTED,'
          'Node.DOCUMENT_POSITION_PRECEDING, Node.DOCUMENT_POSITION_FOLLOWING,'
          'Node.DOCUMENT_POSITION_CONTAINS, Node.DOCUMENT_POSITION_CONTAINED_BY,'
          'Node.DOCUMENT_POSITION_IMPLEMENTATION_SPECIFIC,'
          'document.createTextNode("x").TEXT_NODE,'
          'Element.ELEMENT_NODE, Text.TEXT_NODE, Document.DOCUMENT_NODE].join();',
        ),
        '1,2,3,4,7,8,9,10,11,1,9,,1,2,4,8,16,32,3,1,3,9',
      );
    });
  });
}
