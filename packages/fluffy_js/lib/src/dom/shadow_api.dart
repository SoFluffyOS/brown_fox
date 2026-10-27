import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// Shadow DOM for scripts: `attachShadow`, `ShadowRoot`, slots, event
/// retargeting and `slotchange`. The tree itself, slot assignment and the
/// flat tree live in the arena's [ShadowTree].
final class ShadowApi {
  ShadowApi(this.ctx, this.exceptions, this.events);

  final DomContext ctx;
  final DomExceptionApi exceptions;
  final EventApi events;

  Interpreter get vm => ctx.vm;
  DocumentArena get arena => ctx.arena;
  ShadowTree get tree => arena.shadow;

  late final JsObject rootProto;
  final Map<int, String> _slotAssignment = {};

  /// Element names that may host a shadow root besides custom elements.
  static const _hostable = {
    'article',
    'aside',
    'blockquote',
    'body',
    'div',
    'footer',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'header',
    'main',
    'nav',
    'p',
    'section',
    'span',
  };

  static final RegExp _customName = RegExp(
    r'^[a-z][a-z0-9._·-]*-[a-z0-9._·-]*$',
  );

  void install() {
    rootProto = JsObject(ctx.fragmentProto)..hidesFromEnumeration = true;
    ctx.tagProtos[tree.rootTag] = rootProto;
    vm.defineConstructor(
      'ShadowRoot',
      rootProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.fillOnFirstUse([rootProto], _rootMembers);
    _elementMembers();
    _slotMembers();
    _eventMembers();
  }

  int _self(Object? value) {
    final node = ctx.unwrap(value);
    if (node == DocumentArena.noNode) {
      vm.throwError('TypeError', 'Illegal invocation');
    }
    return node;
  }

  // ───────────── ShadowRoot ─────────────

  void _rootMembers() {
    vm.accessor(
      rootProto,
      'mode',
      (thisValue, _) => switch (tree.isClosed(_self(thisValue))) {
        true => 'closed',
        false => 'open',
      },
    );
    vm.accessor(
      rootProto,
      'host',
      (thisValue, _) => ctx.wrap(tree.hostOf(_self(thisValue))),
    );
    vm.accessor(
      rootProto,
      'delegatesFocus',
      (thisValue, _) => tree.delegatesFocus(_self(thisValue)),
    );
    vm.accessor(rootProto, 'slotAssignment', (thisValue, _) {
      return _slotAssignment[_self(thisValue)] ?? 'named';
    });
    vm.accessor(rootProto, 'clonable', (_, _) => false);
    vm.accessor(rootProto, 'serializable', (_, _) => false);
    vm.accessor(rootProto, 'activeElement', (thisValue, _) {
      final focused = ctx.activeElement?.call() ?? DocumentArena.noNode;
      if (focused == DocumentArena.noNode) return null;
      final root = _self(thisValue);
      final visible = tree.retarget(focused, root);
      if (visible == DocumentArena.noNode) return null;
      return ctx.wrap(visible);
    });
    vm.accessor(rootProto, 'fullscreenElement', (_, _) => null);
    vm.accessor(rootProto, 'pointerLockElement', (_, _) => null);
  }

  // ───────────── Element ─────────────

  bool _canHost(int node) {
    final name = arena.atoms.resolve(arena.tagAtom[node]);
    return _hostable.contains(name) || _customName.hasMatch(name);
  }

  Never _notSupported(String message) => throw JsThrow(
    exceptions.make(
      'NotSupportedError',
      "Failed to execute 'attachShadow' on 'Element': $message",
    ),
  );

  void _elementMembers() {
    final element = ctx.elementProto;
    vm.method(element, 'attachShadow', (thisValue, args) {
      final host = _self(thisValue);
      final init = argAt(args, 0);
      if (init is! JsObject) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'attachShadow' on 'Element': "
              "The provided value is not of type 'ShadowRootInit'.",
        );
      }
      final mode = vm.getProp(init, 'mode');
      if (mode != 'open' && mode != 'closed') {
        vm.throwError(
          'TypeError',
          "Failed to execute 'attachShadow' on 'Element': Failed to read "
              "the 'mode' property from 'ShadowRootInit': The provided value "
              "'${vm.toStringValue(mode)}' is not a valid enum value of type "
              'ShadowRootMode.',
        );
      }
      if (!arena.isElement(host) || !_canHost(host)) {
        _notSupported('This element does not support attachShadow');
      }
      if (tree.rootOf(host) != DocumentArena.noNode) {
        _notSupported(
          'Shadow root cannot be created on a host which already hosts a '
          'shadow tree.',
        );
      }
      final root = tree.attach(
        host,
        closed: mode == 'closed',
        delegatesFocus: vm.toBoolean(vm.getProp(init, 'delegatesFocus')),
      );
      _slotAssignment[root] = switch (vm.getProp(init, 'slotAssignment')) {
        'manual' => 'manual',
        _ => 'named',
      };
      ctx.changed();
      return ctx.wrap(root);
    }, arity: 1);
    vm.accessor(element, 'shadowRoot', (thisValue, _) {
      final root = tree.rootOf(_self(thisValue));
      if (root == DocumentArena.noNode || tree.isClosed(root)) return null;
      return ctx.wrap(root);
    });
    Object? assignedSlot(Object? thisValue) {
      final node = _self(thisValue);
      final slot = tree.slotOf(node);
      if (slot == DocumentArena.noNode) return null;
      final root = tree.scopeOf(slot);
      if (tree.isClosed(root)) return null;
      return ctx.wrap(slot);
    }

