import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/custom_form_callbacks.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// One `customElements.define` call.
final class _Definition {
  _Definition({
    required this.name,
    required this.tag,
    required this.constructor,
    required this.observed,
    this.connected,
    this.disconnected,
    this.attributeChanged,
    this.adopted,
    this.formAssociated = false,
    this.disabledFeatures = const {},
    this.formAssociatedCallback,
    this.formDisabledCallback,
    this.formResetCallback,
    this.formStateRestoreCallback,
  });

  final String name;
  final int tag;
  final JsFunction constructor;
  final Set<String> observed;
  final JsFunction? connected;
  final JsFunction? disconnected;
  final JsFunction? attributeChanged;
  final JsFunction? adopted;

  /// `static formAssociated`, read when the element was defined.
  final bool formAssociated;

  /// `static disabledFeatures`: `internals` and `shadow`.
  final Set<String> disabledFeatures;
  final JsFunction? formAssociatedCallback;
  final JsFunction? formDisabledCallback;
  final JsFunction? formResetCallback;
  final JsFunction? formStateRestoreCallback;
}

enum _Kind {
  upgrade,
  connected,
  disconnected,
  attribute,
  formAssociated,
  formDisabled,
  formReset,
}

final class _Reaction {
  _Reaction(
    this.kind,
    this.node, [
    this.name = '',
    this.oldValue,
    this.value,
    this.extra,
  ]);

  final _Kind kind;
  final int node;
  final String name;
  final String? oldValue;
  final String? value;

  /// The form of a `formAssociatedCallback` or the state of a
  /// `formDisabledCallback`.
  final Object? extra;
}

/// `customElements`: the registry, element upgrades and the lifecycle
/// callbacks. Reactions queue while the tree changes and run once the API
/// call that changed it is done, as the platform does.
final class CustomElementsApi implements ReactionQueue {
  CustomElementsApi(this.ctx, this.exceptions);

  /// Reports what a callback the interpreter ran as a frame threw.
  void Function(Object? error)? reportError;

  final DomContext ctx;
  final DomExceptionApi exceptions;

  Interpreter get vm => ctx.vm;
  DocumentArena get arena => ctx.arena;

  final Map<int, _Definition> _byTag = {};
  final Map<String, _Definition> _byName = {};
  final Map<JsObject, _Definition> _byConstructor = Map.identity();
  final Map<String, List<JsPromise>> _waiting = {};
  final Map<int, _Definition> _custom = {};
  final List<_Reaction> _queue = [];

  /// The next reaction of [_queue] to run.
  var _cursor = 0;

  /// The callbacks an upgrade that just ran left, which run before the
  /// rest of the queue.
  final List<_Reaction> _followUps = [];
  var _followCursor = 0;

  /// The element an upgrade is running the constructor for: the base
  /// `HTMLElement` constructor hands it back instead of making a new one.
  var _upgrading = DocumentArena.noNode;

  /// The upgrades whose constructors the interpreter runs as frames, the
  /// innermost last, with the observed attributes each element had.
  final List<(int, List<(String, String?)>)> _framedUpgrades = [];
  var _draining = false;

  late final CustomFormCallbacks _forms = CustomFormCallbacks(
    arena,
    (node, kind, value) => _queue.add(
      _Reaction(
        switch (kind) {
          FormCallback.associated => _Kind.formAssociated,
          FormCallback.disabled => _Kind.formDisabled,
        },
        node,
        '',
        null,
        null,
        value,
      ),
    ),
  );

  static final RegExp _validName = RegExp(
    r'^[a-z][a-z0-9._·-]*-[a-z0-9._·-]*$',
  );
  static const _reserved = {
    'annotation-xml',
    'color-profile',
    'font-face',
    'font-face-src',
    'font-face-uri',
    'font-face-format',
    'font-face-name',
    'missing-glyph',
  };

