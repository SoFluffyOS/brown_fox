import 'dart:async';
import 'dart:convert';

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/src/builtins/binary.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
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

  String family;
  String style = 'normal';
  String weight = 'normal';
  String stretch = 'normal';
  String unicodeRange = 'U+0-10FFFF';
  String variant = 'normal';
  String featureSettings = 'normal';
  String display = 'auto';
  String ascentOverride = 'normal';
  String descentOverride = 'normal';
  String lineGapOverride = 'normal';

  /// The status of a face a script made.
  String ownStatus = 'unloaded';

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
      final face = JsFontFace(_faceProto, rule.family, rule: rule, isCss: true)
        ..style = switch (rule.italic) {
          true => 'italic',
          false => 'normal',
        }
        ..weight = switch (rule.weight) {
          400 => 'normal',
          final number => '${number.round()}',
        }
        ..display = rule.display.name;
      if (rule.unicodeRange.isNotEmpty) face.unicodeRange = rule.unicodeRange;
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
        vm.rejectPromise(
          _promiseOf(face),
          exceptions.make('NetworkError', 'A network error occurred.'),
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
      if (done.isNotEmpty || failed.isEmpty) _fire('loadingdone', done);
      if (failed.isNotEmpty) _fire('loadingerror', failed);
    });
  }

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
    final parsed = _FontQuery.parse(font);
    if (parsed == null) {
      _domError('SyntaxError', "Could not resolve '$font' as a font.");
    }
    final faces = _faces;
    final matches = <JsFontFace>[];
    for (final family in parsed.families) {
      JsFontFace? best;
      var bestDistance = 0.0;
      for (final face in faces) {
        if (face.family.toLowerCase() != family) continue;
        final faceWeight = switch (face.weight) {
          'normal' => 400.0,
          'bold' => 700.0,
          final text => double.tryParse(text.split(' ').first) ?? 400.0,
        };
        final styleOff = switch ((face.style == 'normal') == !parsed.italic) {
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
        final family = vm.toStringValue(argAt(args, 0));
        final face = JsFontFace(vm.prototypeFor(target, _faceProto), family);
        final descriptors = argAt(args, 2);
        if (descriptors is JsObject) {
          String? text(String key) {
            final value = vm.getProp(descriptors, key);
            if (isNullish(value)) return null;
            return vm.toStringValue(value);
          }

          face
            ..style = text('style') ?? face.style
            ..weight = text('weight') ?? face.weight
            ..stretch = text('stretch') ?? face.stretch
            ..unicodeRange = text('unicodeRange') ?? face.unicodeRange
            ..variant = text('variant') ?? face.variant
            ..featureSettings = text('featureSettings') ?? face.featureSettings
            ..display = text('display') ?? face.display
            ..ascentOverride = text('ascentOverride') ?? face.ascentOverride
            ..descentOverride = text('descentOverride') ?? face.descentOverride
            ..lineGapOverride = text('lineGapOverride') ?? face.lineGapOverride;
        }
        const displays = {'auto', 'block', 'swap', 'fallback', 'optional'};
        if (!displays.contains(face.display)) {
          _domError(
            'SyntaxError',
            "Failed to construct 'FontFace': Failed to set '${face.display}' "
                "as display: The provided value '${face.display}' is not a "
                'valid enum value.',
          );
        }
        _readSource(face, argAt(args, 1));
        return face;
      },
      arity: 2,
    );
    void descriptor(
      String name,
      String Function(JsFontFace) get,
      void Function(JsFontFace, String) set,
    ) {
      vm.accessor(
        _faceProto,
        name,
        (thisValue, _) => get(_face(thisValue)),
        (thisValue, args) {
          set(_face(thisValue), vm.toStringValue(argAt(args, 0)));
          return undefined;
        },
      );
    }

    descriptor('family', (f) => f.family, (f, v) => f.family = v);
    descriptor('style', (f) => f.style, (f, v) => f.style = v);
    descriptor('weight', (f) => f.weight, (f, v) => f.weight = v);
    descriptor('stretch', (f) => f.stretch, (f, v) => f.stretch = v);
    descriptor(
      'unicodeRange',
      (f) => f.unicodeRange,
      (f, v) => f.unicodeRange = v,
    );
    descriptor('variant', (f) => f.variant, (f, v) => f.variant = v);
    descriptor(
      'featureSettings',
      (f) => f.featureSettings,
      (f, v) => f.featureSettings = v,
    );
    descriptor('display', (f) => f.display, (f, v) => f.display = v);
    descriptor(
      'ascentOverride',
      (f) => f.ascentOverride,
      (f, v) => f.ascentOverride = v,
    );
    descriptor(
      'descentOverride',
      (f) => f.descentOverride,
      (f, v) => f.descentOverride = v,
    );
    descriptor(
      'lineGapOverride',
      (f) => f.lineGapOverride,
      (f, v) => f.lineGapOverride = v,
    );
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
  /// the bytes of a font.
  void _readSource(JsFontFace face, Object? source) {
    final FontFaceRule? rule;
    if (source is String) {
      final sources = FontSource.parseList(source);
      rule = switch (sources.isEmpty) {
        true => null,
        false => _ruleOf(face, sources),
      };
      if (rule == null) {
        face.ownStatus = 'error';
        face.isSettled = true;
        vm.rejectPromise(
          _promiseOf(face),
          exceptions.make(
            'SyntaxError',
            "The source provided ('$source') could not be parsed as a value "
                'list.',
          ),
        );
        return;
      }
      face.rule = rule;
      return;
    }
    final bytes = vm.bytesOfBinary(source);
    if (bytes == null || bytes.isEmpty) {
      face.ownStatus = 'error';
      face.isSettled = true;
      vm.rejectPromise(
        _promiseOf(face),
        exceptions.make(
          'SyntaxError',
          'The source provided could not be read.',
        ),
      );
      return;
    }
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

  FontFaceRule _ruleOf(JsFontFace face, List<FontSource> sources) {
    final weight = switch (face.weight.toLowerCase()) {
      'bold' => 700.0,
      'normal' => 400.0,
      final text => double.tryParse(text.split(RegExp(r'\s+')).first) ?? 400.0,
    };
    return FontFaceRule(
      family: face.family.replaceAll('"', '').replaceAll("'", '').trim(),
      sources: sources,
      weight: weight,
      italic: face.style.startsWith('italic') || face.style.startsWith('obl'),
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
      // Once set, the handler is a property of the set itself, which is where
      // events look for it.
      vm.accessor(
        proto,
        name,
        (thisValue, _) => null,
        (thisValue, args) {
          final set = _self(thisValue);
          set.put(name, argAt(args, 0));
          set.nonEnumerable = {...?set.nonEnumerable, name};
          return undefined;
        },
      );
    }
    vm.method(proto, 'check', (thisValue, args) {
      _self(thisValue);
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
      if (face.ownStatus == 'error' && !face.isCss) {
        _domError(
          'InvalidStateError',
          "Failed to execute 'add' on 'FontFaceSet': Cannot add a FontFace "
              "with a status of 'error'.",
        );
      }
      if (!face.isCss && !_added.contains(face)) _added.add(face);
      _refresh();
      return thisValue;
    }, arity: 1);
    vm.method(proto, 'delete', (thisValue, args) {
      _self(thisValue);
      final removed = _added.remove(argAt(args, 0));
      _refresh();
      return removed;
    }, arity: 1);
    vm.method(proto, 'has', (thisValue, args) {
      _self(thisValue);
      return _faces.contains(argAt(args, 0));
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
    for (final name in const ['values', 'keys', '@@iterator']) {
      vm.method(proto, name, (thisValue, _) {
        _self(thisValue);
        return vm.listIterator(_faces);
      });
    }
    vm.method(proto, 'entries', (thisValue, _) {
      _self(thisValue);
      return vm.listIterator([
        for (final face in _faces) vm.newArray([face, face]),
      ]);
    });
    vm.accessor(ctx.documentProto, 'fonts', (_, _) => _set);
  }

  /// The `FontFace` objects scripts added to `document.fonts`.
  List<Object?> get added => List.of(_added);
}

/// A CSS `font` shorthand as `check` and `load` read it: what they need of
/// it is the weight, the style and the families.
final class _FontQuery {
  const _FontQuery(this.families, this.weight, this.italic);

  final List<String> families;
  final double weight;
  final bool italic;

  static final RegExp _size = RegExp(
    r'^(?:\d+(?:\.\d+)?|\.\d+)(?:px|pt|pc|em|rem|ex|ch|vw|vh|vmin|vmax|%|cm|mm|in|q)?(?:/\S+)?$',
    caseSensitive: false,
  );

  static _FontQuery? parse(String text) {
    final tokens = text.trim().split(RegExp(r'\s+'));
    var weight = 400.0;
    var italic = false;
    for (var index = 0; index < tokens.length; index++) {
      final token = tokens[index].toLowerCase();
      if (_size.hasMatch(token) && token.contains(RegExp('[a-z%]'))) {
        final list = tokens.sublist(index + 1).join(' ');
        final families = [
          for (final raw in list.split(','))
            raw.trim().replaceAll('"', '').replaceAll("'", '').toLowerCase(),
        ]..removeWhere((name) => name.isEmpty);
        if (families.isEmpty) return null;
        return _FontQuery(families, weight, italic);
      }
      switch (token) {
        case 'italic' || 'oblique':
          italic = true;
        case 'bold':
          weight = 700;
        case 'bolder':
          weight = 700;
        case 'lighter':
          weight = 300;
        case 'normal' || 'small-caps' || 'ultra-condensed' || 'condensed':
          break;
        default:
          final number = double.tryParse(token);
          if (number == null) return null;
          weight = number;
      }
    }
    return null;
  }
}
