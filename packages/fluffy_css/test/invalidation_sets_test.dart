import 'dart:math';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

const _red = 0xFFFF0000;

String _rows(int count) {
  final out = StringBuffer('<div id="top">');
  for (var index = 0; index < count; index++) {
    out.write(
      '<div class="row" id="r$index"><span class="cell">c$index</span></div>',
    );
  }
  out.write('<ul id="list">');
  for (var index = 0; index < 20; index++) {
    out.write('<li id="i$index">$index</li>');
  }
  out.write('</ul><nav class="menu" id="menu"><a id="link">x</a></nav></div>');
  return out.toString();
}

/// Sets attribute [name] of [id] and restyles; returns how many elements
/// were styled.
int _change(StyledDocument doc, String id, int name, String value) {
  doc.arena.setAttribute(doc.byId(id), name, value);
  doc.engine.stats.reset();
  doc.engine.resolveDirty();
  return doc.engine.stats.nodesStyled;
}

/// Sets or clears the interaction [state] of [id] and every element above
/// it, as a press or a hover does, and restyles; returns how many elements
/// were styled.
int _setState(StyledDocument doc, String id, int state, {required bool on}) {
  var node = doc.byId(id);
  while (node != DocumentArena.noNode && doc.arena.isElement(node)) {
    switch (on) {
      case true:
        doc.arena.stateFlags[node] |= state;
      case false:
        doc.arena.stateFlags[node] &= ~state;
    }
    doc.engine.stateChanged(node, state);
    node = doc.arena.parentIdx[node];
  }
  doc.engine.stats.reset();
  doc.engine.resolveDirty();
  return doc.engine.stats.nodesStyled;
}

