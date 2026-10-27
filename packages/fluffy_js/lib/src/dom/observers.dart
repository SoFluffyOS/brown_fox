import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

enum _Kind { mutation, resize, intersection }

final class _Intersect {
  bool? intersecting;
  int thresholdIndex = -1;
}

final class _Size {
  _Size(this.width, this.height);

  double width;
  double height;
}

/// One `MutationObserver`, `ResizeObserver` or `IntersectionObserver`.
final class _Observer extends JsObject {
  _Observer(super.proto, this.kind, this.callback, this.options);

  final _Kind kind;
  final JsFunction callback;
  final JsObject? options;

  /// Observed nodes, each with its per-target state or options.
  final Map<int, Object> targets = {};
  final List<JsObject> records = [];
  var queued = false;

  /// Whether the page was still being parsed when this was made.
  var madeWhileParsing = false;

  /// `IntersectionObserver` settings.
  List<double> thresholds = const [0];
  List<double> margin = const [0, 0, 0, 0];
  var marginIsPercent = const [false, false, false, false];
  int rootNode = DocumentArena.noNode;

  @override
  String get className => switch (kind) {
    _Kind.mutation => 'MutationObserver',
    _Kind.resize => 'ResizeObserver',
    _Kind.intersection => 'IntersectionObserver',
  };
}

final class _MutationOptions {
  _MutationOptions({
    required this.childList,
    required this.attributes,
    required this.subtree,
    required this.oldValue,
    required this.filter,
    this.characterData = false,
    this.characterDataOldValue = false,
  });

  final bool childList;
  final bool attributes;
  final bool subtree;
  final bool oldValue;
  final Set<String>? filter;
  final bool characterData;
  final bool characterDataOldValue;
}

/// The three observer APIs. Resize and intersection observers read the
/// layout when the page ticks; mutation observers hear about changes from
/// the arena and deliver their records as a microtask.
final class ObserverHub {
  ObserverHub(this.ctx, this.clock);

  final DomContext ctx;
  final double Function() clock;
  final List<_Observer> _observers = [];

  /// Runs a callback as a script task, with its budget and error reports.
  void Function(void Function() body)? runTask;

  Interpreter get _vm => ctx.vm;

  var _layoutKey = '';
  var _changes = 0;

  /// Ticks in a row a check waited for the view's frames to bring layout up
  /// to date; past [maxWaitedTicks] it brings it up to date itself.
  var _waited = 0;

  /// About half a second of frames.
  static const maxWaitedTicks = 30;

  /// Whether something still needs the page to tick: a resize or
  /// intersection observer is watching.
  bool get hasWork => _observers.any(
    (observer) =>
        observer.kind != _Kind.mutation && observer.targets.isNotEmpty,
  );

  // ───────────── installing ─────────────

  late final JsObject _recordProto = _entryClass('MutationRecord');
  late final JsObject _resizeEntryProto = _entryClass('ResizeObserverEntry');
  late final JsObject _intersectionEntryProto = _entryClass(
    'IntersectionObserverEntry',
  );

  JsObject _entryClass(String name) {
    final proto = JsObject(_vm.objectProto)..hidesFromEnumeration = true;
    _vm.defineConstructor(
      name,
      proto,
      (_, _) => _vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => _vm.throwError('TypeError', 'Illegal constructor'),
    );
    return proto;
  }

  void install() {
    for (final kind in _Kind.values) {
      _define(kind);
    }
    // Defined up front so the classes exist before any entry is made.
    _recordProto;
    _resizeEntryProto;
    _intersectionEntryProto;
  }

