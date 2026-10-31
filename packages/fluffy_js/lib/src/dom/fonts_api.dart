import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/src/builtins/binary.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/typed_arrays.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/font_descriptors.dart';
import 'package:fluffy_js/src/dom/font_shorthand.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// What the page's font loader tells script about the `@font-face` rules of
/// its styles and how far each font has come.
abstract interface class FontFacesHost {
  /// The `@font-face` rules of the page, in order.
  List<FontFaceRule> get faces;

  /// `unloaded`, `loading`, `loaded` or `error`.
  String statusOf(FontFaceRule face);

  /// Starts [face] if it has not begun and completes when it is loaded
  /// (`true`) or failed (`false`).
  Future<bool> load(FontFaceRule face);

  /// Calls [changed] whenever a face starts, finishes or fails; the returned
  /// function stops it.
  void Function() listen(void Function() changed);
}

/// A `FontFace`: one `@font-face` rule of the page or one a script made.
final class JsFontFace extends JsObject {
  JsFontFace(super.proto, this.family, {this.rule, this.isCss = false});

  /// The rule the loader works from; `null` for a face whose source could
  /// not be read.
  FontFaceRule? rule;

  /// Whether the face is one of the page's own `@font-face` rules, whose
  /// status the loader keeps.
  final bool isCss;

  /// As the script wrote it, or as the constructor quoted it.
  String family;

  /// What each descriptor reads, written as Chrome writes it.
  final Map<String, String> descriptors = {...fontDescriptorDefaults};

  String get style => descriptors['style'] ?? 'normal';
  String get weight => descriptors['weight'] ?? 'normal';
  String get display => descriptors['display'] ?? 'auto';
  String get unicodeRange => descriptors['unicodeRange'] ?? '';

  /// The status of a face a script made.
  String ownStatus = 'unloaded';

  /// Why the face is in error when its descriptors or source were bad, as a
  /// `DOMException` name and message; a face that failed to load has none and
  /// rejects with a network error.
  ({String name, String message})? failure;

  /// `loaded`: pending until the face is loaded, rejected when it fails.
  JsPromise? settled;
  var isSettled = false;

  @override
  String get className => 'FontFace';
}

/// A `FontFaceSet`, which is `document.fonts`.
final class JsFontFaceSet extends JsEventTarget {
  JsFontFaceSet(super.proto);

  @override
  String get className => 'FontFaceSet';
}

/// `FontFace` and `document.fonts`.
final class FontsApi {
  FontsApi(this.ctx, this.targets, this.exceptions, this.runLater);

  final DomContext ctx;
  final EventTargets targets;
  final DomExceptionApi exceptions;
  final void Function(void Function() action) runLater;

  late final JsObject _faceProto;
  late final JsFontFaceSet _set;
  final Map<String, JsFontFace> _cssFaces = {};
  final List<JsFontFace> _added = [];
  void Function()? _stopListening;
  FontFacesHost? _host;
  var _status = 'loaded';
  late JsPromise _ready;
  final List<JsFontFace> _batch = [];
  final Map<String, JsFunction?> _handlers = {};
  final Set<String> _handlerListeners = {};
  var _completionQueued = false;
  var _atCompletion = false;

  Interpreter get vm => ctx.vm;

  /// The loader of the page's fonts. Until one is set no font is fetched and
  /// a face a script loads is loaded at once.
  FontFacesHost? get host => _host;

  set host(FontFacesHost? value) {
    _stopListening?.call();
    _stopListening = null;
    _host = value;
    _cssFaces.clear();
    if (value != null) {
      _stopListening = value.listen(() => runLater(_refresh));
    }
  }

  /// Stops listening to the loader.
  void dispose() {
    _stopListening?.call();
    _stopListening = null;
  }

  // ───────────── faces ─────────────

  JsFontFace _cssFace(FontFaceRule rule) {
    return _cssFaces.putIfAbsent(rule.key, () {
      final face = JsFontFace(_faceProto, rule.family, rule: rule, isCss: true);
      face.descriptors
        ..['style'] = switch (rule.italic) {
          true => 'italic',
          false => 'normal',
        }
        ..['weight'] = switch (rule.weight) {
          400 => 'normal',
          final number => formatCssNumber(number),
        }
        ..['display'] = rule.display.name;
      if (rule.unicodeRange.isNotEmpty) {
        face.descriptors['unicodeRange'] =
            normalizeFontDescriptor('unicodeRange', rule.unicodeRange) ??
            rule.unicodeRange;
      }
      return face;
    });
  }