void main() {
  group('a class, id or attribute change restyles what it can reach', () {
    test('a class read above a few subjects restyles only those', () {
      final doc = StyledDocument(
        _rows(300),
        extraCss: '.dark .menu { color: red } .dark a { color: red }',
      );
      final styled = _change(doc, 'top', Atoms.classAttr, 'dark');
      expect(doc.styleOfId('menu').color, _red);
      expect(doc.styleOfId('link').color, _red);
      expect(styled, lessThan(10));
      expect(_change(doc, 'top', Atoms.classAttr, ''), lessThan(10));
      expect(doc.styleOfId('menu').color, isNot(_red));
    });

    test('a class only the element itself reads restyles only it', () {
      final doc = StyledDocument(
        _rows(300),
        extraCss: '.boxed { margin-left: 4px }',
      );
      final styled = _change(doc, 'top', Atoms.classAttr, 'boxed');
      expect(doc.styleOfId('top').pxOf(Prop.marginLeft), 4);
      expect(styled, 1);
    });

    test('an inherited value still reaches the subtree', () {
      final doc = StyledDocument(_rows(50), extraCss: '.loud { color: red }');
      _change(doc, 'top', Atoms.classAttr, 'loud');
      expect(doc.styleOfId('r49').color, _red);
      expect(doc.styleOf(doc.arena.firstChildIdx[doc.byId('r7')]).color, _red);
    });

    test('a custom property it declares reaches the elements below', () {
      final doc = StyledDocument(
        _rows(20),
        extraCss: '.warm { --tone: red } .cell { color: var(--tone, blue) }',
      );
      _change(doc, 'top', Atoms.classAttr, 'warm');
      final cell = doc.arena.firstChildIdx[doc.byId('r3')];
      expect(doc.styleOf(cell).color, _red);
    });

    test('a class read before a sibling combinator restyles later ones', () {
      final doc = StyledDocument(
        _rows(5),
        extraCss: '.on + li { color: red } .on ~ li.far { margin-left: 2px }',
      );
      _change(doc, 'i4', Atoms.classAttr, 'on');
      expect(doc.styleOfId('i5').color, _red);
      expect(doc.styleOfId('i6').color, isNot(_red));
      _change(doc, 'i9', Atoms.classAttr, 'far');
      expect(doc.styleOfId('i9').pxOf(Prop.marginLeft), 2);
    });

    test('an id and a data attribute are followed like classes', () {
      final doc = StyledDocument(
        _rows(100),
        extraCss:
            '#hot .cell { color: red } '
            '[data-state=open] > .cell { margin-left: 3px }',
      );
      final byId = _change(doc, 'r5', Atoms.idAttr, 'hot');
      final cell = doc.arena.firstChildIdx[doc.byId('hot')];
      expect(doc.styleOf(cell).color, _red);
      expect(byId, lessThan(5));
      final data = doc.arena.atoms.intern('data-state');
      final styled = _change(doc, 'r8', data, 'open');
      final opened = doc.arena.firstChildIdx[doc.byId('r8')];
      expect(doc.styleOf(opened).pxOf(Prop.marginLeft), 3);
      expect(styled, lessThan(5));
    });

    test('a child that inherits a value that does not inherit follows', () {
      final doc = StyledDocument(
        '<div id="box"><p id="kid">x</p><span id="other">y</span></div>',
        extraCss: '.wide { padding-left: 9px } p { padding-left: inherit }',
      );
      final styled = _change(doc, 'box', Atoms.classAttr, 'wide');
      expect(doc.styleOfId('kid').pxOf(Prop.paddingLeft), 9);
      expect(doc.styleOfId('other').pxOf(Prop.paddingLeft), 0);
      expect(styled, 2);
    });

    test('an inline style restyles only the element when nothing inherits', () {
      final doc = StyledDocument(_rows(200));
      final styled = _change(doc, 'top', Atoms.style, 'padding-left: 7px');
      expect(doc.styleOfId('top').pxOf(Prop.paddingLeft), 7);
      expect(styled, 1);
    });

    test('a name read inside :has() restyles the element that asks', () {
      final doc = StyledDocument(
        _rows(100),
        extraCss: '.row:has(.lit) { color: red }',
      );
      final cell = doc.arena.firstChildIdx[doc.byId('r4')];
      doc.arena.setAttribute(cell, Atoms.classAttr, 'cell lit');
      doc.engine.stats.reset();
      doc.engine.resolveDirty();
      expect(doc.styleOfId('r4').color, _red);
      expect(doc.engine.stats.nodesStyled, lessThan(10));
    });
  });

  group('an interaction state restyles what reads it', () {
    test('a state only the element itself reads restyles its chain', () {
      final doc = StyledDocument(
        _rows(300),
        extraCss: '#link:active { color: red }',
      );
      final styled = _setState(doc, 'link', StateFlags.active, on: true);
      expect(doc.styleOfId('link').color, _red);
      expect(styled, lessThan(10));
      expect(
        _setState(doc, 'link', StateFlags.active, on: false),
        lessThan(10),
      );
      expect(doc.styleOfId('link').color, isNot(_red));
    });

    test('a state no rule reads restyles nothing', () {
      final doc = StyledDocument(_rows(300), extraCss: '.row { color: red }');
      expect(_setState(doc, 'link', StateFlags.hover, on: true), 0);
    });

    test('a state read above a subject restyles that subject', () {
      final doc = StyledDocument(
        _rows(300),
        extraCss: '.menu:hover a { color: red }',
      );
      final styled = _setState(doc, 'menu', StateFlags.hover, on: true);
      expect(doc.styleOfId('link').color, _red);
      expect(styled, lessThan(10));
    });

    test('a state read before a sibling combinator restyles later ones', () {
      final doc = StyledDocument(
        _rows(5),
        extraCss: 'li:focus + li { color: red }',
      );
      _setState(doc, 'i4', StateFlags.focus, on: true);
      expect(doc.styleOfId('i5').color, _red);
      expect(doc.styleOfId('i6').color, isNot(_red));
    });

    test('a state read inside :has() restyles the element that asks', () {
      final doc = StyledDocument(
        _rows(100),
        extraCss: '.row:has(:hover) { color: red }',
      );
      final cell = doc.arena.firstChildIdx[doc.byId('r4')];
      doc.arena.stateFlags[cell] |= StateFlags.hover;
      doc.engine.stateChanged(cell, StateFlags.hover);
      doc.engine.stats.reset();
      doc.engine.resolveDirty();
      expect(doc.styleOfId('r4').color, _red);
      expect(doc.styleOfId('r5').color, isNot(_red));
      expect(doc.engine.stats.nodesStyled, lessThan(10));
    });

    test('a state that changes an inherited value reaches the subtree', () {
      final doc = StyledDocument(
        _rows(50),
        extraCss: '#top:hover { color: red }',
      );
      _setState(doc, 'top', StateFlags.hover, on: true);
      final cell = doc.arena.firstChildIdx[doc.byId('r7')];
      expect(doc.styleOf(cell).color, _red);
    });
  });

  group('restyling after edits agrees with styling afresh', () {
    const css = '''
.a .b { color: #010101 }
.a > .c { margin-left: 3px }
#x .b, #y > * { padding-left: 5px }
.b + .c { margin-top: 7px }
.c ~ .d { margin-bottom: 11px }
[data-k=on] .d { color: #020202 }
[aria-x] > span { padding-top: 13px }
.e:has(> .b) { padding-right: 17px }
.f:not(.a) span { margin-right: 19px }
:is(.d .e) { padding-bottom: 23px }
.a { --v: 29px } span { margin-left: var(--v, 1px) }
.c { color: #030303 }
div.e { padding-left: 47px } p { padding-left: inherit }
''';
    const tags = ['div', 'span', 'p'];
    const classes = ['a', 'b', 'c', 'd', 'e', 'f'];

    String page(Random random, int count) {
      final children = List<List<int>>.generate(count, (_) => []);
      for (var index = 1; index < count; index++) {
        children[random.nextInt(index)].add(index);
      }
      final out = StringBuffer();
      void write(int index) {
        final tag = tags[random.nextInt(tags.length)];
        out.write('<$tag id="n$index">');
        for (final child in children[index]) {
          write(child);
        }
        out.write('</$tag>');
      }

      write(0);
      return out.toString();
    }

    List<String> lanes(StyleEngine engine, DocumentArena arena) => [
      for (var node = 0; node < arena.length; node++)
        if (arena.isElement(node))
          [
            for (var prop = 0; prop < Prop.count; prop++)
              '${engine.styleOf(node).kindOf(prop)}:'
                  '${engine.styleOf(node).numberOf(prop)}:'
                  '${engine.styleOf(node).pxOf(prop)}',
          ].join(','),
    ];

    for (var seed = 1; seed <= 8; seed++) {
      test('random page, seed $seed', () {
        final random = Random(seed);
        final doc = StyledDocument(page(random, 300), extraCss: css);
        final arena = doc.arena;
        final dataK = arena.atoms.intern('data-k');
        final ariaX = arena.atoms.intern('aria-x');
        final nodes = [
          for (var index = 0; index < 300; index++) doc.byId('n$index'),
        ];
        for (var round = 0; round < 6; round++) {
          for (var edit = 0; edit < 25; edit++) {
            final node = nodes[random.nextInt(nodes.length)];
            switch (random.nextInt(5)) {
              case 0 || 1:
                final picked = [
                  for (final name in classes)
                    if (random.nextInt(3) == 0) name,
                ];
                arena.setAttribute(node, Atoms.classAttr, picked.join(' '));
              case 2:
                arena.setAttribute(
                  node,
                  Atoms.idAttr,
                  switch (random.nextInt(3)) {
                    0 => 'x',
                    1 => 'y',
                    _ => 'n${random.nextInt(300)}',
                  },
                );
              case 3:
                arena.setAttribute(node, dataK, switch (random.nextBool()) {
                  true => 'on',
                  false => 'off',
                });
              case 4:
                switch (random.nextBool()) {
                  case true:
                    arena.setAttribute(node, ariaX, '');
                  case false:
                    arena.removeAttribute(node, ariaX);
                }
            }
          }
          doc.engine.resolveDirty();
          final incremental = lanes(doc.engine, arena);
          final ids = List.of(arena.styleId.sublist(0, arena.length));
          final fresh = StyleEngine(arena)..addAuthorSheet(css);
          arena.styleId.fillRange(0, arena.length, fresh.pool.initialId);
          fresh.resolveAll();
          expect(incremental, lanes(fresh, arena), reason: 'round $round');
          // The fresh engine took over the arena; give it back.
          arena.styleInvalidation = doc.engine;
          arena.styleId.setRange(0, ids.length, ids);
        }
      });
    }
  });

  group('the sets follow the page sheets', () {
    const base = '.dark .menu { color: red }';
    const added = '.warm .cell { color: red }';

    /// Reads the sheets [sheets] again, as a page whose sheets changed does.
    void reread(StyledDocument doc, List<String> sheets) {
      doc.engine.clearAuthorSheets();
      for (final css in sheets) {
        doc.engine.addAuthorSheet(css);
      }
      doc.engine.resolveAll();
    }

    test('a sheet added later is read into them alone', () {
      final doc = StyledDocument(_rows(40), extraCss: base);
      _change(doc, 'top', Atoms.classAttr, 'dark');
      final first = doc.engine.invalidationRulesRead;
      expect(first, greaterThan(0));
      reread(doc, [base, added]);
      final styled = _change(doc, 'top', Atoms.classAttr, 'dark warm');
      expect(doc.engine.invalidationRulesRead - first, 1);
      final cell = doc.arena.firstChildIdx[doc.byId('r3')];
      expect(doc.styleOf(cell).color, _red);
      expect(doc.styleOfId('menu').color, _red);
      expect(styled, lessThan(50));
    });

    test('a sheet that left still gives what a fresh engine gives', () {
      final doc = StyledDocument(_rows(40), extraCss: added);
      _change(doc, 'top', Atoms.classAttr, 'warm');
      reread(doc, [base]);
      _change(doc, 'top', Atoms.classAttr, 'dark');
      final cell = doc.arena.firstChildIdx[doc.byId('r3')];
      expect(doc.styleOf(cell).color, isNot(_red));
      expect(doc.styleOfId('menu').color, _red);
      _change(doc, 'top', Atoms.classAttr, '');
      expect(doc.styleOfId('menu').color, isNot(_red));
    });

    test('sheets that left are dropped once they are most of the sets', () {
      final doc = StyledDocument(_rows(10), extraCss: base);
      _change(doc, 'top', Atoms.classAttr, 'dark');
      final rules = [
        for (var index = 0; index < 5000; index++)
          '.k$index .cell { color: red }',
      ].join(' ');
      reread(doc, [base, rules]);
      _change(doc, 'top', Atoms.classAttr, '');
      reread(doc, [base]);
      final before = doc.engine.invalidationRulesRead;
      _change(doc, 'top', Atoms.classAttr, 'k3');
      // Read again from the rules in use: the user-agent sheet and base.
      expect(doc.engine.invalidationRulesRead, greaterThan(before + 1));
      final cell = doc.arena.firstChildIdx[doc.byId('r3')];
      expect(doc.styleOf(cell).color, isNot(_red));
    });
  });
}