  void _define(_Kind kind) {
    final name = switch (kind) {
      _Kind.mutation => 'MutationObserver',
      _Kind.resize => 'ResizeObserver',
      _Kind.intersection => 'IntersectionObserver',
    };
    final proto = JsObject(_vm.objectProto)..hidesFromEnumeration = true;
    _Observer self(Object? thisValue) {
      if (thisValue is _Observer && thisValue.kind == kind) return thisValue;
      _vm.throwError('TypeError', 'Illegal invocation');
    }

    _vm.method(proto, 'observe', (thisValue, args) {
      final observer = self(thisValue);
      final node = ctx.unwrap(args.isEmpty ? undefined : args.first);
      if (node == DocumentArena.noNode) {
        _vm.throwError('TypeError', "Failed to execute 'observe': not a Node");
      }
      final options = switch (args.length > 1 ? args[1] : undefined) {
        final JsObject object => object,
        _ => null,
      };
      switch (kind) {
        case _Kind.mutation:
          observer.targets[node] = _mutationOptions(options);
        case _Kind.resize:
          observer.targets.putIfAbsent(node, () => _Size(0, 0));
        case _Kind.intersection:
          observer.targets.putIfAbsent(node, _Intersect.new);
      }
      if (!_observers.contains(observer)) _observers.add(observer);
      _layoutKey = '';
      return undefined;
    }, arity: 1);
    _vm.method(proto, 'unobserve', (thisValue, args) {
      final observer = self(thisValue);
      final node = ctx.unwrap(args.isEmpty ? undefined : args.first);
      observer.targets.remove(node);
      return undefined;
    }, arity: 1);
    _vm.method(proto, 'disconnect', (thisValue, _) {
      final observer = self(thisValue);
      observer.targets.clear();
      observer.records.clear();
      _observers.remove(observer);
      return undefined;
    });
    _vm.method(proto, 'takeRecords', (thisValue, _) {
      final observer = self(thisValue);
      final taken = List<Object?>.of(observer.records);
      observer.records.clear();
      return _vm.newArray(taken);
    });
    if (kind == _Kind.intersection) {
      _vm.accessor(proto, 'root', (thisValue, _) {
        final node = self(thisValue).rootNode;
        if (node == DocumentArena.noNode) return null;
        return ctx.wrap(node);
      });
      _vm.accessor(proto, 'rootMargin', (thisValue, _) {
        final observer = self(thisValue);
        return [
          for (var i = 0; i < 4; i++)
            switch (observer.marginIsPercent[i]) {
              true => '${_number(observer.margin[i])}%',
              false => '${_number(observer.margin[i])}px',
            },
        ].join(' ');
      });
      _vm.accessor(
        proto,
        'thresholds',
        (thisValue, _) => _vm.newArray(List.of(self(thisValue).thresholds)),
      );
    }
    _vm.defineConstructor(
      name,
      proto,
      (_, _) => _vm.throwError(
        'TypeError',
        "Failed to construct '$name': use 'new'.",
      ),
      (args, target) {
        final callback = args.isEmpty ? undefined : args.first;
        if (callback is! JsFunction) {
          _vm.throwError(
            'TypeError',
            "Failed to construct '$name': the callback is not a function.",
          );
        }
        final options = switch (args.length > 1 ? args[1] : undefined) {
          final JsObject object => object,
          _ => null,
        };
        final observer = _Observer(
          _vm.prototypeFor(target, proto),
          kind,
          callback,
          options,
        );
        if (kind == _Kind.intersection) _readIntersectionOptions(observer);
        observer.madeWhileParsing = ctx.readyState == 'loading';
        return observer;
      },
      arity: 1,
    );
  }

  String _number(double value) => switch (value == value.roundToDouble()) {
    true => '${value.round()}',
    false => '$value',
  };

  _MutationOptions _mutationOptions(JsObject? options) {
    bool flag(String name) => switch (options) {
      final JsObject object => _vm.toBoolean(_vm.getProp(object, name)),
      null => false,
    };
    Set<String>? filter;
    if (options != null) {
      final list = _vm.getProp(options, 'attributeFilter');
      if (list is JsArray) {
        filter = {for (final item in list.list) _vm.toStringValue(item)};
      }
    }
    final attributes =
        flag('attributes') || flag('attributeOldValue') || filter != null;
    final characterDataOldValue = flag('characterDataOldValue');
    final characterData = flag('characterData') || characterDataOldValue;
    if (!attributes && !characterData && !flag('childList')) {
      _vm.throwError(
        'TypeError',
        "Failed to execute 'observe' on 'MutationObserver': The options object must set at least one of 'attributes', 'characterData', or 'childList' to true.",
      );
    }
    return _MutationOptions(
      childList: flag('childList'),
      attributes: attributes,
      subtree: flag('subtree'),
      oldValue: flag('attributeOldValue'),
      filter: filter,
      characterData: characterData,
      characterDataOldValue: characterDataOldValue,
    );
  }

