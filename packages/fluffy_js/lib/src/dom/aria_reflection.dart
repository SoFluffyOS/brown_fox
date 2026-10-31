import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/token_list.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// The ARIA reflection of `Element` and `ElementInternals`: `role`, the
/// `aria*` string properties and the ones that name other elements.
///
/// Both interfaces have the same members and differ only in where the value
/// lives, which the host of [install] says.
final class AriaReflection {
  AriaReflection(this.ctx);

  final DomContext ctx;

  Interpreter get vm => ctx.vm;
  DocumentArena get arena => ctx.arena;

  /// The string properties and the attributes they reflect.
  static const Map<String, String> strings = {
    'role': 'role',
    'ariaAtomic': 'aria-atomic',
    'ariaAutoComplete': 'aria-autocomplete',
    'ariaBrailleLabel': 'aria-braillelabel',
    'ariaBrailleRoleDescription': 'aria-brailleroledescription',
    'ariaBusy': 'aria-busy',
    'ariaChecked': 'aria-checked',
    'ariaColCount': 'aria-colcount',
    'ariaColIndex': 'aria-colindex',
    'ariaColIndexText': 'aria-colindextext',
    'ariaColSpan': 'aria-colspan',
    'ariaCurrent': 'aria-current',
    'ariaDescription': 'aria-description',
    'ariaDisabled': 'aria-disabled',
    'ariaExpanded': 'aria-expanded',
    'ariaHasPopup': 'aria-haspopup',
    'ariaHidden': 'aria-hidden',
    'ariaInvalid': 'aria-invalid',
    'ariaKeyShortcuts': 'aria-keyshortcuts',
    'ariaLabel': 'aria-label',
    'ariaLevel': 'aria-level',
    'ariaLive': 'aria-live',
    'ariaModal': 'aria-modal',
    'ariaMultiLine': 'aria-multiline',
    'ariaMultiSelectable': 'aria-multiselectable',
    'ariaOrientation': 'aria-orientation',
    'ariaPlaceholder': 'aria-placeholder',
    'ariaPosInSet': 'aria-posinset',
    'ariaPressed': 'aria-pressed',
    'ariaReadOnly': 'aria-readonly',
    'ariaRelevant': 'aria-relevant',
    'ariaRequired': 'aria-required',
    'ariaRoleDescription': 'aria-roledescription',
    'ariaRowCount': 'aria-rowcount',
    'ariaRowIndex': 'aria-rowindex',
    'ariaRowIndexText': 'aria-rowindextext',
    'ariaRowSpan': 'aria-rowspan',
    'ariaSelected': 'aria-selected',
    'ariaSetSize': 'aria-setsize',
    'ariaSort': 'aria-sort',
    'ariaValueMax': 'aria-valuemax',
    'ariaValueMin': 'aria-valuemin',
    'ariaValueNow': 'aria-valuenow',
    'ariaValueText': 'aria-valuetext',
  };

  /// The properties that hold one element, and the ones that hold a list.
  static const Map<String, String> single = {
    'ariaActiveDescendantElement': 'aria-activedescendant',
  };
  static const Map<String, String> lists = {
    'ariaActionsElements': 'aria-actions',
    'ariaControlsElements': 'aria-controls',
    'ariaDescribedByElements': 'aria-describedby',
    'ariaDetailsElements': 'aria-details',
    'ariaErrorMessageElements': 'aria-errormessage',
    'ariaFlowToElements': 'aria-flowto',
    'ariaLabelledByElements': 'aria-labelledby',
  };