  void install() {
    ctx
      ..constructHtmlElement = _construct
      ..createCustom = _create
      ..flushReactions = drain
      ..markParsed = _parsed;
    vm.reactionQueue = this;
    final registry = vm.newObject();
    vm.globalObject.put('customElements', registry);
    final proto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    registry.proto = proto;
    vm.defineConstructor(
      'CustomElementRegistry',
      proto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.method(proto, 'define', (_, args) {
      _define(args);
      return undefined;
    }, arity: 2);
    vm.method(proto, 'get', (_, args) {
      final found = _byName[vm.toStringValue(argAt(args, 0))];
      if (found == null) return undefined;
      return found.constructor;
    }, arity: 1);
    vm.method(proto, 'getName', (_, args) {
      final target = argAt(args, 0);
      if (target is! JsObject) return null;
      return _byConstructor[target]?.name;
    }, arity: 1);
    vm.method(proto, 'whenDefined', (_, args) {
      final name = vm.toStringValue(argAt(args, 0));
      if (!_isValid(name)) {
        final promise = vm.newPromise();
        vm.rejectPromise(
          promise,
          exceptions.make(
            'SyntaxError',
            "Failed to execute 'whenDefined' on 'CustomElementRegistry': "
                '"$name" is not a valid custom element name',
          ),
        );
        return promise;
      }
      final found = _byName[name];
      if (found != null) return vm.promiseResolveValue(found.constructor);
      final promise = vm.newPromise();
      (_waiting[name] ??= []).add(promise);
      return promise;
    }, arity: 1);
    vm.method(proto, 'upgrade', (_, args) {
      final root = ctx.unwrap(argAt(args, 0));
      if (root == DocumentArena.noNode) return undefined;
      _upgradeTree(root);
      drain();
      return undefined;
    }, arity: 1);
  }

  bool _isValid(String name) =>
      _validName.hasMatch(name) && !_reserved.contains(name);

  Never _fail(String name, String message) => throw JsThrow(
    exceptions.make(
      name,
      "Failed to execute 'define' on 'CustomElementRegistry': $message",
    ),
  );

  void _define(List<Object?> args) {
    final name = vm.toStringValue(argAt(args, 0));
    final constructor = argAt(args, 1);
    if (constructor is! JsFunction || !constructor.isConstructor) {
      vm.throwError(
        'TypeError',
        "Failed to execute 'define' on 'CustomElementRegistry': "
            'parameter 2 is not of type \'Function\'.',
      );
    }
    if (!_isValid(name)) {
      _fail('SyntaxError', '"$name" is not a valid custom element name');
    }
    if (_byName.containsKey(name)) {
      _fail(
        'NotSupportedError',
        'the name "$name" has already been used with this registry',
      );
    }
    if (_byConstructor.containsKey(constructor)) {
      _fail(
        'NotSupportedError',
        'this constructor has already been used with this registry',
      );
    }
    final prototype = vm.getProp(constructor, 'prototype');
    if (prototype is! JsObject) {
      vm.throwError(
        'TypeError',
        "Failed to execute 'define' on 'CustomElementRegistry': "
            "The provided constructor's 'prototype' is not an object.",
      );
    }
    JsFunction? callback(String key) {
      final value = vm.getProp(prototype, key);
      if (value is JsFunction) return value;
      return null;
    }

    final disabled = <String>{};
    final disabledList = vm.getProp(constructor, 'disabledFeatures');
    if (disabledList is JsObject) {
      for (final item in vm.listFrom(disabledList)) {
        disabled.add(vm.toStringValue(item));
      }
    }
    final formAssociated = vm.toBoolean(
      vm.getProp(constructor, 'formAssociated'),
    );
    final observed = <String>{};
    final listed = vm.getProp(constructor, 'observedAttributes');
    if (listed is JsObject) {
      for (final item in vm.listFrom(listed)) {
        observed.add(vm.toStringValue(item));
      }
    }
    final definition = _Definition(
      name: name,
      tag: arena.atoms.intern(name),
      constructor: constructor,
      observed: observed,
      connected: callback('connectedCallback'),
      disconnected: callback('disconnectedCallback'),
      attributeChanged: callback('attributeChangedCallback'),
      adopted: callback('adoptedCallback'),
      formAssociated: formAssociated,
      disabledFeatures: disabled,
      formAssociatedCallback: formAssociated
          ? callback('formAssociatedCallback')
          : null,
      formDisabledCallback: formAssociated
          ? callback('formDisabledCallback')
          : null,
      formResetCallback: formAssociated ? callback('formResetCallback') : null,
      formStateRestoreCallback: formAssociated
          ? callback('formStateRestoreCallback')
          : null,
    );
    _byName[name] = definition;
    _byTag[definition.tag] = definition;
    _byConstructor[constructor] = definition;
    // Elements already in the page become instances.
    for (final node in _inDocumentNamed(definition.tag)) {
      _queue.add(_Reaction(_Kind.upgrade, node));
    }
    final waiting = _waiting.remove(name);
    if (waiting != null) {
      for (final promise in waiting) {
        vm.resolvePromise(promise, constructor);
      }
    }
    drain();
  }

  /// The elements of the document's own tree named [tag], in document
  /// order. The tag lane is read straight through and only its matches
  /// climb to the document, so a definition costs one pass over typed data
  /// rather than a walk of the page's tree: developer.mozilla.org defines
  /// its components one after another over a page of thousands of nodes.
  List<int> _inDocumentNamed(int tag) {
    final tags = arena.tagAtom;
    final found = <int>[];
    for (var node = 1; node < arena.length; node++) {
      if (tags[node] == tag && arena.isInside(node, 0)) found.add(node);
    }
    // Nodes script linked in sit out of index order.
    if (found.length > 1 && !arena.isLinear) found.sort(_treeOrder);
    return found;
  }

  /// Orders two nodes of the same tree as a walk of that tree meets them.
  int _treeOrder(int a, int b) {
    final pathA = _ancestry(a);
    final pathB = _ancestry(b);
    var depth = 0;
    while (depth < pathA.length &&
        depth < pathB.length &&
        pathA[depth] == pathB[depth]) {
      depth++;
    }
    if (depth == pathA.length) return -1;
    if (depth == pathB.length) return 1;
    var cursor = arena.nextSiblingIdx[pathA[depth]];
    while (cursor != DocumentArena.noNode) {
      if (cursor == pathB[depth]) return -1;
      cursor = arena.nextSiblingIdx[cursor];
    }
    return 1;
  }

  /// [node] and its ancestors, the top of its tree first.
  List<int> _ancestry(int node) {
    final path = <int>[];
    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      path.add(cursor);
      cursor = arena.parentIdx[cursor];
    }
    return path.reversed.toList();
  }