  double _threshold(Object? value) {
    final number = _vm.toNumber(value).toDouble();
    if (number.isNaN || number < 0 || number > 1) {
      _vm.throwError(
        'RangeError',
        "Failed to construct 'IntersectionObserver': Threshold values must be numbers between 0.0 and 1.0.",
      );
    }
    return number;
  }

  void _readIntersectionOptions(_Observer observer) {
    final options = observer.options;
    if (options == null) return;
    final threshold = _vm.getProp(options, 'threshold');
    switch (threshold) {
      case final JsArray list:
        observer.thresholds = [
          for (final item in list.list) _threshold(item),
        ]..sort();
        if (observer.thresholds.isEmpty) observer.thresholds = const [0];
      case JsUndefined():
        break;
      default:
        observer.thresholds = [_threshold(threshold)];
    }
    final margin = _vm.getProp(options, 'rootMargin');
    if (margin is String) {
      final parts = margin.trim().split(RegExp(r'\s+'));
      final valid = RegExp(r'^[+-]?(\d+\.?\d*|\.\d+)(px|%)$');
      if (parts.length > 4 || !parts.every(valid.hasMatch)) {
        _vm.throwError(
          'SyntaxError',
          "Failed to construct 'IntersectionObserver': rootMargin must be specified in pixels or percent.",
        );
      }
      double value(String part) =>
          double.tryParse(part.replaceAll(RegExp(r'[^0-9.+-]'), '')) ?? 0;
      bool percent(String part) => part.endsWith('%');
      List<double> values;
      List<bool> percents;
      switch (parts.length) {
        case 1:
          values = [for (var i = 0; i < 4; i++) value(parts[0])];
          percents = [for (var i = 0; i < 4; i++) percent(parts[0])];
        case 2:
          values = [
            value(parts[0]),
            value(parts[1]),
            value(parts[0]),
            value(parts[1]),
          ];
          percents = [
            percent(parts[0]),
            percent(parts[1]),
            percent(parts[0]),
            percent(parts[1]),
          ];
        case 3:
          values = [
            value(parts[0]),
            value(parts[1]),
            value(parts[2]),
            value(parts[1]),
          ];
          percents = [
            percent(parts[0]),
            percent(parts[1]),
            percent(parts[2]),
            percent(parts[1]),
          ];
        default:
          values = [
            for (var i = 0; i < 4; i++)
              value(parts[math.min(i, parts.length - 1)]),
          ];
          percents = [
            for (var i = 0; i < 4; i++)
              percent(parts[math.min(i, parts.length - 1)]),
          ];
      }
      observer.margin = values;
      observer.marginIsPercent = percents;
    }
    final root = _vm.getProp(options, 'root');
    if (root is JsObject) observer.rootNode = ctx.unwrap(root);
  }

  // ───────────── layout observers ─────────────

  /// Runs resize and intersection observers when the page's geometry may
  /// have changed since the last check.
  void check() {
    final watching = _observers
        .where(
          (observer) =>
              observer.kind != _Kind.mutation && observer.targets.isNotEmpty,
        )
        .toList();
    if (watching.isEmpty) return;
    final environment = ctx.environment;
    final key =
        '${environment.scrollY}|${environment.viewportWidth}|'
        '${environment.viewportHeight}|${ctx.arena.structureVersion}|'
        '$_changes|${_observers.length}|'
        '${watching.fold<int>(0, (sum, o) => sum + o.targets.length)}';
    if (key == _layoutKey) return;
    // Browsers look at observed boxes after the frame's layout. While the
    // view's frames restyle and lay out the page a slice at a time, the
    // check waits for them rather than forcing all of it now, for a while.
    final waits = environment.layoutOwed && _waited < maxWaitedTicks;
    if (waits) {
      _waited++;
      return;
    }
    _waited = 0;
    _layoutKey = key;
    // Each box read brings layout up to date for that box alone: bringing
    // the whole page up to date held a frame of github.com 20 to 30 ms
    // each time the check could wait no more.
    for (final observer in watching) {
      final entries = <Object?>[];
      switch (observer.kind) {
        case _Kind.resize:
          _checkResize(observer, entries);
        case _Kind.intersection:
          _checkIntersection(observer, entries);
        case _Kind.mutation:
          break;
      }
      if (entries.isNotEmpty) _deliver(observer, entries);
    }
  }