  /// Defines the members on [proto]. [owner] finds the host a method was
  /// called on, [store] keeps its values.
  void install(JsObject proto, {required AriaStore Function(Object?) store}) {
    for (final MapEntry(key: property, value: attribute) in strings.entries) {
      vm.accessor(
        proto,
        property,
        (thisValue, _) => store(thisValue).read(attribute),
        (thisValue, args) {
          final value = argAt(args, 0);
          final text = switch (value) {
            null || JsUndefined() => null,
            _ => vm.toStringValue(value),
          };
          store(thisValue).write(attribute, text);
          return undefined;
        },
      );
    }
    for (final MapEntry(key: property, value: attribute) in single.entries) {
      vm.accessor(
        proto,
        property,
        (thisValue, _) {
          final found = store(thisValue).elements(attribute);
          return switch (found) {
            [final first, ...] => ctx.wrap(first),
            _ => null,
          };
        },
        (thisValue, args) {
          final value = argAt(args, 0);
          if (value == null || value is JsUndefined) {
            store(thisValue).setElements(attribute, null);
            return undefined;
          }
          final node = ctx.unwrap(value);
          if (node == DocumentArena.noNode || !arena.isElement(node)) {
            vm.throwError(
              'TypeError',
              "Failed to set the '$property' property on 'Element': "
                  "The provided value is not of type 'Element'.",
            );
          }
          store(thisValue).setElements(attribute, [node]);
          return undefined;
        },
      );
    }
    for (final MapEntry(key: property, value: attribute) in lists.entries) {
      vm.accessor(
        proto,
        property,
        (thisValue, _) {
          final host = store(thisValue);
          final cached = host.cachedArray(attribute);
          if (cached != null) return cached;
          final found = host.elements(attribute);
          if (found == null) return null;
          final array = vm.newArray([for (final node in found) ctx.wrap(node)]);
          host.cacheArray(attribute, array);
          return array;
        },
        (thisValue, args) {
          final value = argAt(args, 0);
          if (value == null || value is JsUndefined) {
            store(thisValue).setElements(attribute, null);
            return undefined;
          }
          final nodes = <int>[];
          for (final item in vm.listFrom(value)) {
            final node = ctx.unwrap(item);
            if (node == DocumentArena.noNode || !arena.isElement(node)) {
              vm.throwError(
                'TypeError',
                "Failed to set the '$property' property on 'Element': "
                    'The provided value is not an array of Elements.',
              );
            }
            nodes.add(node);
          }
          store(thisValue).setElements(attribute, nodes);
          return undefined;
        },
      );
    }
  }
}

/// Where the values of one host's ARIA members live.
abstract interface class AriaStore {
  /// The string of [attribute], or `null`.
  String? read(String attribute);

  /// Sets the string of [attribute]; `null` removes it.
  void write(String attribute, String? value);

  /// The elements [attribute] holds: the ones script set while the value is
  /// the empty string it left, else the ones its ids name. `null` for none.
  List<int>? elements(String attribute);

  /// Sets the elements of [attribute]; `null` removes them.
  void setElements(String attribute, List<int>? nodes);

  JsArray? cachedArray(String attribute);

  void cacheArray(String attribute, JsArray array);
}

/// The ARIA members of an element, kept in its attributes.
final class ElementAriaStore implements AriaStore {
  ElementAriaStore(this.ctx, this.node, this.explicit);

  final DomContext ctx;
  final int node;

  /// The elements script set, per attribute, for every element.
  final Map<int, Map<String, ({List<int> nodes, JsArray? array})>> explicit;

  DocumentArena get arena => ctx.arena;

  @override
  String? read(String attribute) =>
      arena.attribute(node, arena.atoms.intern(attribute));

  @override
  void write(String attribute, String? value) {
    final atom = arena.atoms.intern(attribute);
    switch (value) {
      case final String text:
        arena.setAttribute(node, atom, text);
      case null:
        arena.removeAttribute(node, atom);
    }
    ctx.changed();
  }

  @override
  List<int>? elements(String attribute) {
    final text = read(attribute);
    if (text == null) return null;
    if (explicit[node]?[attribute] case final set? when text.isEmpty) {
      return [
        for (final item in set.nodes)
          if (_sameScope(item)) item,
      ];
    }
    return [
      for (final id in splitTokens(text))
        if (_byId(id) case final found when found != DocumentArena.noNode)
          found,
    ];
  }

  @override
  void setElements(String attribute, List<int>? nodes) {
    final atom = arena.atoms.intern(attribute);
    switch (nodes) {
      case final List<int> held:
        (explicit[node] ??= {})[attribute] = (nodes: held, array: null);
        arena.setAttribute(node, atom, '');
      case null:
        explicit[node]?.remove(attribute);
        arena.removeAttribute(node, atom);
    }
    ctx.changed();
  }

  @override
  JsArray? cachedArray(String attribute) {
    final set = explicit[node]?[attribute];
    if (set == null || read(attribute) != '') return null;
    return set.array;
  }

  @override
  void cacheArray(String attribute, JsArray array) {
    final set = explicit[node]?[attribute];
    if (set == null || read(attribute) != '') return;
    explicit[node]?[attribute] = (nodes: set.nodes, array: array);
  }

  int _root(int start) {
    var cursor = start;
    while (arena.parentIdx[cursor] != DocumentArena.noNode) {
      cursor = arena.parentIdx[cursor];
    }
    return cursor;
  }

  bool _sameScope(int other) => _root(other) == _root(node);

  int _byId(String id) {
    final root = _root(node);
    if (root == 0) return arena.elementById(arena.atoms.intern(id));
    final target = arena.atoms.intern(id);
    for (final candidate in ctx.elementsUnder(root)) {
      if (arena.idAtom[candidate] == target) return candidate;
    }
    return DocumentArena.noNode;
  }
}
