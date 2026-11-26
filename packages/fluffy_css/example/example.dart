// ignore_for_file: avoid_print

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';

/// Styles a two-element tree with an author sheet and reads a computed value.
void main() {
  final atoms = AtomTable();
  final arena = DocumentArena(atoms);

  final root = arena.createElement(atoms.intern('div'));
  final child = arena.createElement(atoms.intern('p'));
  arena.setAttribute(child, atoms.intern('class'), 'note');
  arena.appendChild(root, child);

  final engine = StyleEngine(arena)
    ..addAuthorSheet('div { font-size: 20px } .note { margin-top: 4px }');
  engine.resolveAll();

  final style = engine.styleOf(child);
  print('font-size: ${style.fontSize}'); // inherited from the div: 20.0
}
