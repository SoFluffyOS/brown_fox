import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/collections.dart';
import 'package:fluffy_js/src/dom/elements/element_api_base.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// `HTMLSelectElement`, `HTMLOptionElement`, `HTMLOptGroupElement` and the
/// `HTMLOptionsCollection` that `select.options` hands out.
final class SelectApi extends ElementApiBase {
  SelectApi(super.ctx, super.state);

  late final JsObject _optionsProto;
  final Map<int, JsNodeCollection> _optionLists = {};
  final Map<JsObject, int> _listOwners = Map.identity();

  void install() {
    _optionsProto = JsObject(ctx.htmlCollectionProto)
      ..hidesFromEnumeration = true;
    vm.defineConstructor(
      'HTMLOptionsCollection',
      _optionsProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    _optionsMembers();
    _optionConstructor();
    if (protoOf('select') case final select?) _select(select);
    if (protoOf('option') case final option?) _option(option);
    if (protoOf('optgroup') case final group?) {
      reflectString(group, 'label', 'label');
      reflectBoolean(group, 'disabled', 'disabled');
    }
  }

  /// `select.options`: one live list per select, so `options === options`.
  JsNodeCollection optionsOf(int select) {
    final existing = _optionLists[select];
    if (existing != null) return existing;
    final list = JsNodeCollection(
      _optionsProto,
      ctx,
      isHtmlCollection: true,
      select: () => state.options(select),
    )..indexSetter = ((index, value) => _setIndex(select, index, value));
    _listOwners[list] = select;
    return _optionLists[select] = list;
  }

  int _selectOfList(Object? thisValue) {
    final owner = switch (thisValue) {
      final JsObject list => _listOwners[list],
      _ => null,
    };
    if (owner == null) vm.throwError('TypeError', 'Illegal invocation');
    return owner;
  }

  void _optionsMembers() {
    final proto = _optionsProto;
    vm.accessor(
      proto,
      'length',
      (thisValue, _) => state.options(_selectOfList(thisValue)).length,
      (thisValue, args) {
        _setLength(_selectOfList(thisValue), vm.toInteger(arg(args, 0)));
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'selectedIndex',
      (thisValue, _) => state.selectedIndex(_selectOfList(thisValue)),
      (thisValue, args) {
        state.selectIndex(_selectOfList(thisValue), vm.toInteger(arg(args, 0)));
        return undefined;
      },
    );
    vm.method(proto, 'add', (thisValue, args) {
      _add(_selectOfList(thisValue), arg(args, 0), arg(args, 1));
      return undefined;
    }, arity: 1);
    vm.method(proto, 'remove', (thisValue, args) {
      _removeAt(_selectOfList(thisValue), vm.toInteger(arg(args, 0)));
      return undefined;
    }, arity: 1);
  }

  /// `new Option(text, value, defaultSelected, selected)`.
  void _optionConstructor() {
    final proto = protoOf('option');
    if (proto == null) return;
    vm.defineConstructor(
      'Option',
      proto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'Option': Please use the 'new' operator.",
      ),
      (args, _) {
        final option = ctx.createDetachedElement(Atoms.option);
        final label = arg(args, 0);
        if (!identical(label, undefined)) {
          arena.appendChild(option, arena.createTextNode(text(label)));
        }
        final value = arg(args, 1);
        if (!identical(value, undefined)) {
          arena.setAttribute(option, Atoms.valueAttr, text(value));
        }
        final byDefault = vm.toBoolean(arg(args, 2));
        final selected = vm.toBoolean(arg(args, 3));
        if (byDefault) arena.setAttribute(option, state.selectedAtom, '');
        if (byDefault != selected) state.setSelected(option, selected);
        return ctx.wrap(option);
      },
      arity: 0,
    );
    proto.put('constructor', vm.globalObject.lookup('HTMLOptionElement'));
  }

  void _select(JsObject proto) {
    vm.accessor(proto, 'type', (thisValue, _) {
      return switch (state.isMultiple(self(thisValue))) {
        true => 'select-multiple',
        false => 'select-one',
      };
    });
    vm.accessor(proto, 'options', (thisValue, _) => optionsOf(self(thisValue)));
    vm.accessor(
      proto,
      'length',
      (thisValue, _) => state.options(self(thisValue)).length,
      (thisValue, args) {
        _setLength(self(thisValue), vm.toInteger(arg(args, 0)));
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'selectedIndex',
      (thisValue, _) => state.selectedIndex(self(thisValue)),
      (thisValue, args) {
        state.selectIndex(self(thisValue), vm.toInteger(arg(args, 0)));
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'value',
      (thisValue, _) {
        final chosen = state.selectedOptions(self(thisValue));
        if (chosen.isEmpty) return '';
        return state.optionValue(chosen.first);
      },
      (thisValue, args) {
        final select = self(thisValue);
        final wanted = text(arg(args, 0));
        var found = false;
        for (final option in state.options(select)) {
          final matches = !found && state.optionValue(option) == wanted;
          if (matches) found = true;
          state.setSelected(option, matches);
        }
        state.noteSelection(select);
        ctx.changed();
        return undefined;
      },
    );
    vm.accessor(proto, 'selectedOptions', (thisValue, _) {
      final select = self(thisValue);
      return ctx.htmlCollection(() => state.selectedOptions(select));
    });
    vm.method(proto, 'item', (thisValue, args) {
      final all = state.options(self(thisValue));
      final index = vm.toInteger(arg(args, 0));
      if (index < 0 || index >= all.length) return null;
      return ctx.wrap(all[index]);
    }, arity: 1);
    vm.method(proto, 'namedItem', (thisValue, args) {
      final name = text(arg(args, 0));
      for (final option in state.options(self(thisValue))) {
        final named =
            arena.attribute(option, Atoms.idAttr) == name ||
            arena.attribute(option, state.nameAtom) == name;
        if (named) return ctx.wrap(option);
      }
      return null;
    }, arity: 1);
    vm.method(proto, 'add', (thisValue, args) {
      _add(self(thisValue), arg(args, 0), arg(args, 1));
      return undefined;
    }, arity: 1);
    final childRemove = ctx.elementProto.lookup('remove');
    vm.method(proto, 'remove', (thisValue, args) {
      // Without an index, `remove()` is the one every element has.
      if (args.isEmpty) {
        if (childRemove is JsFunction) {
          vm.callFunction(childRemove, thisValue, const []);
        }
        return undefined;
      }
      _removeAt(self(thisValue), vm.toInteger(args[0]));
      return undefined;
    });
    reflectInteger(proto, 'size', 'size', fallback: 0, minimum: 0);
  }

  void _option(JsObject proto) {
    vm.accessor(
      proto,
      'text',
      (thisValue, _) => state.optionText(self(thisValue)),
      (thisValue, args) {
        ctx.setText(self(thisValue), text(arg(args, 0)));
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'value',
      (thisValue, _) => state.optionValue(self(thisValue)),
      (thisValue, args) {
        arena.setAttribute(
          self(thisValue),
          Atoms.valueAttr,
          text(arg(args, 0)),
        );
        ctx.changed();
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'label',
      (thisValue, _) {
        final option = self(thisValue);
        return arena.attribute(option, state.labelAtom) ??
            state.optionText(option);
      },
      (thisValue, args) {
        arena.setAttribute(
          self(thisValue),
          state.labelAtom,
          text(arg(args, 0)),
        );
        ctx.changed();
        return undefined;
      },
    );
    vm.accessor(proto, 'index', (thisValue, _) {
      final option = self(thisValue);
      final select = state.selectOf(option);
      if (select == DocumentArena.noNode) return 0;
      return state.options(select).indexOf(option);
    });
    vm.accessor(
      proto,
      'selected',
      (thisValue, _) {
        final option = self(thisValue);
        final select = state.selectOf(option);
        if (select == DocumentArena.noNode) return state.isSelected(option);
        return state.selectedOptions(select).contains(option);
      },
      (thisValue, args) {
        state.selectOption(self(thisValue), vm.toBoolean(arg(args, 0)));
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'defaultSelected',
      (thisValue, _) {
        final option = self(thisValue);
        return state.defaultSelected[option] ?? state.isSelected(option);
      },
      (thisValue, args) {
        final option = self(thisValue);
        final wanted = vm.toBoolean(arg(args, 0));
        if (state.defaultSelected.containsKey(option)) {
          state.defaultSelected[option] = wanted;
          return undefined;
        }
        state.selectOption(option, wanted);
        state.defaultSelected.remove(option);
        return undefined;
      },
    );
    reflectBoolean(proto, 'disabled', 'disabled');
    vm.accessor(proto, 'form', (thisValue, _) {
      final select = state.selectOf(self(thisValue));
      if (select == DocumentArena.noNode) return null;
      return ctx.wrap(state.formOwner(select));
    });
  }

  /// `select.add(element, before)`: [before] is an option or an index, and
  /// the element lands at the end when it is missing or not found.
  void _add(int select, Object? element, Object? before) {
    final node = ctx.unwrap(element);
    final tag = switch (node == DocumentArena.noNode) {
      true => -1,
      false => arena.tagAtom[node],
    };
    if (tag != Atoms.option && tag != state.optgroupAtom) {
      vm.throwError(
        'TypeError',
        "Failed to execute 'add' on 'HTMLSelectElement': The provided value "
            "is not of type '(HTMLOptGroupElement or HTMLOptionElement)'.",
      );
    }
    if (arena.isInside(select, node) || select == node) {
      vm.throwDomError(
        'HierarchyRequestError',
        "Failed to execute 'add' on 'HTMLSelectElement': The new child "
            'element contains the parent.',
      );
    }
    final reference = switch (before) {
      final num index => switch (state.options(select)) {
        final all when index >= 0 && index < all.length => all[index.toInt()],
        _ => DocumentArena.noNode,
      },
      _ => ctx.unwrap(before),
    };
    if (reference != DocumentArena.noNode &&
        !arena.isInside(reference, select)) {
      vm.throwDomError(
        'NotFoundError',
        "Failed to execute 'add' on 'HTMLSelectElement': The node before "
            'which the new node is to be inserted is not a child of this node.',
      );
    }
    final parent = switch (reference == DocumentArena.noNode) {
      true => select,
      false => arena.parentIdx[reference],
    };
    ctx.insertChild(parent, node, reference);
    state.emptiedSelects.remove(select);
  }

  void _removeAt(int select, int index) {
    final all = state.options(select);
    if (index < 0 || index >= all.length) return;
    ctx.removeNode(all[index]);
  }

  /// `options.length = n`: drops options from the end or adds empty ones.
  void _setLength(int select, int length) {
    if (length > 100000) return;
    var all = state.options(select);
    while (all.length > length) {
      ctx.removeNode(all.last);
      all = state.options(select);
    }
    for (var count = all.length; count < length; count++) {
      ctx.insertChild(
        select,
        ctx.createDetachedElement(Atoms.option),
        DocumentArena.noNode,
      );
    }
  }

  /// `options[index] = option`, or `= null` to remove that option.
  void _setIndex(int select, int index, Object? value) {
    final all = state.options(select);
    if (value == null) {
      _removeAt(select, index);
      return;
    }
    final node = ctx.unwrap(value);
    if (node == DocumentArena.noNode || arena.tagAtom[node] != Atoms.option) {
      vm.throwError(
        'TypeError',
        "Failed to set an indexed property on 'HTMLOptionsCollection': "
            "parameter 2 is not of type 'HTMLOptionElement'.",
      );
    }
    if (index < all.length) {
      final old = all[index];
      final parent = arena.parentIdx[old];
      ctx.insertChild(parent, node, old);
      ctx.removeNode(old);
      return;
    }
    _setLength(select, index);
    ctx.insertChild(select, node, DocumentArena.noNode);
  }
}
