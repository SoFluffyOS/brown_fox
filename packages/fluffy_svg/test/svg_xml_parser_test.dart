import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_svg/engine.dart';
import 'package:flutter_test/flutter_test.dart';

/// The tree [source] parses to, as `name[attr=value](children)` text.
String shape(String source) {
  final arena = DocumentArena(AtomTable());
  final root = SvgXmlParser(arena).parse(source);
  final out = StringBuffer();
  void write(int node) {
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      switch (arena.tagAtom[child]) {
        case Atoms.text:
          final text = arena.textOf(child);
          if (text.trim().isNotEmpty) out.write('"${text.trim()}"');
        case Atoms.comment || Atoms.doctype:
          break;
        default:
          out.write(arena.atoms.resolve(arena.tagAtom[child]));
          var slot = arena.firstAttr[child];
          while (slot != DocumentArena.noNode) {
            out.write(
              '[${arena.atoms.resolve(arena.attrName[slot])}='
              '${arena.attributeAt(slot)}]',
            );
            slot = arena.attrNext[slot];
          }
          out.write('(');
          write(child);
          out.write(')');
      }
      child = arena.nextSiblingIdx[child];
    }
  }

  write(root);
  return out.toString();
}

void main() {
  group('SvgXmlParser', () {
    test('skips the prolog, comments and processing instructions', () {
      expect(
        shape(
          '<?xml version="1.0" encoding="UTF-8"?>\n'
          '<!-- made by hand -->\n'
          '<svg xmlns="http://www.w3.org/2000/svg"><?pi data?><g/></svg>',
        ),
        'svg[xmlns=http://www.w3.org/2000/svg](g())',
      );
    });

    test('self-closing tags close, names are lower-cased', () {
      expect(
        shape(
          '<svg viewBox="0 0 2 2"><linearGradient id="a"/>'
          '<rect width="1"/><rect height="2"></rect></svg>',
        ),
        'svg[viewbox=0 0 2 2](lineargradient[id=a]()rect[width=1]()'
        'rect[height=2]())',
      );
    });

    test('expands the entities the DOCTYPE declares', () {
      expect(
        shape(
          '<?xml version="1.0"?>\n'
          '<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" '
          '"http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd" [\n'
          '  <!ENTITY ns_svg "http://www.w3.org/2000/svg">\n'
          '  <!ENTITY color "#ff0000">\n'
          '  <!ENTITY both "&color; &color;">\n'
          ']>\n'
          '<svg xmlns="&ns_svg;"><rect fill="&color;" class="&both;"/></svg>',
        ),
        'svg[xmlns=http://www.w3.org/2000/svg]'
        '(rect[fill=#ff0000][class=#ff0000 #ff0000]())',
      );
    });

    test('CDATA is text, read as written', () {
      final arena = DocumentArena(AtomTable());
      final root = SvgXmlParser(arena).parse(
        '<svg><style><![CDATA[ a > b { fill: red } /* &amp; */ ]]></style></svg>',
      );
      final svg = arena.firstChildIdx[root];
      final style = arena.firstChildIdx[svg];
      expect(arena.tagAtom[style], Atoms.style);
      expect(
        arena.textContent(style).trim(),
        'a > b { fill: red } /* &amp; */',
      );
    });

    test('decodes the predefined and numeric entities', () {
      expect(
        shape(
          '<svg><text a="&lt;&amp;&#x41;&#66;&quot;">x &gt; y</text></svg>',
        ),
        'svg(text[a=<&AB"]("x > y"))',
      );
    });

    test('drops the prefix bound to the SVG namespace', () {
      expect(
        shape(
          '<svg:svg xmlns:svg="http://www.w3.org/2000/svg" '
          'xmlns:xlink="http://www.w3.org/1999/xlink">'
          '<svg:use xlink:href="#a"/><svg:circle r="1"/></svg:svg>',
        ),
        'svg[xmlns:svg=http://www.w3.org/2000/svg]'
        '[xmlns:xlink=http://www.w3.org/1999/xlink]'
        '(use[xlink:href=#a]()circle[r=1]())',
      );
    });

    test('elements of other namespaces keep their prefixed names', () {
      expect(
        shape(
          '<svg xmlns:sodipodi="http://sodipodi.sourceforge.net/DTD/sodipodi-0.dtd">'
          '<sodipodi:namedview pagecolor="#fff"/><g/></svg>',
        ),
        'svg[xmlns:sodipodi=http://sodipodi.sourceforge.net/DTD/sodipodi-0.dtd]'
        '(sodipodi:namedview[pagecolor=#fff]()g())',
      );
    });

    test('an element of another namespace declared as the default is no '
        'SVG element, whatever its name', () {
      expect(
        shape(
          '<svg xmlns="http://www.w3.org/2000/svg">'
          '<s:g xmlns="http://www.example.org/x" '
          'xmlns:s="http://www.w3.org/2000/svg"><s:rect/><rect/></s:g>'
          '<rect/></svg>',
        ),
        'svg[xmlns=http://www.w3.org/2000/svg]'
        '(g[xmlns=http://www.example.org/x]'
        '[xmlns:s=http://www.w3.org/2000/svg](rect()foreign:rect())rect())',
      );
    });

    test('a nested entity that grows without end is cut short', () {
      final source = StringBuffer('<!DOCTYPE svg [<!ENTITY a0 "xxxxxxxxxx">');
      for (var level = 1; level < 12; level++) {
        source.write(
          '<!ENTITY a$level "${'&a${level - 1};' * 10}">',
        );
      }
      source.write(']><svg><text>&a11;</text></svg>');
      final arena = DocumentArena(AtomTable());
      SvgXmlParser(arena).parse(source.toString());
      final length = arena.sourceOf(0)?.length ?? 0;
      expect(length, lessThan(8 * 1024 * 1024));
    });
  });

  group('SvgImage', () {
    test('a document with a DOCTYPE and entities parses to its picture', () {
      final image = SvgImage.parse(
        '<?xml version="1.0"?>\n'
        '<!DOCTYPE svg [<!ENTITY ns "http://www.w3.org/2000/svg">]>\n'
        '<svg xmlns="&ns;" width="24" height="12"><rect/></svg>',
      );
      expect([image?.width, image?.height], [24, 12]);
    });

    test('a comment before the DOCTYPE does not hide it', () {
      final image = SvgImage.parse(
        '<!-- drawn as <svg> by a tool -->\n'
        '<!DOCTYPE svg [<!ENTITY w "24">]>\n'
        '<svg xmlns="http://www.w3.org/2000/svg" width="&w;" height="12">'
        '<rect/></svg>',
      );
      expect([image?.width, image?.height], [24, 12]);
    });

    test('a size is the number its attribute starts with', () {
      (double?, double?) size(String width, String height) {
        final image = SvgImage.parse(
          '<svg xmlns="http://www.w3.org/2000/svg" width="$width" '
          'height="$height" viewBox="0 0 40 20"><rect/></svg>',
        );
        return (image?.width, image?.height);
      }

      expect(size(' 12.5px', '6'), (12.5, 6.0));
      expect(size('5.', '7.25.5'), (5.0, 7.25));
      expect(size('\u00a016', '\n8em'), (16.0, 8.0));
      // No number of its own: the viewBox's aspect gives it from the other.
      expect(size('.5', '10'), (20.0, 10.0));
      expect(size('-4', '10'), (20.0, 10.0));
      expect(size('50%', '10'), (20.0, 10.0));
    });

    test('a document whose elements carry the svg prefix is a picture', () {
      final image = SvgImage.parse(
        '<svg:svg xmlns:svg="http://www.w3.org/2000/svg" width="8" '
        'height="6"><svg:rect width="8" height="6"/></svg:svg>',
      );
      expect([image?.width, image?.height], [8, 6]);
    });
  });
}