  List<JsFontFace> get _faces => [
    for (final rule in _host?.faces ?? const <FontFaceRule>[]) _cssFace(rule),
    ..._added,
  ];

  String _statusOf(JsFontFace face) {
    final rule = face.rule;
    final host = _host;
    if (face.isCss && rule != null && host != null) return host.statusOf(rule);
    return face.ownStatus;
  }

  JsPromise _promiseOf(JsFontFace face) {
    final existing = face.settled;
    if (existing != null) return existing;
    final promise = vm.newPromise()..handled = true;
    face.settled = promise;
    return promise;
  }

  void _settle(JsFontFace face) {
    final status = _statusOf(face);
    if (face.isSettled) return;
    switch (status) {
      case 'loaded':
        face.isSettled = true;
        vm.resolvePromise(_promiseOf(face), face);
      case 'error':
        face.isSettled = true;
        final failure = face.failure;
        vm.rejectPromise(
          _promiseOf(face),
          switch (failure) {
            final why? => exceptions.make(why.name, why.message),
            null => exceptions.make(
              'NetworkError',
              'A network error occurred.',
            ),
          },
        );
    }
  }

  /// Starts the face loading if it has not begun, as `FontFace.load()` does.
  JsPromise _load(JsFontFace face) {
    final promise = _promiseOf(face);
    if (_statusOf(face) != 'unloaded') {
      _settle(face);
      return promise;
    }
    final host = _host;
    final rule = face.rule;
    if (face.isCss && host != null && rule != null) {
      unawaited(_finishHost(face, host, rule));
      _refresh();
      return promise;
    }
    face.ownStatus = 'loading';
    _refresh();
    if (host == null || rule == null) {
      runLater(() => _finishOwn(face, ok: rule != null || host == null));
      return promise;
    }
    host
        .load(rule)
        .then(
          (ok) => runLater(() => _finishOwn(face, ok: ok)),
          onError: (Object _) => runLater(() => _finishOwn(face, ok: false)),
        );
    return promise;
  }

  Future<void> _finishHost(
    JsFontFace face,
    FontFacesHost host,
    FontFaceRule rule,
  ) async {
    try {
      await host.load(rule);
    } on Object {
      // The loader keeps the status; script reads it from there.
    }
    runLater(_refresh);
  }

  void _finishOwn(JsFontFace face, {required bool ok}) {
    face.ownStatus = switch (ok) {
      true => 'loaded',
      false => 'error',
    };
    // A face outside the set is not looked at when the set is.
    _settle(face);
    _refresh();
  }

  // ───────────── the set ─────────────

  /// Re-reads where every font stands: settles the `loaded` promises, and
  /// moves the set between `loading` and `loaded` with the events and the
  /// `ready` promise that go with it.
  void _refresh() {
    final faces = _faces;
    var loading = false;
    for (final face in faces) {
      final status = _statusOf(face);
      if (status == 'loading') {
        loading = true;
        if (!_batch.contains(face)) _batch.add(face);
      }
      if (status == 'loaded' || status == 'error') {
        if (face.settled != null || face.ownStatus != 'unloaded') {
          _settle(face);
        }
      }
    }
    final next = switch (loading) {
      true => 'loading',
      false => 'loaded',
    };
    if (next == _status) return;
    // The set finishes in a task of its own after the last face settled, so
    // script that reacts to a face still sees the set loading.
    if (next == 'loaded' && !_atCompletion) {
      if (_completionQueued) return;
      _completionQueued = true;
      _later(() {
        _completionQueued = false;
        _atCompletion = true;
        _refresh();
        _atCompletion = false;
      });
      return;
    }
    _status = next;
    if (next == 'loading') {
      _ready = vm.newPromise();
      _later(() => _fire('loading', const []));
      return;
    }
    final finished = List.of(_batch);
    _batch.clear();
    vm.resolvePromise(_ready, _set);
    final done = [
      for (final face in finished)
        if (_statusOf(face) == 'loaded') face,
    ];
    final failed = [
      for (final face in finished)
        if (_statusOf(face) == 'error') face,
    ];
    _later(() {
      _fire('loadingdone', done);
      if (failed.isNotEmpty) _fire('loadingerror', failed);
    });
  }