    vm.accessor(element, 'assignedSlot', (thisValue, _) {
      return assignedSlot(thisValue);
    });
    vm.accessor(ctx.textProto, 'assignedSlot', (thisValue, _) {
      return assignedSlot(thisValue);
    });
  }

  // ───────────── HTMLSlotElement ─────────────

  /// What a slot shows: its assigned nodes, or with [flatten] the nodes its
  /// own nested slots resolve to, and the fallback content of empty slots.
  List<int> _assigned(int slot, {required bool flatten}) {
    final direct = tree.assignedTo(slot);
    final out = <int>[];
    void add(int node) {
      if (flatten && arena.tagAtom[node] == tree.slotAtom) {
        out.addAll(_assigned(node, flatten: true));
        return;
      }
      out.add(node);
    }

    if (direct != null) {
      direct.forEach(add);
      return out;
    }
    if (!flatten) return out;
    var child = arena.firstChildIdx[slot];
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child) || arena.tagAtom[child] == Atoms.text) {
        add(child);
      }
      child = arena.nextSiblingIdx[child];
    }
    return out;
  }

  void _slotMembers() {
    final proto = ctx.tagProtos[tree.slotAtom];
    if (proto == null) return;
    bool flatten(List<Object?> args) {
      final options = argAt(args, 0);
      if (options is! JsObject) return false;
      return vm.toBoolean(vm.getProp(options, 'flatten'));
    }

    vm.method(proto, 'assignedNodes', (thisValue, args) {
      final nodes = _assigned(_self(thisValue), flatten: flatten(args));
      return ctx.arrayOfNodes(nodes);
    });
    vm.method(proto, 'assignedElements', (thisValue, args) {
      final nodes = _assigned(_self(thisValue), flatten: flatten(args));
      return ctx.arrayOfNodes(nodes.where(arena.isElement).toList());
    });
    vm.method(proto, 'assign', (_, _) => undefined);
    vm.accessor(
      proto,
      'name',
      (thisValue, _) => arena.attribute(_self(thisValue), tree.nameAtom) ?? '',
      (thisValue, args) {
        arena.setAttribute(
          _self(thisValue),
          tree.nameAtom,
          vm.toStringValue(argAt(args, 0)),
        );
        return undefined;
      },
    );
  }

  // ───────────── events ─────────────

  /// What a listener on [current] sees as the target of an event that began
  /// at [origin]: a host stands in for everything inside its shadow tree,
  /// unless the listener is inside that tree too.
  int retarget(int origin, int current) {
    // An event at the window began at no node.
    if (origin == DocumentArena.noNode) return origin;
    var target = origin;
    while (true) {
      final root = tree.scopeOf(target);
      if (!tree.isRoot(root)) return target;
      if (current != DocumentArena.noNode &&
          (current == root || tree.scopeOf(current) == root)) {
        return target;
      }
      target = tree.hostOf(root);
    }
  }

  void _eventMembers() {
    vm.method(events.eventProto, 'composedPath', (thisValue, _) {
      final event = thisValue;
      if (event is! JsEvent) vm.throwError('TypeError', 'Illegal invocation');
      if (!event.dispatching || event.origin == DocumentArena.noNode) {
        return vm.newArray();
      }
      final path = <Object?>[];
      final current = event.currentTarget;
      final targetRoot = tree.scopeOf(event.origin);
      var cursor = event.origin;
      while (cursor != DocumentArena.noNode) {
        final root = tree.scopeOf(cursor);
        final hidden =
            tree.isRoot(root) &&
            tree.isClosed(root) &&
            current != root &&
            (current == DocumentArena.noNode || tree.scopeOf(current) != root);
        if (!hidden) path.add(ctx.wrap(cursor));
        cursor = arena.eventParent(
          cursor,
          composed: event.composed,
          targetRoot: targetRoot,
        );
      }
      if (event.composed || !tree.isRoot(targetRoot)) {
        path.add(vm.globalObject);
      }
      return vm.newArray(path);
    });
  }

  // ───────────── slotchange ─────────────

  var _seenVersion = -1;
  Map<int, List<int>> _lastAssigned = {};
  var _flushQueued = false;

  /// After a change to the tree, looks for slots whose assigned nodes
  /// changed once, in a microtask, where `slotchange` is signalled: looking
  /// after every change walked every shadow tree for each node a script
  /// appended, 50 ms for a fragment github.com puts in.
  void flushSoon() {
    if (_flushQueued || tree.isEmpty) return;
    if (_seenVersion == arena.structureVersion) return;
    _flushQueued = true;
    vm.microtasks.add(() {
      _flushQueued = false;
      flush();
    });
  }

  /// Fires `slotchange` at every slot whose assigned nodes changed since the
  /// last call.
  void flush() {
    if (tree.isEmpty || _seenVersion == arena.structureVersion) return;
    _seenVersion = arena.structureVersion;
    final next = <int, List<int>>{};
    final changed = <int>[];
    void visit(int node) {
      var child = arena.firstChildIdx[node];
      while (child != DocumentArena.noNode) {
        if (arena.tagAtom[child] == tree.slotAtom) {
          final now = List<int>.of(tree.assignedTo(child) ?? const <int>[]);
          next[child] = now;
          final before = _lastAssigned[child] ?? const <int>[];
          if (!_same(before, now)) changed.add(child);
        }
        visit(child);
        child = arena.nextSiblingIdx[child];
      }
    }

    for (final entry in tree.roots.toList()) {
      visit(entry.value);
    }
    _lastAssigned = next;
    for (final slot in changed) {
      vm.microtasks.add(() {
        final event =
            events.stamp(
                JsEvent(events.eventProto, 'slotchange', bubbles: true),
              )
              ..target = slot
              ..origin = slot;
        events.dispatchSynthetic?.call(event, slot);
      });
    }
  }

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var index = 0; index < a.length; index++) {
      if (a[index] != b[index]) return false;
    }
    return true;
  }
}