  JsObject _rect(double x, double y, double width, double height) {
    final make = ctx.makeRect;
    if (make != null) return make(x, y, width, height);
    final rect = _vm.newObject();
    rect.put('x', x);
    rect.put('y', y);
    rect.put('width', width);
    rect.put('height', height);
    rect.put('top', y);
    rect.put('left', x);
    rect.put('right', x + width);
    rect.put('bottom', y + height);
    return rect;
  }

  void _checkResize(_Observer observer, List<Object?> entries) {
    for (final entry in observer.targets.entries.toList()) {
      final state = entry.value;
      if (state is! _Size) continue;
      ctx.environment.ensureLayoutFor(entry.key);
      final box = ctx.environment.boundingBox(entry.key);
      final width = box?.width ?? 0;
      final height = box?.height ?? 0;
      if (width == state.width && height == state.height) continue;
      state
        ..width = width
        ..height = height;
      final result = JsObject(_resizeEntryProto);
      result.put('target', ctx.wrap(entry.key));
      result.put('contentRect', _rect(0, 0, width, height));
      JsObject size() {
        final item = _vm.newObject();
        item.put('inlineSize', width);
        item.put('blockSize', height);
        return item;
      }

      result.put('borderBoxSize', _vm.newArray([size()]));
      result.put('contentBoxSize', _vm.newArray([size()]));
      result.put('devicePixelContentBoxSize', _vm.newArray([size()]));
      entries.add(result);
    }
  }

  void _checkIntersection(_Observer observer, List<Object?> entries) {
    final environment = ctx.environment;
    var rootLeft = 0.0;
    var rootTop = environment.scrollY;
    var rootWidth = environment.viewportWidth;
    var rootHeight = environment.viewportHeight;
    if (observer.rootNode != DocumentArena.noNode) {
      environment.ensureLayoutFor(observer.rootNode);
      final rootBox = environment.boundingBox(observer.rootNode);
      if (rootBox != null) {
        rootLeft = rootBox.x;
        rootTop = rootBox.y;
        rootWidth = rootBox.width;
        rootHeight = rootBox.height;
      }
    }
    double grow(int side, double basis) =>
        switch (observer.marginIsPercent[side]) {
          true => observer.margin[side] * basis / 100,
          false => observer.margin[side],
        };
    final top = rootTop - grow(0, rootHeight);
    final right = rootLeft + rootWidth + grow(1, rootWidth);
    final bottom = rootTop + rootHeight + grow(2, rootHeight);
    final left = rootLeft - grow(3, rootWidth);
    // A target that is certain to start below the root's bottom does not
    // intersect it, which an estimate of the page below the view can tell
    // without laying the page out down to it.
    final viewportRoot = observer.rootNode == DocumentArena.noNode;
    for (final entry in observer.targets.entries.toList()) {
      final state = entry.value;
      if (state is! _Intersect) continue;
      final far = switch (viewportRoot) {
        true => environment.boxBelow(entry.key, bottom),
        false => null,
      };
      if (far == null) environment.ensureLayoutFor(entry.key);
      final box = far ?? environment.boundingBox(entry.key);
      final x = box?.x ?? 0;
      final y = box?.y ?? 0;
      final width = box?.width ?? 0;
      final height = box?.height ?? 0;
      final overlapLeft = math.max(left, x);
      final overlapTop = math.max(top, y);
      final overlapRight = math.min(right, x + width);
      final overlapBottom = math.min(bottom, y + height);
      final overlapWidth = overlapRight - overlapLeft;
      final overlapHeight = overlapBottom - overlapTop;
      final touches = far == null && overlapWidth >= 0 && overlapHeight >= 0;
      final area = width * height;
      final ratio = switch ((touches, area > 0)) {
        (true, true) => (overlapWidth * overlapHeight / area).clamp(0.0, 1.0),
        (true, false) => 1.0,
        _ => 0.0,
      };
      final intersecting = touches && (area == 0 || ratio > 0);
      var index = 0;
      for (final threshold in observer.thresholds) {
        if (ratio >= threshold && (intersecting || threshold > 0)) index++;
      }
      if (!intersecting) index = 0;
      if (state.intersecting == intersecting && state.thresholdIndex == index) {
        continue;
      }
      state
        ..intersecting = intersecting
        ..thresholdIndex = index;
      final scroll = environment.scrollY;
      final result = JsObject(_intersectionEntryProto);
      result.put('time', clock());
      result.put('target', ctx.wrap(entry.key));
      result.put('isIntersecting', intersecting);
      result.put('intersectionRatio', ratio);
      result.put('boundingClientRect', _rect(x, y - scroll, width, height));
      result.put(
        'intersectionRect',
        switch (touches) {
          true => _rect(
            overlapLeft,
            overlapTop - scroll,
            math.max(0, overlapWidth),
            math.max(0, overlapHeight),
          ),
          false => _rect(0, 0, 0, 0),
        },
      );
      result.put(
        'rootBounds',
        _rect(left, top - scroll, right - left, bottom - top),
      );
      entries.add(result);
    }
  }