  JsObject _iterator(List<Object?> items) =>
      vm.listIterator(items)..put('@@toStringTag', 'FontFaceSet Iterator');

  /// Runs [action] in a task of its own, as events of the page are.
  void _later(void Function() action) {
    final schedule = ctx.schedule;
    if (schedule == null) {
      runLater(action);
      return;
    }
    schedule(action, 0);
  }

  void _fire(String type, List<JsFontFace> faces) {
    targets.fire(
      _set,
      type,
      eventClass: 'FontFaceSetLoadEvent',
      properties: {
        'fontfaces': vm.newArray([...faces]),
      },
    );
  }

  /// A face of the set matching [font] for each family it names: the one
  /// whose weight and style are nearest.
  List<JsFontFace> _matching(String font) {
    final parsed = FontQuery.parse(font);
    if (parsed == null) {
      _domError('SyntaxError', "Could not resolve '$font' as a font.");
    }
    final faces = _faces;
    final matches = <JsFontFace>[];
    for (final family in parsed.families) {
      JsFontFace? best;
      var bestDistance = 0.0;
      for (final face in faces) {
        if (fontFamilyKey(face.family) != family) continue;
        final faceWeight = switch (face.weight) {
          'normal' => 400.0,
          'bold' => 700.0,
          final text => double.tryParse(text.split(' ').first) ?? 400.0,
        };
        final isItalic = face.style != 'normal';
        final styleOff = switch (isItalic == parsed.italic) {
          true => 0.0,
          false => 1000.0,
        };
        final distance = (faceWeight - parsed.weight).abs() + styleOff;
        if (best == null || distance < bestDistance) {
          best = face;
          bestDistance = distance;
        }
      }
      if (best != null && !matches.contains(best)) matches.add(best);
    }
    return matches;
  }

  Never _domError(String name, String message) =>
      throw JsThrow(exceptions.make(name, message));

  JsFontFaceSet _self(Object? value) {
    if (value is JsFontFaceSet) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  JsFontFace _face(Object? value) {
    if (value is JsFontFace) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  void install() {
    _installFace();
    _installSet();
  }

  void _installFace() {
    _faceProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'FontFace',
      _faceProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'FontFace': Please use the 'new' operator.",
      ),
      (args, target) {
        if (args.length < 2) {
          vm.throwError(
            'TypeError',
            "Failed to construct 'FontFace': 2 arguments required, but only "
                '${args.length} present.',
          );
        }
        final family = vm.toStringValue(argAt(args, 0));
        final face = JsFontFace(
          vm.prototypeFor(target, _faceProto),
          fontFamilyText(family),
        );
        final descriptors = argAt(args, 2);
        if (descriptors is JsObject) {
          for (final name in fontDescriptorNames) {
            final value = vm.getProp(descriptors, name);
            if (identical(value, undefined)) continue;
            final text = vm.toStringValue(value);
            final normal = normalizeFontDescriptor(name, text);
            if (normal != null) {
              face.descriptors[name] = normal;
              continue;
            }
            face.failure ??= (
              name: 'SyntaxError',
              message: "Failed to set '$text' as a property value.",
            );
          }
        } else if (!isNullish(descriptors)) {
          vm.throwError(
            'TypeError',
            "Failed to construct 'FontFace': The provided value is not of "
                "type 'FontFaceDescriptors'.",
          );
        }
        _readSource(face, argAt(args, 1));
        if (face.failure != null) face.ownStatus = 'error';
        return face;
      },
      arity: 2,
    );
    vm.accessor(
      _faceProto,
      'family',
      (thisValue, _) => _face(thisValue).family,
      (thisValue, args) {
        _face(thisValue).family = vm.toStringValue(argAt(args, 0));
        return undefined;
      },
    );
    for (final name in fontDescriptorNames) {
      vm.accessor(
        _faceProto,
        name,
        (thisValue, _) =>
            _face(thisValue).descriptors[name] ??
            fontDescriptorDefaults[name] ??
            '',
        (thisValue, args) {
          final face = _face(thisValue);
          final text = vm.toStringValue(argAt(args, 0));
          final normal = normalizeFontDescriptor(name, text);
          if (normal == null) {
            _domError(
              'SyntaxError',
              "Failed to set the '$name' property on 'FontFace': Failed to "
                  "set '$text' as a property value.",
            );
          }
          face.descriptors[name] = normal;
          return undefined;
        },
      );
    }
    vm.accessor(_faceProto, 'status', (thisValue, _) {
      return _statusOf(_face(thisValue));
    });
    vm.accessor(_faceProto, 'loaded', (thisValue, _) {
      final face = _face(thisValue);
      final promise = _promiseOf(face);
      _settle(face);
      return promise;
    });
    vm.method(_faceProto, 'load', (thisValue, _) {
      return _load(_face(thisValue));
    });
  }