  // ───────────── construction ─────────────

  /// The `HTMLElement` constructor: `super()` in a custom element class.
  Object? _construct(JsObject target) {
    final definition = _byConstructor[target];
    if (definition == null) {
      vm.throwError('TypeError', 'Illegal constructor');
    }
    var node = _upgrading;
    final upgrading = node != DocumentArena.noNode;
    _upgrading = DocumentArena.noNode;
    if (node == DocumentArena.noNode) {
      node = arena.createElement(definition.tag);
    }
    final wrapper = ctx.wrap(node);
    if (wrapper is JsDomNode) {
      wrapper.proto = vm.prototypeFor(target, ctx.htmlElementProto);
    }
    _custom[node] = definition;
    if (definition.formAssociated && !arena.internals.isFormAssociated(node)) {
      arena.internals.markFormAssociated(node);
      if (!upgrading) _forms.track(node);
    }
    if (arena.definedElements.add(node)) {
      arena.markDirty(node, DirtyFlags.all);
    }
    return wrapper;
  }

  /// `document.createElement` for a defined name runs the constructor.
  Object? _create(int tag) {
    final definition = _byTag[tag];
    if (definition == null) return null;
    return vm.construct(definition.constructor, const []);
  }

  // ───────────── reactions ─────────────

  /// Hears the arena's tree and attribute edits.
  void onArenaMutation(
    int kind,
    int target,
    int related,
    int name,
    String? oldValue,
  ) {
    if (_byTag.isEmpty) return;
    _forms.changed(kind, name);
    switch (kind) {
      case DocumentArena.mutationChildAdded:
        if (ctx.isConnected(related)) _enqueueTree(related, added: true);
      case DocumentArena.mutationChildRemoved:
        if (ctx.isConnected(target)) _enqueueTree(related, added: false);
      case DocumentArena.mutationAttribute:
        final definition = _custom[target];
        if (definition == null) return;
        final attribute = arena.atoms.resolve(name);
        if (!definition.observed.contains(attribute)) return;
        _queue.add(
          _Reaction(
            _Kind.attribute,
            target,
            attribute,
            oldValue,
            arena.attribute(target, name),
          ),
        );
    }
  }

  /// The page's parser added the nodes from [from] up to [to], in document
  /// order: defined elements among them that are in the document upgrade.
  void parsedRange(int from, int to) {
    if (_byTag.isEmpty) return;
    for (var node = from; node < to; node++) {
      if (!arena.isElement(node) || !ctx.isConnected(node)) continue;
      _enqueueNode(node, added: true);
    }
  }

  /// Markup was parsed straight into [root], which may be in the document.
  void _parsed(int root) {
    if (_byTag.isEmpty || !ctx.isConnected(root)) return;
    var child = arena.firstChildIdx[root];
    while (child != DocumentArena.noNode) {
      _enqueueTree(child, added: true);
      child = arena.nextSiblingIdx[child];
    }
  }

