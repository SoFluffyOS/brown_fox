import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// One entry of the performance timeline.
final class JsPerformanceEntry extends JsObject {
  JsPerformanceEntry(
    super.proto, {
    required this.name,
    required this.entryType,
    required this.startTime,
    this.duration = 0,
    this.detail,
  });

  final String name;
  final String entryType;
  final double startTime;
  final double duration;
  final Object? detail;

  @override
  String get className => 'PerformanceEntry';
}

/// What `performance.getEntries()` style calls on an observer hand back.
final class _EntryList extends JsObject {
  _EntryList(super.proto, this.entries);

  final List<JsPerformanceEntry> entries;

  @override
  String get className => 'PerformanceObserverEntryList';
}

final class _Observer extends JsObject {
  _Observer(super.proto, this.callback);

  final JsFunction callback;
  final Set<String> types = {};
  final List<JsPerformanceEntry> queue = [];
  var scheduled = false;

  @override
  String get className => 'PerformanceObserver';
}

final class _Performance extends JsEventTarget {
  _Performance(super.proto);

  @override
  String get className => 'Performance';
}

/// `performance`: the user timing buffer, a navigation entry, legacy
/// `timing` numbers and `PerformanceObserver`.
final class PerformanceApi {
  PerformanceApi(
    this.ctx,
    this.targets,
    this.exceptions, {
    required this.clock,
  });

  final DomContext ctx;
  final EventTargets targets;
  final DomExceptionApi exceptions;
  final double Function() clock;

  /// Entry types the engine can produce.
  static const supportedEntryTypes = [
    'mark',
    'measure',
    'navigation',
    'paint',
    'resource',
  ];

  /// Names `measure` accepts as the start or end, valued from the origin.
  static const _timingNames = {
    'navigationStart',
    'unloadEventStart',
    'unloadEventEnd',
    'redirectStart',
    'redirectEnd',
    'fetchStart',
    'domainLookupStart',
    'domainLookupEnd',
    'connectStart',
    'connectEnd',
    'secureConnectionStart',
    'requestStart',
    'responseStart',
    'responseEnd',
    'domLoading',
    'domInteractive',
    'domContentLoadedEventStart',
    'domContentLoadedEventEnd',
    'domComplete',
    'loadEventStart',
    'loadEventEnd',
  };

  final List<JsPerformanceEntry> _buffer = [];
  final List<_Observer> _observers = [];
  var _timeOrigin = 0.0;

  late final JsObject _performanceProto = JsObject(targets.proto)
    ..hidesFromEnumeration = true;
  late final JsObject _entryProto = JsObject(vm.objectProto)
    ..hidesFromEnumeration = true;
  late final JsObject _markProto = JsObject(_entryProto)
    ..hidesFromEnumeration = true;
  late final JsObject _measureProto = JsObject(_entryProto)
    ..hidesFromEnumeration = true;
  late final JsObject _resourceProto = JsObject(_entryProto)
    ..hidesFromEnumeration = true;
  late final JsObject _navigationProto = JsObject(_resourceProto)
    ..hidesFromEnumeration = true;
  late final JsObject _paintProto = JsObject(_entryProto)
    ..hidesFromEnumeration = true;
  late final JsObject _observerProto = JsObject(vm.objectProto)
    ..hidesFromEnumeration = true;
  late final JsObject _listProto = JsObject(vm.objectProto)
    ..hidesFromEnumeration = true;
  late final JsPerformanceEntry _navigation = JsPerformanceEntry(
    _navigationProto,
    name: ctx.baseUrl,
    entryType: 'navigation',
    startTime: 0,
  );

  Interpreter get vm => ctx.vm;

  Object? _arg(List<Object?> args, int index) => argAt(args, index);

  /// Milliseconds since the time origin.
  double _now() => clock();

  void install() {
    _timeOrigin = DateTime.now().millisecondsSinceEpoch - _now();
    _installEntries();
    _installPerformance();
    _installObserver();
  }