  void _deliver(_Observer observer, List<Object?> entries) {
    final task = runTask;
    void call() => _vm.callThen(
      observer.callback,
      observer,
      [_vm.newArray(entries), observer],
      _ignore,
    );

    switch (task) {
      case final run?:
        run(call);
      case null:
        call();
    }
  }

  // ───────────── mutations ─────────────

  /// Hears the arena's changes and queues records for matching observers.
  /// Kind of the records [characterDataChanged] makes, besides the arena's.
  static const int _characterData = -1;

  /// The parent whose children [batchChildren] is replacing; its own
  /// child records are folded into one.
  var _batchParent = DocumentArena.noNode;

  /// Runs [body], which replaces the children of [parent], and records it
  /// as the one change browsers report for `innerHTML` and `textContent`.
  void batchChildren(int parent, void Function() body) {
    final arena = ctx.arena;
    final watched =
        _observers.isNotEmpty && _batchParent == DocumentArena.noNode;
    if (!watched) {
      body();
      return;
    }
    List<int> children() {
      final list = <int>[];
      var child = arena.firstChildIdx[parent];
      while (child != DocumentArena.noNode) {
        list.add(child);
        child = arena.nextSiblingIdx[child];
      }
      return list;
    }

    final removed = children();
    _batchParent = parent;
    try {
      body();
    } finally {
      _batchParent = DocumentArena.noNode;
    }
    final added = children();
    if (removed.isEmpty && added.isEmpty) return;
    _offer(parent, (options) {
      if (!options.childList) return null;
      return JsObject(_recordProto)
        ..put('type', 'childList')
        ..put('target', ctx.wrap(parent))
        ..put('addedNodes', _vm.newArray([for (final n in added) ctx.wrap(n)]))
        ..put(
          'removedNodes',
          _vm.newArray([for (final n in removed) ctx.wrap(n)]),
        )
        ..put('previousSibling', null)
        ..put('nextSibling', null)
        ..put('attributeName', null)
        ..put('attributeNamespace', null)
        ..put('oldValue', null);
    });
  }

  /// A text or comment node's data changed from [oldValue].
  void characterDataChanged(int node, String oldValue) {
    _changes++;
    if (_observers.isEmpty) return;
    onArenaMutation(_characterData, node, DocumentArena.noNode, 0, oldValue);
  }

  /// Hands the record [make] builds for each observer of [target] to it.
  void _offer(int target, JsObject? Function(_MutationOptions) make) {
    for (final observer in _observers) {
      if (observer.kind != _Kind.mutation) continue;
      for (final entry in observer.targets.entries) {
        final options = entry.value;
        if (options is! _MutationOptions) continue;
        final direct = entry.key == target;
        if (!direct && !(options.subtree && _within(target, entry.key))) {
          continue;
        }
        final record = make(options);
        if (record == null) continue;
        observer.records.add(record);
        _queue(observer);
        break;
      }
    }
  }

  void onArenaMutation(
    int kind,
    int target,
    int related,
    int name,
    String? oldValue,
  ) {
    _changes++;
    if (_observers.isEmpty) return;
    final batched =
        target == _batchParent && kind != DocumentArena.mutationAttribute;
    if (batched) return;
    for (final observer in _observers) {
      if (observer.kind != _Kind.mutation) continue;
      for (final entry in observer.targets.entries) {
        final options = entry.value;
        if (options is! _MutationOptions) continue;
        final direct = entry.key == target;
        if (!direct && !(options.subtree && _within(target, entry.key))) {
          continue;
        }
        final record = _recordFor(
          kind,
          target,
          related,
          name,
          oldValue,
          options,
        );
        if (record == null) continue;
        observer.records.add(record);
        _queue(observer);
        break;
      }
    }
  }

