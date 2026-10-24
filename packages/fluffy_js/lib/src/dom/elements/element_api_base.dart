import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/elements/form_state.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// What the element interface APIs share: the form state, the prototype of
/// each element kind and the reflected-attribute helpers.
abstract base class ElementApiBase {
  ElementApiBase(this.ctx, this.state);

  final DomContext ctx;
  final FormState state;

  Interpreter get vm => ctx.vm;
  DocumentArena get arena => ctx.arena;

  int atom(String name) => arena.atoms.intern(name);

  /// The prototype of the elements named [tag], or `null`.
  JsObject? protoOf(String tag) => ctx.tagProtos[atom(tag)];

  int self(Object? thisValue) {
    final node = ctx.unwrap(thisValue);
    if (node == DocumentArena.noNode) {
      vm.throwError('TypeError', 'Illegal invocation');
    }
    return node;
  }

  String text(Object? value) => vm.toStringValue(value);

  /// The argument at [index], `undefined` when absent.
  Object? arg(List<Object?> args, int index) => argAt(args, index);

  /// A string property reflecting [attribute].
  void reflectString(JsObject proto, String property, String attribute) {
    final name = atom(attribute);
    vm.accessor(
      proto,
      property,
      (thisValue, _) {
        return arena.attribute(self(thisValue), name) ?? '';
      },
      (thisValue, args) {
        arena.setAttribute(self(thisValue), name, text(arg(args, 0)));
        ctx.changed();
        return undefined;
      },
    );
  }

  /// A boolean property reflecting the presence of [attribute].
  void reflectBoolean(JsObject proto, String property, String attribute) {
    final name = atom(attribute);
    vm.accessor(
      proto,
      property,
      (thisValue, _) {
        return arena.hasAttribute(self(thisValue), name);
      },
      (thisValue, args) {
        final node = self(thisValue);
        final present = arena.hasAttribute(node, name);
        final wanted = vm.toBoolean(arg(args, 0));
        if (wanted && !present) arena.setAttribute(node, name, '');
        if (!wanted && present) arena.removeAttribute(node, name);
        ctx.changed();
        return undefined;
      },
    );
  }

  /// An integer property reflecting [attribute]; [fallback] when it is
  /// missing, not a number or below [minimum].
  void reflectInteger(
    JsObject proto,
    String property,
    String attribute, {
    required int fallback,
    int minimum = -2147483648,
  }) {
    final name = atom(attribute);
    vm.accessor(
      proto,
      property,
      (thisValue, _) {
        final raw = arena.attribute(self(thisValue), name);
        final parsed = int.tryParse((raw ?? '').trim());
        if (parsed == null || parsed < minimum) return fallback;
        return parsed;
      },
      (thisValue, args) {
        final value = vm.toInteger(arg(args, 0));
        if (value < minimum) {
          vm.throwDomError(
            'IndexSizeError',
            "Failed to set the '$property' property: The value provided "
                '($value) is negative.',
          );
        }
        arena.setAttribute(self(thisValue), name, '$value');
        ctx.changed();
        return undefined;
      },
    );
  }

  /// A keyword property reflecting [attribute]: one of [keywords] (compared
  /// without case), [missing] when the attribute is absent and [invalid]
  /// when it holds anything else.
  void reflectKeyword(
    JsObject proto,
    String property,
    String attribute,
    Set<String> keywords, {
    required String missing,
    String? invalid,
  }) {
    final name = atom(attribute);
    vm.accessor(
      proto,
      property,
      (thisValue, _) {
        final raw = arena.attribute(self(thisValue), name);
        if (raw == null) return missing;
        final lower = raw.toLowerCase();
        if (keywords.contains(lower)) return lower;
        return invalid ?? missing;
      },
      (thisValue, args) {
        arena.setAttribute(self(thisValue), name, text(arg(args, 0)));
        ctx.changed();
        return undefined;
      },
    );
  }

  /// An `IndexSizeError` for an index out of range.
  Never indexError(String method, String type, int index, int length) =>
      vm.throwDomError(
        'IndexSizeError',
        "Failed to execute '$method' on '$type': The index provided "
            '($index) is outside the range [-1, $length].',
      );
}