  Never _illegal() => vm.throwError('TypeError', 'Illegal constructor');

  void _declare(String name, JsObject proto, {NativeConstruct? construct}) {
    vm.defineConstructor(
      name,
      proto,
      (_, _) => _illegal(),
      construct ?? (_, _) => _illegal(),
    );
  }

  JsPerformanceEntry _self(Object? value) {
    if (value is JsPerformanceEntry) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  // ───────────── entries ─────────────

  late final Map<String, Object? Function()> _navigationFields = {
    'type': () => 'navigate',
    'redirectCount': () => 0,
    'initiatorType': () => 'navigation',
    'nextHopProtocol': () => 'h2',
    'workerStart': () => 0,
    'redirectStart': () => 0,
    'redirectEnd': () => 0,
    'fetchStart': () => 0,
    'domainLookupStart': () => 0,
    'domainLookupEnd': () => 0,
    'connectStart': () => 0,
    'connectEnd': () => 0,
    'secureConnectionStart': () => 0,
    'requestStart': () => 0,
    'responseStart': () => 0,
    'responseEnd': _now,
    'transferSize': () => 0,
    'encodedBodySize': () => 0,
    'decodedBodySize': () => 0,
    'unloadEventStart': () => 0,
    'unloadEventEnd': () => 0,
    'domInteractive': _now,
    'domContentLoadedEventStart': _now,
    'domContentLoadedEventEnd': _now,
    'domComplete': _now,
    'loadEventStart': _now,
    'loadEventEnd': _now,
  };

  void _installEntries() {
    vm.accessor(_entryProto, 'name', (thisValue, _) => _self(thisValue).name);
    vm.accessor(
      _entryProto,
      'entryType',
      (thisValue, _) => _self(thisValue).entryType,
    );
    vm.accessor(
      _entryProto,
      'startTime',
      (thisValue, _) => _self(thisValue).startTime,
    );
    vm.accessor(
      _entryProto,
      'duration',
      (thisValue, _) => switch (_self(thisValue)) {
        final entry when identical(entry, _navigation) => _now(),
        final entry => entry.duration,
      },
    );
    for (final proto in [_markProto, _measureProto]) {
      vm.accessor(proto, 'detail', (thisValue, _) => _self(thisValue).detail);
    }
    for (final entry in _navigationFields.entries) {
      vm.accessor(_navigationProto, entry.key, (_, _) => entry.value());
    }
    vm.method(_entryProto, 'toJSON', (thisValue, _) {
      final entry = _self(thisValue);
      final json = vm.newObject()
        ..put('name', entry.name)
        ..put('entryType', entry.entryType)
        ..put('startTime', entry.startTime)
        ..put(
          'duration',
          switch (identical(entry, _navigation)) {
            true => _now(),
            false => entry.duration,
          },
        );
      switch (entry.entryType) {
        case 'mark' || 'measure':
          json.put('detail', entry.detail);
        case 'navigation':
          for (final field in _navigationFields.entries) {
            json.put(field.key, field.value());
          }
      }
      return json;
    });
    _declare('PerformanceEntry', _entryProto);
    _declare('PerformanceResourceTiming', _resourceProto);
    _declare('PerformanceNavigationTiming', _navigationProto);
    _declare('PerformancePaintTiming', _paintProto);
    _declare('PerformanceMeasure', _measureProto);
    _declare(
      'PerformanceMark',
      _markProto,
      construct: (args, target) {
        final options = _arg(args, 1);
        final start = _startOption(options, 'new PerformanceMark');
        return JsPerformanceEntry(
          vm.prototypeFor(target, _markProto),
          name: vm.toStringValue(_arg(args, 0)),
          entryType: 'mark',
          startTime: start ?? _now(),
          detail: _detail(options),
        );
      },
    );
    vm.defineConstructor(
      'PerformanceObserverEntryList',
      _listProto,
      (_, _) => _illegal(),
      (_, _) => _illegal(),
    );
  }

  double? _startOption(Object? options, String api) {
    if (options is! JsObject) return null;
    final start = vm.getProp(options, 'startTime');
    if (identical(start, undefined)) return null;
    final value = vm.toNumber(start).toDouble();
    if (value.isNaN || value < 0) {
      vm.throwError(
        'TypeError',
        "Failed to execute '$api': '$value' is not a valid startTime.",
      );
    }
    return value;
  }

  Object? _detail(Object? options) {
    if (options is! JsObject) return null;
    final detail = vm.getProp(options, 'detail');
    if (identical(detail, undefined)) return null;
    return detail;
  }

  // ───────────── performance ─────────────

  void _installPerformance() {
    final performance = _Performance(_performanceProto);
    _declare('Performance', _performanceProto);
    vm.globalObject.put('performance', performance);
    final proto = _performanceProto;
    vm.method(proto, 'now', (_, _) => _now());
    vm.accessor(proto, 'timeOrigin', (_, _) => _timeOrigin);
    vm.method(proto, 'mark', (_, args) {
      final options = _arg(args, 1);
      final entry = JsPerformanceEntry(
        _markProto,
        name: vm.toStringValue(_arg(args, 0)),
        entryType: 'mark',
        startTime: _startOption(options, 'mark') ?? _now(),
        detail: _detail(options),
      );
      _record(entry);
      return entry;
    }, arity: 1);
    vm.method(proto, 'measure', (_, args) {
      final entry = _measure(args);
      _record(entry);
      return entry;
    }, arity: 1);
    vm.method(proto, 'clearMarks', (_, args) {
      _clear('mark', _arg(args, 0));
      return undefined;
    });
    vm.method(proto, 'clearMeasures', (_, args) {
      _clear('measure', _arg(args, 0));
      return undefined;
    });
    vm.method(proto, 'clearResourceTimings', (_, _) => undefined);
    vm.method(proto, 'setResourceTimingBufferSize', (_, _) => undefined);
    vm.method(proto, 'getEntries', (_, _) => vm.newArray(_timeline()));
    vm.method(
      proto,
      'getEntriesByType',
      (_, args) => vm.newArray(
        _filter(_timeline(), type: vm.toStringValue(_arg(args, 0))),
      ),
      arity: 1,
    );
    vm.method(proto, 'getEntriesByName', (_, args) {
      final type = _arg(args, 1);
      return vm.newArray(
        _filter(
          _timeline(),
          name: vm.toStringValue(_arg(args, 0)),
          type: switch (type) {
            final String text => text,
            _ => null,
          },
        ),
      );
    }, arity: 1);
    final timing = _legacyTiming();
    final navigation = vm.newObject()
      ..put('type', 0)
      ..put('redirectCount', 0)
      ..put('TYPE_NAVIGATE', 0)
      ..put('TYPE_RELOAD', 1)
      ..put('TYPE_BACK_FORWARD', 2)
      ..put('TYPE_RESERVED', 255);
    vm.accessor(proto, 'timing', (_, _) => timing);
    vm.accessor(proto, 'navigation', (_, _) => navigation);
    final memory = vm.newObject()
      ..put('jsHeapSizeLimit', 2330000000)
      ..put('totalJSHeapSize', 10000000)
      ..put('usedJSHeapSize', 10000000);
    vm.accessor(proto, 'memory', (_, _) => memory);
    vm.method(proto, 'toJSON', (_, _) {
      final json = vm.newObject()
        ..put('timeOrigin', _timeOrigin)
        ..put('timing', timing)
        ..put('navigation', navigation);
      return json;
    });
  }

  JsObject _legacyTiming() {
    final timing = vm.newObject();
    for (final name in _timingNames) {
      vm.accessor(timing, name, (_, _) {
        if (name == 'navigationStart' || name == 'fetchStart') {
          return _timeOrigin;
        }
        return _timeOrigin + _now();
      });
    }
    return timing;
  }

  List<JsPerformanceEntry> _timeline() {
    final all = [_navigation, ..._buffer];
    final order = {for (var i = 0; i < all.length; i++) all[i]: i};
    return all..sort((a, b) {
      final byTime = a.startTime.compareTo(b.startTime);
      if (byTime != 0) return byTime;
      return (order[a] ?? 0).compareTo(order[b] ?? 0);
    });
  }

  List<JsPerformanceEntry> _filter(
    List<JsPerformanceEntry> entries, {
    String? name,
    String? type,
  }) => [
    for (final entry in entries)
      if ((name == null || entry.name == name) &&
          (type == null || entry.entryType == type))
        entry,
  ];

  void _clear(String type, Object? name) {
    final target = switch (name) {
      final String text => text,
      _ when isNullish(name) => null,
      _ => vm.toStringValue(name),
    };
    _buffer.removeWhere(
      (entry) =>
          entry.entryType == type && (target == null || entry.name == target),
    );
  }

  double _markTime(String name, String api) {
    for (var index = _buffer.length - 1; index >= 0; index--) {
      final entry = _buffer[index];
      if (entry.entryType == 'mark' && entry.name == name) {
        return entry.startTime;
      }
    }
    if (_timingNames.contains(name)) {
      return switch (name) {
        'navigationStart' => 0,
        _ => _now(),
      };
    }
    throw JsThrow(
      exceptions.make(
        'SyntaxError',
        "Failed to execute '$api' on 'Performance': The mark '$name' does not exist.",
      ),
    );
  }

  double _boundary(Object? value) {
    if (value is num) return value.toDouble();
    return _markTime(vm.toStringValue(value), 'measure');
  }

  JsPerformanceEntry _measure(List<Object?> args) {
    final name = vm.toStringValue(_arg(args, 0));
    final second = _arg(args, 1);
    var start = 0.0;
    var end = _now();
    Object? detail;
    switch (second) {
      case final JsObject options when second is! JsFunction:
        if (args.length > 2 && !isNullish(args[2])) {
          vm.throwError(
            'TypeError',
            "Failed to execute 'measure' on 'Performance': If a non-empty PerformanceMeasureOptions object was passed, |end_mark| must not be passed.",
          );
        }
        final from = vm.getProp(options, 'start');
        final to = vm.getProp(options, 'end');
        final length = vm.getProp(options, 'duration');
        final hasFrom = !identical(from, undefined);
        final hasTo = !identical(to, undefined);
        final hasLength = !identical(length, undefined);
        if (hasFrom && hasTo && hasLength) {
          vm.throwError(
            'TypeError',
            "Failed to execute 'measure' on 'Performance': If a non-empty PerformanceMeasureOptions object was passed, it must not have all of its 'start', 'duration', and 'end' members.",
          );
        }
        final span = switch (hasLength) {
          true => vm.toNumber(length).toDouble(),
          false => 0.0,
        };
        if (hasFrom) start = _boundary(from);
        if (hasTo) {
          end = _boundary(to);
        } else if (hasLength && hasFrom) {
          end = start + span;
        }
        if (hasLength && !hasFrom && hasTo) start = end - span;
        detail = _detail(options);
      case _ when identical(second, undefined):
        break;
      default:
        start = _markTime(vm.toStringValue(second), 'measure');
        final third = _arg(args, 2);
        if (!identical(third, undefined)) end = _boundary(third);
    }
    return JsPerformanceEntry(
      _measureProto,
      name: name,
      entryType: 'measure',
      startTime: start,
      duration: end - start,
      detail: detail,
    );
  }

  void _record(JsPerformanceEntry entry) {
    _buffer.add(entry);
    for (final observer in _observers) {
      if (!observer.types.contains(entry.entryType)) continue;
      observer.queue.add(entry);
      _deliverLater(observer);
    }
  }

  // ───────────── observer ─────────────

  void _deliverLater(_Observer observer) {
    if (observer.scheduled) return;
    observer.scheduled = true;
    void deliver() {
      observer.scheduled = false;
      if (observer.queue.isEmpty || !_observers.contains(observer)) return;
      final entries = List.of(observer.queue);
      observer.queue.clear();
      vm.call2(
        observer.callback,
        observer,
        _EntryList(_listProto, entries),
        observer,
      );
    }

    switch (ctx.schedule) {
      case final schedule?:
        schedule(deliver, 0);
      case null:
        vm.microtasks.add(deliver);
    }
  }

  _Observer _observer(Object? value) {
    if (value is _Observer) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  void _installObserver() {
    final constructor = vm.defineConstructor(
      'PerformanceObserver',
      _observerProto,
      (_, _) => vm.throwError('TypeError', "Please use the 'new' operator."),
      (args, target) {
        final callback = _arg(args, 0);
        if (callback is! JsFunction) {
          vm.throwError(
            'TypeError',
            "Failed to construct 'PerformanceObserver': The callback provided as parameter 1 is not a function.",
          );
        }
        return _Observer(vm.prototypeFor(target, _observerProto), callback);
      },
      arity: 1,
    );
    final supported = vm.newArray(supportedEntryTypes.toList());
    vm.accessor(constructor, 'supportedEntryTypes', (_, _) => supported);
    vm.method(_observerProto, 'observe', (thisValue, args) {
      final observer = _observer(thisValue);
      final options = _arg(args, 0);
      if (options is! JsObject) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'observe' on 'PerformanceObserver': Either an 'entryTypes' or 'type' member must be present.",
        );
      }
      final type = vm.getProp(options, 'type');
      final entryTypes = vm.getProp(options, 'entryTypes');
      final hasType = !identical(type, undefined);
      final hasTypes = !identical(entryTypes, undefined);
      if (!hasType && !hasTypes) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'observe' on 'PerformanceObserver': Either an 'entryTypes' or 'type' member must be present.",
        );
      }
      if (hasType && hasTypes) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'observe' on 'PerformanceObserver': An observe() call must not include both 'entryTypes' and 'type' members.",
        );
      }
      final requested = switch (hasType) {
        true => [vm.toStringValue(type)],
        false => [
          for (final item in vm.listFrom(entryTypes)) vm.toStringValue(item),
        ],
      };
      final known = requested.where(supportedEntryTypes.contains).toSet();
      if (hasTypes) observer.types.clear();
      observer.types.addAll(known);
      if (!_observers.contains(observer) && observer.types.isNotEmpty) {
        _observers.add(observer);
      }
      final wantsHistory = vm.toBoolean(vm.getProp(options, 'buffered'));
      if (hasType && wantsHistory) {
        for (final entry in _timeline()) {
          if (known.contains(entry.entryType)) observer.queue.add(entry);
        }
        _deliverLater(observer);
      }
      return undefined;
    }, arity: 1);
    vm.method(_observerProto, 'disconnect', (thisValue, _) {
      final observer = _observer(thisValue);
      _observers.remove(observer);
      observer.queue.clear();
      observer.types.clear();
      return undefined;
    });
    vm.method(_observerProto, 'takeRecords', (thisValue, _) {
      final observer = _observer(thisValue);
      final entries = List<Object?>.of(observer.queue);
      observer.queue.clear();
      return vm.newArray(entries);
    });
    _EntryList list(Object? value) {
      if (value is _EntryList) return value;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    vm.method(
      _listProto,
      'getEntries',
      (thisValue, _) => vm.newArray(List.of(list(thisValue).entries)),
    );
    vm.method(
      _listProto,
      'getEntriesByType',
      (thisValue, args) => vm.newArray(
        _filter(
          list(thisValue).entries,
          type: vm.toStringValue(_arg(args, 0)),
        ),
      ),
      arity: 1,
    );
    vm.method(_listProto, 'getEntriesByName', (thisValue, args) {
      final type = _arg(args, 1);
      return vm.newArray(
        _filter(
          list(thisValue).entries,
          name: vm.toStringValue(_arg(args, 0)),
          type: switch (type) {
            final String text => text,
            _ => null,
          },
        ),
      );
    }, arity: 1);
  }
}