  /// A script that runs while the page loads watches the rest of the page
  /// arrive, and browsers tell its mutation observers about every node the
  /// parser adds afterwards. The tree is already built here, so each such
  /// observer hears once about the children of what it watches.
  void deliverParsedContent() {
    for (final observer in List.of(_observers)) {
      if (observer.kind != _Kind.mutation || !observer.madeWhileParsing) {
        continue;
      }
      for (final entry in observer.targets.entries) {
        final options = entry.value;
        if (options is! _MutationOptions || !options.childList) continue;
        final arena = ctx.arena;
        final added = <Object?>[];
        var child = arena.firstChildIdx[entry.key];
        while (child != DocumentArena.noNode) {
          if (arena.isElement(child)) added.add(ctx.wrap(child));
          child = arena.nextSiblingIdx[child];
        }
        if (added.isEmpty) continue;
        final record = JsObject(_recordProto)
          ..put('type', 'childList')
          ..put('target', ctx.wrap(entry.key))
          ..put('addedNodes', _vm.newArray(added))
          ..put('removedNodes', _vm.newArray())
          ..put('previousSibling', null)
          ..put('nextSibling', null)
          ..put('attributeName', null)
          ..put('oldValue', null);
        observer.records.add(record);
        _queue(observer);
      }
    }
  }

  bool _within(int node, int ancestor) {
    var cursor = ctx.arena.parentIdx[node];
    while (cursor != DocumentArena.noNode) {
      if (cursor == ancestor) return true;
      cursor = ctx.arena.parentIdx[cursor];
    }
    return false;
  }

  JsObject? _recordFor(
    int kind,
    int target,
    int related,
    int name,
    String? oldValue,
    _MutationOptions options,
  ) {
    final record = JsObject(_recordProto);
    record.put('target', ctx.wrap(target));
    switch (kind) {
      case _characterData:
        if (!options.characterData) return null;
        record
          ..put('type', 'characterData')
          ..put('attributeName', null)
          ..put('attributeNamespace', null)
          ..put('oldValue', switch (options.characterDataOldValue) {
            true => oldValue,
            false => null,
          })
          ..put('addedNodes', _vm.newArray())
          ..put('removedNodes', _vm.newArray())
          ..put('previousSibling', null)
          ..put('nextSibling', null);
      case DocumentArena.mutationAttribute:
        if (!options.attributes) return null;
        final attribute = ctx.arena.atoms.resolve(name);
        final filter = options.filter;
        if (filter != null && !filter.contains(attribute)) return null;
        record.put('type', 'attributes');
        record.put('attributeName', attribute);
        record.put('attributeNamespace', null);
        record.put(
          'oldValue',
          switch (options.oldValue) {
            true => oldValue,
            false => null,
          },
        );
        record.put('addedNodes', _vm.newArray());
        record.put('removedNodes', _vm.newArray());
      default:
        if (!options.childList) return null;
        record.put('type', 'childList');
        final nodes = _vm.newArray([ctx.wrap(related)]);
        final empty = _vm.newArray();
        final added = kind == DocumentArena.mutationChildAdded;
        record.put('addedNodes', switch (added) {
          true => nodes,
          false => empty,
        });
        record.put('removedNodes', switch (added) {
          true => empty,
          false => nodes,
        });
        // A removed node has lost its siblings by now; the node API noted
        // them just before.
        final siblings = switch ((added, ctx.removing)) {
          (false, (node: final node, previous: final p, next: final n))
              when node == related =>
            (previous: p, next: n),
          _ => (
            previous: ctx.arena.prevSiblingIdx[related],
            next: ctx.arena.nextSiblingIdx[related],
          ),
        };
        record.put('previousSibling', ctx.wrap(siblings.previous));
        record.put('nextSibling', ctx.wrap(siblings.next));
        record.put('attributeName', null);
        record.put('oldValue', null);
    }
    return record;
  }

  void _queue(_Observer observer) {
    if (observer.queued) return;
    observer.queued = true;
    _vm.microtasks.add(() {
      observer.queued = false;
      if (observer.records.isEmpty) return;
      final records = List<Object?>.of(observer.records);
      observer.records.clear();
      _deliver(observer, records);
    });
  }
}

void _ignore(Object? _) {}