  void _enqueueTree(int root, {required bool added}) {
    if (!arena.isElement(root)) return;
    final stack = <int>[root];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      _enqueueNode(node, added: added);
      // Push children in reverse so they pop in document order, with the
      // shadow tree before the light children.
      var child = arena.lastChildIdx[node];
      while (child != DocumentArena.noNode) {
        if (arena.isElement(child)) stack.add(child);
        child = arena.prevSiblingIdx[child];
      }
      final shadowRoot = arena.shadow.rootOf(node);
      if (shadowRoot != DocumentArena.noNode) {
        child = arena.lastChildIdx[shadowRoot];
        while (child != DocumentArena.noNode) {
          if (arena.isElement(child)) stack.add(child);
          child = arena.prevSiblingIdx[child];
        }
      }
    }
  }

  void _enqueueNode(int node, {required bool added}) {
    final definition = _custom[node];
    switch (added) {
      case true:
        switch (definition) {
          case null:
            if (_byTag.containsKey(arena.tagAtom[node])) {
              _queue.add(_Reaction(_Kind.upgrade, node));
            }
          case _:
            _queue.add(_Reaction(_Kind.connected, node));
        }
      case false:
        if (definition != null) {
          _queue.add(_Reaction(_Kind.disconnected, node));
        }
    }
  }

  void _upgradeTree(int root) {
    for (final node in [root, ...ctx.elementsUnder(root)]) {
      if (arena.isElement(node) && _byTag.containsKey(arena.tagAtom[node])) {
        if (!_custom.containsKey(node)) {
          _queue.add(_Reaction(_Kind.upgrade, node));
        }
      }
    }
  }

  /// Runs the queued reactions in order, including ones they add. Inside
  /// a DOM call that script made, the interpreter runs them as frames of
  /// its own once the call returns, which a time slice can stop.
  void drain() {
    if (_draining || !_hasReactions) return;
    _draining = true;
    if (vm.deferReactions()) return;
    try {
      var guard = 0;
      while (guard < 200000) {
        final next = nextReaction();
        if (next == null) break;
        guard++;
        // A callback the parser's nodes start may be sliced; one inside a
        // script's own call runs to its end.
        _guarded(
          () => vm.callThen(
            next.callback,
            next.receiver,
            next.arguments,
            _ignore,
          ),
        );
      }
      _clear();
    } finally {
      _draining = false;
    }
  }

  bool get _hasReactions =>
      _cursor < _queue.length ||
      _followCursor < _followUps.length ||
      _forms.isDirty;

  void _clear() {
    _queue.clear();
    _cursor = 0;
    _followUps.clear();
    _followCursor = 0;
  }

  @override
  Reaction? nextReaction({bool framesUpgrades = false}) {
    while (true) {
      final _Reaction reaction;
      if (_followCursor < _followUps.length) {
        reaction = _followUps[_followCursor++];
      } else {
        _followUps.clear();
        _followCursor = 0;
        if (_cursor >= _queue.length) _forms.sync();
        if (_cursor >= _queue.length) {
          _clear();
          _draining = false;
          return null;
        }
        reaction = _queue[_cursor++];
        // Keep the list short on long runs.
        if (_cursor > 1024) {
          _queue.removeRange(0, _cursor);
          _cursor = 0;
        }
      }
      if (_callbackOf(reaction, framesUpgrades) case final ready?) {
        return ready;
      }
    }
  }

  @override
  void reactionFailed(Object? error) => reportError?.call(error);

  @override
  void reactionsDropped() {
    _draining = false;
    _framedUpgrades.clear();
    _upgrading = DocumentArena.noNode;
  }

  @override
  void upgraded() {
    if (_framedUpgrades.isEmpty) return;
    final (node, seen) = _framedUpgrades.removeLast();
    if (_upgrading == node) _upgrading = DocumentArena.noNode;
    _followUpgrade(node, seen);
  }

  /// The callback [reaction] runs, or `null` when it has none; an upgrade
  /// runs its constructor here and queues its callbacks to follow, or with
  /// [framesUpgrades] hands a constructor written in script over.
  Reaction? _callbackOf(_Reaction reaction, bool framesUpgrades) {
    final node = reaction.node;
    final definition = _custom[node];
    final JsFunction? callback;
    final List<Object?> arguments;
    switch (reaction.kind) {
      case _Kind.upgrade when framesUpgrades:
        return _handUpgrade(node);
      case _Kind.upgrade:
        _upgradeNode(node);
        return null;
      case _Kind.connected:
        callback = definition?.connected;
        arguments = const [];
      case _Kind.disconnected:
        callback = definition?.disconnected;
        arguments = const [];
      case _Kind.attribute:
        callback = definition?.attributeChanged;
        arguments = [reaction.name, reaction.oldValue, reaction.value];
      case _Kind.formAssociated:
        callback = definition?.formAssociatedCallback;
        arguments = [
          switch (reaction.extra) {
            final int form when form != DocumentArena.noNode => ctx.wrap(form),
            _ => null,
          },
        ];
      case _Kind.formDisabled:
        callback = definition?.formDisabledCallback;
        arguments = [reaction.extra == true];
      case _Kind.formReset:
        callback = definition?.formResetCallback;
        arguments = const [];
    }
    if (callback == null) return null;
    return (
      callback: callback,
      receiver: ctx.wrap(node),
      arguments: arguments,
      upgrades: false,
    );
  }

  /// Starts the upgrade of [node] whose constructor the interpreter runs as
  /// a frame, or runs it here when it is not script code; `null` when there
  /// is nothing to hand over.
  Reaction? _handUpgrade(int node) {
    if (_custom.containsKey(node)) return null;
    final definition = _byTag[arena.tagAtom[node]];
    if (definition == null) return null;
    final constructor = definition.constructor;
    if (constructor is! JsClosure) {
      _upgradeNode(node);
      return null;
    }
    _framedUpgrades.add((node, _observedNow(node, definition)));
    _upgrading = node;
    return (
      callback: constructor,
      receiver: null,
      arguments: const [],
      upgrades: true,
    );
  }

  /// The observed attributes [node] has now, reported once its constructor
  /// is done.
  List<(String, String?)> _observedNow(int node, _Definition definition) {
    final seen = <(String, String?)>[];
    var slot = arena.firstAttr[node];
    while (slot != DocumentArena.noNode) {
      final attribute = arena.atoms.resolve(arena.attrName[slot]);
      if (definition.observed.contains(attribute)) {
        seen.add((attribute, arena.attributeAt(slot)));
      }
      slot = arena.attrNext[slot];
    }
    return seen;
  }

  void _upgradeNode(int node) {
    if (_custom.containsKey(node)) return;
    final definition = _byTag[arena.tagAtom[node]];
    if (definition == null) return;
    final seen = _observedNow(node, definition);
    _upgrading = node;
    _guarded(() {
      vm.construct(definition.constructor, const []);
    });
    _upgrading = DocumentArena.noNode;
    _followUpgrade(node, seen);
  }

  /// Queues the callbacks an upgrade of [node] that succeeded is followed
  /// by: its observed attributes, then `connectedCallback`.
  void _followUpgrade(int node, List<(String, String?)> seen) {
    if (!_custom.containsKey(node)) return;
    for (final (attribute, value) in seen) {
      _followUps.add(_Reaction(_Kind.attribute, node, attribute, null, value));
    }
    if (ctx.isConnected(node)) _followUps.add(_Reaction(_Kind.connected, node));
    if (arena.internals.isFormAssociated(node)) _formUpgraded(node);
  }

  /// The callbacks of a form-associated element's upgrade: its form, then
  /// whether it is disabled, after the ones above.
  void _formUpgraded(int node) {
    final before = _queue.length;
    _forms.upgraded(node);
    _followUps.addAll(_queue.sublist(before));
    _queue.length = before;
  }

  /// Queues `formResetCallback` for [node] when it is form-associated.
  void formReset(int node) {
    if (_custom[node] case final definition? when definition.formAssociated) {
      _queue.add(_Reaction(_Kind.formReset, node));
    }
  }

  /// What `attachInternals()` needs to know about [node]: `null` when it is
  /// no autonomous custom element, else whether its definition is
  /// form-associated and whether it turned `internals` off.
  ({bool formAssociated, bool internalsDisabled})? internalsInfo(int node) {
    final definition = _custom[node];
    if (definition == null || definition.tag != arena.tagAtom[node]) {
      return null;
    }
    return (
      formAssociated: definition.formAssociated,
      internalsDisabled: definition.disabledFeatures.contains('internals'),
    );
  }

  void _guarded(void Function() body) {
    final run = ctx.runCallback;
    switch (run) {
      case final runner?:
        runner(body);
      case null:
        body();
    }
  }
}

void _ignore(Object? _) {}