  /// Reads the `source` argument of the constructor: a CSS `src` value, or
  /// the bytes of a font. A source that is neither leaves the face in error.
  void _readSource(JsFontFace face, Object? source) {
    final bytes = vm.bytesOfBinary(source);
    if (bytes != null) {
      _readBytes(face, bytes, source is JsArrayBuffer);
      return;
    }
    final text = vm.toStringValue(source);
    final entries = parseFontSourceList(text);
    if (entries == null) {
      face.failure ??= (
        name: 'SyntaxError',
        message:
            "The source provided ('$text') could not be parsed as a value "
            'list.',
      );
      return;
    }
    face.rule = _ruleOf(face, [
      for (final entry in entries)
        switch (entry.isLocal) {
          true => FontSource('local:${entry.value}', ''),
          false => FontSource(entry.value, entry.format),
        },
    ]);
  }

  void _readBytes(JsFontFace face, Uint8List bytes, bool isBuffer) {
    if (!_isFontFile(bytes)) {
      face.failure ??= (
        name: 'SyntaxError',
        message: switch (isBuffer) {
          true => 'Invalid font data in ArrayBuffer.',
          false => 'Invalid font data in ArrayBufferView.',
        },
      );
      return;
    }
    if (face.failure != null) return;
    face.rule = _ruleOf(face, [
      FontSource('data:font/ttf;base64,${base64.encode(bytes)}', ''),
    ]);
    face.ownStatus = 'loading';
    _status = 'loaded';
    runLater(() {
      final host = _host;
      final rule = face.rule;
      if (host == null || rule == null) {
        _finishOwn(face, ok: true);
        return;
      }
      host
          .load(rule)
          .then(
            (ok) => runLater(() => _finishOwn(face, ok: ok)),
            onError: (Object _) => runLater(() => _finishOwn(face, ok: false)),
          );
    });
  }

  /// Whether [bytes] hold a font a browser would take: an OpenType or
  /// TrueType file whose tables lie inside it, or a WOFF or WOFF2 one.
  bool _isFontFile(Uint8List bytes) {
    if (bytes.length < 12) return false;
    final data = ByteData.sublistView(bytes);
    final tag = data.getUint32(0);
    switch (tag) {
      case 0x774F4646:
        return bytes.length >= 44 && data.getUint32(8) == bytes.length;
      case 0x774F4632:
        return bytes.length >= 48 && data.getUint32(8) == bytes.length;
      case 0x00010000 || 0x4F54544F || 0x74727565:
        final count = data.getUint16(4);
        if (count == 0 || 12 + 16 * count > bytes.length) return false;
        for (var entry = 0; entry < count; entry++) {
          final at = 12 + 16 * entry;
          final end = data.getUint32(at + 8) + data.getUint32(at + 12);
          if (end > bytes.length) return false;
        }
        return true;
    }
    return false;
  }

  FontFaceRule _ruleOf(JsFontFace face, List<FontSource> sources) {
    final weight = switch (face.weight) {
      'bold' => 700.0,
      'normal' => 400.0,
      final text => double.tryParse(text.split(' ').first) ?? 400.0,
    };
    return FontFaceRule(
      family: fontFamilyName(face.family),
      sources: sources,
      weight: weight,
      italic: face.style != 'normal',
      unicodeRange: switch (face.unicodeRange == 'U+0-10FFFF') {
        true => '',
        false => face.unicodeRange,
      },
      display: FontDisplay.parse(face.display),
    );
  }

