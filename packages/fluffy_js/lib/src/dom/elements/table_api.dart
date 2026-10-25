import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/dom/elements/element_api_base.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// `HTMLTableElement`, `HTMLTableSectionElement`, `HTMLTableRowElement` and
/// `HTMLTableCellElement`: rows, cells, sections and the methods that make
/// and remove them.
final class TableApi extends ElementApiBase {
  TableApi(super.ctx, super.state);

  bool _is(int node, int tag) =>
      arena.isElement(node) && arena.tagAtom[node] == tag;

  Iterable<int> _children(int node) sync* {
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child)) yield child;
      child = arena.nextSiblingIdx[child];
    }
  }

  int _childOf(int node, int tag) {
    for (final child in _children(node)) {
      if (arena.tagAtom[child] == tag) return child;
    }
    return DocumentArena.noNode;
  }

  /// `table.rows`: the head's rows, then the bodies' and the table's own,
  /// then the foot's.
  List<int> rowsOf(int table) {
    final head = <int>[];
    final body = <int>[];
    final foot = <int>[];
    for (final child in _children(table)) {
      final tag = arena.tagAtom[child];
      if (tag == Atoms.tr) body.add(child);
      final rows = switch (tag) {
        Atoms.thead => head,
        Atoms.tbody => body,
        Atoms.tfoot => foot,
        _ => null,
      };
      if (rows == null) continue;
      for (final row in _children(child)) {
        if (arena.tagAtom[row] == Atoms.tr) rows.add(row);
      }
    }
    return [...head, ...body, ...foot];
  }

  List<int> _rowsIn(int section) => [
    for (final child in _children(section))
      if (arena.tagAtom[child] == Atoms.tr) child,
  ];

  List<int> _cellsOf(int row) => [
    for (final child in _children(row))
      if (arena.tagAtom[child] == Atoms.td || arena.tagAtom[child] == Atoms.th)
        child,
  ];

  int _make(int tag) => ctx.createDetachedElement(tag);

  void install() {
    if (protoOf('table') case final table?) {
      vm.fillOnFirstUse([table], () => _table(table));
    }
    for (final tag in const ['thead', 'tbody', 'tfoot']) {
      if (protoOf(tag) case final section?) {
        vm.fillOnFirstUse([section], () => _section(section));
      }
    }
    if (protoOf('tr') case final row?) {
      vm.fillOnFirstUse([row], () => _row(row));
    }
    for (final tag in const ['td', 'th']) {
      if (protoOf(tag) case final cell?) {
        vm.fillOnFirstUse([cell], () => _cell(cell));
      }
    }
  }

  void _table(JsObject proto) {
    vm.accessor(proto, 'rows', (thisValue, _) {
      final table = self(thisValue);
      return ctx.htmlCollection(() => rowsOf(table), attributeSensitive: false);
    });
    vm.accessor(proto, 'tBodies', (thisValue, _) {
      final table = self(thisValue);
      return ctx.htmlCollection(
        () => [
          for (final child in _children(table))
            if (arena.tagAtom[child] == Atoms.tbody) child,
        ],
        attributeSensitive: false,
      );
    });
    for (final (name, tag) in [
      ('caption', Atoms.caption),
      ('tHead', Atoms.thead),
      ('tFoot', Atoms.tfoot),
    ]) {
      vm.accessor(
        proto,
        name,
        (thisValue, _) => ctx.wrap(_childOf(self(thisValue), tag)),
        (thisValue, args) {
          final table = self(thisValue);
          final given = arg(args, 0);
          final node = ctx.unwrap(given);
          if (given != null && !_is(node, tag)) {
            vm.throwDomError(
              'HierarchyRequestError',
              "Failed to set the '$name' property on 'HTMLTableElement': Not "
                  'a ${arena.atoms.resolve(tag)} element.',
            );
          }
          final old = _childOf(table, tag);
          if (old != DocumentArena.noNode) ctx.removeNode(old);
          if (node != DocumentArena.noNode) _place(table, node, tag);
          return undefined;
        },
      );
    }
    for (final (name, tag) in [
      ('createCaption', Atoms.caption),
      ('createTHead', Atoms.thead),
      ('createTFoot', Atoms.tfoot),
    ]) {
      vm.method(proto, name, (thisValue, _) {
        final table = self(thisValue);
        final existing = _childOf(table, tag);
        if (existing != DocumentArena.noNode) return ctx.wrap(existing);
        final made = _make(tag);
        _place(table, made, tag);
        return ctx.wrap(made);
      });
    }
    for (final (name, tag) in [
      ('deleteCaption', Atoms.caption),
      ('deleteTHead', Atoms.thead),
      ('deleteTFoot', Atoms.tfoot),
    ]) {
      vm.method(proto, name, (thisValue, _) {
        final existing = _childOf(self(thisValue), tag);
        if (existing != DocumentArena.noNode) ctx.removeNode(existing);
        return undefined;
      });
    }
    vm.method(proto, 'createTBody', (thisValue, _) {
      final table = self(thisValue);
      final body = _make(Atoms.tbody);
      var lastBody = DocumentArena.noNode;
      for (final child in _children(table)) {
        if (arena.tagAtom[child] == Atoms.tbody) lastBody = child;
      }
      final reference = switch (lastBody == DocumentArena.noNode) {
        true => DocumentArena.noNode,
        false => arena.nextSiblingIdx[lastBody],
      };
      ctx.insertChild(table, body, reference);
      return ctx.wrap(body);
    });
    vm.method(proto, 'insertRow', (thisValue, args) {
      final table = self(thisValue);
      final index = _index(arg(args, 0));
      final rows = rowsOf(table);
      if (index < -1 || index > rows.length) {
        indexError('insertRow', 'HTMLTableElement', index, rows.length);
      }
      final row = _make(Atoms.tr);
      if (rows.isEmpty) {
        var lastBody = DocumentArena.noNode;
        for (final child in _children(table)) {
          if (arena.tagAtom[child] == Atoms.tbody) lastBody = child;
        }
        if (lastBody == DocumentArena.noNode) {
          lastBody = _make(Atoms.tbody);
          ctx.insertChild(table, lastBody, DocumentArena.noNode);
        }
        ctx.insertChild(lastBody, row, DocumentArena.noNode);
        return ctx.wrap(row);
      }
      if (index == -1 || index == rows.length) {
        ctx.insertChild(arena.parentIdx[rows.last], row, DocumentArena.noNode);
        return ctx.wrap(row);
      }
      final before = rows[index];
      ctx.insertChild(arena.parentIdx[before], row, before);
      return ctx.wrap(row);
    });
    vm.method(proto, 'deleteRow', (thisValue, args) {
      final rows = rowsOf(self(thisValue));
      _deleteAt(rows, _index(arg(args, 0)), 'deleteRow', 'HTMLTableElement');
      return undefined;
    }, arity: 1);
  }

  int _index(Object? value) => switch (value) {
    final value when identical(value, undefined) => -1,
    final value => vm.toInteger(value),
  };

  void _deleteAt(List<int> items, int index, String method, String type) {
    if (index == -1) {
      if (items.isNotEmpty) ctx.removeNode(items.last);
      return;
    }
    if (index < 0 || index >= items.length) {
      indexError(method, type, index, items.length);
    }
    ctx.removeNode(items[index]);
  }

  /// Puts a caption first, a head after any caption and column groups, and a
  /// foot last.
  void _place(int table, int node, int tag) {
    if (tag == Atoms.tfoot) {
      ctx.insertChild(table, node, DocumentArena.noNode);
      return;
    }
    var reference = arena.firstChildIdx[table];
    if (tag == Atoms.thead) {
      while (reference != DocumentArena.noNode &&
          (!arena.isElement(reference) ||
              arena.tagAtom[reference] == Atoms.caption ||
              arena.tagAtom[reference] == Atoms.colgroup)) {
        reference = arena.nextSiblingIdx[reference];
      }
    }
    ctx.insertChild(table, node, reference);
  }

  void _section(JsObject proto) {
    vm.accessor(proto, 'rows', (thisValue, _) {
      final section = self(thisValue);
      return ctx.htmlCollection(
        () => _rowsIn(section),
        attributeSensitive: false,
      );
    });
    vm.method(proto, 'insertRow', (thisValue, args) {
      final section = self(thisValue);
      final index = _index(arg(args, 0));
      final rows = _rowsIn(section);
      if (index < -1 || index > rows.length) {
        indexError('insertRow', 'HTMLTableSectionElement', index, rows.length);
      }
      final row = _make(Atoms.tr);
      final before = switch (index == -1 || index == rows.length) {
        true => DocumentArena.noNode,
        false => rows[index],
      };
      ctx.insertChild(section, row, before);
      return ctx.wrap(row);
    });
    vm.method(proto, 'deleteRow', (thisValue, args) {
      _deleteAt(
        _rowsIn(self(thisValue)),
        _index(arg(args, 0)),
        'deleteRow',
        'HTMLTableSectionElement',
      );
      return undefined;
    }, arity: 1);
  }

  int _tableOf(int row) {
    final parent = arena.parentIdx[row];
    if (parent == DocumentArena.noNode) return parent;
    if (arena.tagAtom[parent] == Atoms.table) return parent;
    final grand = arena.parentIdx[parent];
    final inSection =
        grand != DocumentArena.noNode && arena.tagAtom[grand] == Atoms.table;
    if (inSection) return grand;
    return DocumentArena.noNode;
  }

  void _row(JsObject proto) {
    vm.accessor(proto, 'cells', (thisValue, _) {
      final row = self(thisValue);
      return ctx.htmlCollection(() => _cellsOf(row), attributeSensitive: false);
    });
    vm.accessor(proto, 'rowIndex', (thisValue, _) {
      final row = self(thisValue);
      final table = _tableOf(row);
      if (table == DocumentArena.noNode) return -1;
      return rowsOf(table).indexOf(row);
    });
    vm.accessor(proto, 'sectionRowIndex', (thisValue, _) {
      final row = self(thisValue);
      final parent = arena.parentIdx[row];
      if (parent == DocumentArena.noNode) return -1;
      return _rowsIn(parent).indexOf(row);
    });
    vm.method(proto, 'insertCell', (thisValue, args) {
      final row = self(thisValue);
      final index = _index(arg(args, 0));
      final cells = _cellsOf(row);
      if (index < -1 || index > cells.length) {
        indexError('insertCell', 'HTMLTableRowElement', index, cells.length);
      }
      final cell = _make(Atoms.td);
      final before = switch (index == -1 || index == cells.length) {
        true => DocumentArena.noNode,
        false => cells[index],
      };
      ctx.insertChild(row, cell, before);
      return ctx.wrap(cell);
    });
    vm.method(proto, 'deleteCell', (thisValue, args) {
      _deleteAt(
        _cellsOf(self(thisValue)),
        _index(arg(args, 0)),
        'deleteCell',
        'HTMLTableRowElement',
      );
      return undefined;
    }, arity: 1);
  }

  void _cell(JsObject proto) {
    vm.accessor(proto, 'cellIndex', (thisValue, _) {
      final cell = self(thisValue);
      final row = arena.parentIdx[cell];
      if (row == DocumentArena.noNode || arena.tagAtom[row] != Atoms.tr) {
        return -1;
      }
      return _cellsOf(row).indexOf(cell);
    });
    reflectString(proto, 'headers', 'headers');
    reflectString(proto, 'abbr', 'abbr');
    reflectKeyword(
      proto,
      'scope',
      'scope',
      const {'row', 'col', 'rowgroup', 'colgroup'},
      missing: '',
      invalid: '',
    );
    reflectInteger(proto, 'colSpan', 'colspan', fallback: 1, minimum: 1);
    reflectInteger(proto, 'rowSpan', 'rowspan', fallback: 1, minimum: 0);
  }
}