  void _installSet() {
    final proto = JsObject(targets.proto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'FontFaceSet',
      proto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    _set = JsFontFaceSet(proto);
    _ready = vm.newPromise();
    vm.resolvePromise(_ready, _set);
    vm.accessor(proto, 'status', (thisValue, _) {
      _self(thisValue);
      _refresh();
      return _status;
    });
    vm.accessor(proto, 'size', (thisValue, _) {
      _self(thisValue);
      return _faces.length;
    });
    vm.accessor(proto, 'ready', (thisValue, _) {
      _self(thisValue);
      _refresh();
      return _ready;
    });
    for (final name in const ['onloading', 'onloadingdone', 'onloadingerror']) {
      // The first time a handler is set it takes its place among the
      // listeners, as it does in a browser, and a later one replaces what it
      // runs without moving it.
      vm.accessor(
        proto,
        name,
        (thisValue, _) => _handlers[name],
        (thisValue, args) {
          final set = _self(thisValue);
          final handler = argAt(args, 0);
          _handlers[name] = switch (handler) {
            final JsFunction function => function,
            _ => null,
          };
          if (_handlerListeners.add(name)) {
            set.listeners
                .putIfAbsent(name.substring(2), () => [])
                .add(
                  EventListenerEntry(
                    vm.makeNative('', (_, eventArgs) {
                      if (_handlers[name] case final function?) {
                        vm.callFunction(function, set, eventArgs);
                      }
                      return undefined;
                    }),
                  ),
                );
          }
          return undefined;
        },
      );
    }
    vm.method(proto, 'check', (thisValue, args) {
      _self(thisValue);
      if (args.isEmpty) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'check' on 'FontFaceSet': 1 argument required, "
              'but only 0 present.',
        );
      }
      for (final face in _matching(vm.toStringValue(argAt(args, 0)))) {
        if (_statusOf(face) != 'loaded') return false;
      }
      return true;
    }, arity: 1);
    vm.method(proto, 'load', (thisValue, args) {
      _self(thisValue);
      final result = vm.newPromise();
      final List<JsFontFace> faces;
      try {
        faces = _matching(vm.toStringValue(argAt(args, 0)));
      } on JsThrow catch (thrown) {
        vm.rejectPromise(result, thrown.value);
        return result;
      }
      if (faces.isEmpty) {
        vm.resolvePromise(result, vm.newArray());
        return result;
      }
      var pending = faces.length;
      for (final face in faces) {
        final derived = vm.promiseThen(
          _load(face),
          vm.makeNative('', (_, _) {
            pending--;
            if (pending == 0) {
              vm.resolvePromise(result, vm.newArray([...faces]));
            }
            return undefined;
          }),
          vm.makeNative('', (_, reasons) {
            vm.rejectPromise(result, argAt(reasons, 0));
            return undefined;
          }),
        );
        derived.handled = true;
      }
      return result;
    }, arity: 1);
    vm.method(proto, 'add', (thisValue, args) {
      _self(thisValue);
      final face = _face(argAt(args, 0));
      if (!face.isCss && !_added.contains(face)) _added.add(face);
      _refresh();
      return thisValue;
    }, arity: 1);
    vm.method(proto, 'delete', (thisValue, args) {
      _self(thisValue);
      final removed = _added.remove(_face(argAt(args, 0)));
      _refresh();
      return removed;
    }, arity: 1);
    vm.method(proto, 'has', (thisValue, args) {
      _self(thisValue);
      return _faces.contains(_face(argAt(args, 0)));
    }, arity: 1);
    vm.method(proto, 'clear', (thisValue, _) {
      _self(thisValue);
      _added.clear();
      _refresh();
      return undefined;
    });
    vm.method(proto, 'forEach', (thisValue, args) {
      final callback = argAt(args, 0);
      if (callback is JsFunction) {
        for (final face in _faces) {
          vm.call3(callback, argAt(args, 1), face, face, thisValue);
        }
      }
      return undefined;
    }, arity: 1);
    for (final name in const ['values', 'keys']) {
      vm.method(proto, name, (thisValue, _) {
        _self(thisValue);
        return _iterator(_faces);
      });
    }
    vm.alias(proto, '@@iterator', 'values');
    vm.method(proto, 'entries', (thisValue, _) {
      _self(thisValue);
      return _iterator([
        for (final face in _faces) vm.newArray([face, face]),
      ]);
    });
    vm.accessor(ctx.documentProto, 'fonts', (_, _) => _set);
  }

  /// The `FontFace` objects scripts added to `document.fonts`.
  List<Object?> get added => List.of(_added);
}
