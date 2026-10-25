import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/cssom_api.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/style_api.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// The timing options of an animation.
final class AnimationTiming {
  AnimationTiming({
    this.duration = 0,
    this.delay = 0,
    this.endDelay = 0,
    this.iterations = 1,
    this.direction = 'normal',
    this.fill = 'none',
    this.easing = 'linear',
  });

  double duration;
  double delay;
  double endDelay;
  double iterations;
  String direction;
  String fill;
  String easing;

  /// Milliseconds from start to the end of the active phase and end delay,
  /// or infinity.
  double get total => switch (iterations.isInfinite) {
    true => double.infinity,
    false => delay + duration * iterations + endDelay,
  };
}

/// An `Animation` made by `element.animate`.
final class JsAnimation extends JsEventTarget {
  JsAnimation(super.proto, this.node, this.keyframeName, this.timing);

  final int node;
  final String keyframeName;
  final AnimationTiming timing;
  final List<Map<String, String>> frames = [];
  String id = '';
  var state = 'idle';
  double rate = 1;
  double baseTime = 0;
  double startedAt = 0;
  var generation = 0;
  JsPromise? finished;
  void Function(Object? value)? resolveFinished;
  void Function(Object? reason)? rejectFinished;

  @override
  String get className => 'Animation';
}

/// `Element.animate` and the `Animation` it returns.
///
/// Playback runs through the engine's CSS animations: the keyframes become
/// an `@keyframes` rule and the element gets `animation-*` properties, so
/// the same renderer draws both.
final class AnimationApi {
  AnimationApi(this.ctx, this.targets, this.exceptions, this.cssom);

  final DomContext ctx;
  final EventTargets targets;
  final DomExceptionApi exceptions;
  final CssomApi cssom;

  late final JsObject animationProto;
  late final JsObject effectProto;
  final Map<int, List<JsAnimation>> _byNode = {};
  var _counter = 0;

  Interpreter get vm => ctx.vm;
  DocumentArena get arena => ctx.arena;

  double get _now => ctx.now?.call() ?? 0;

  static const _animationProperties = {
    'animation-name',
    'animation-duration',
    'animation-delay',
    'animation-iteration-count',
    'animation-direction',
    'animation-fill-mode',
    'animation-timing-function',
    'animation-play-state',
    'animation',
  };

  JsAnimation _self(Object? value) {
    if (value is JsAnimation) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  // ───────────── building ─────────────

  AnimationTiming _timing(Object? options, JsAnimation Function() owner) {
    final timing = AnimationTiming();
    switch (options) {
      case final num duration:
        timing.duration = duration.toDouble();
      case final JsObject object:
        _readTiming(timing, object);
    }
    return timing;
  }

  void _readTiming(AnimationTiming timing, JsObject object) {
    double number(String name, double fallback) {
      final value = vm.getProp(object, name);
      if (identical(value, undefined)) return fallback;
      if (value == 'Infinity') return double.infinity;
      final parsed = vm.toNumber(value).toDouble();
      return switch (parsed.isNaN) {
        true => fallback,
        false => parsed,
      };
    }

    String text(String name, String fallback) {
      final value = vm.getProp(object, name);
      if (identical(value, undefined)) return fallback;
      return vm.toStringValue(value);
    }

    final duration = vm.getProp(object, 'duration');
    timing
      ..duration = switch (duration) {
        final num value => value.toDouble(),
        _ => timing.duration,
      }
      ..delay = number('delay', timing.delay)
      ..endDelay = number('endDelay', timing.endDelay)
      ..iterations = number('iterations', timing.iterations)
      ..direction = text('direction', timing.direction)
      ..easing = text('easing', timing.easing);
    final fill = text('fill', timing.fill);
    timing.fill = switch (fill) {
      'auto' => 'none',
      _ => fill,
    };
  }

  /// The keyframes as `{property: value, offset: ...}` maps.
  List<Map<String, String>> _frames(Object? input) {
    final frames = <Map<String, String>>[];
    if (input is JsArray) {
      for (final item in input.list) {
        if (item is! JsObject) continue;
        final frame = <String, String>{};
        for (final key in item.ownKeys()) {
          frame[key] = vm.toStringValue(vm.getProp(item, key));
        }
        frames.add(frame);
      }
    } else if (input is JsObject) {
      var count = 0;
      final lists = <String, List<Object?>>{};
      for (final key in input.ownKeys()) {
        final value = vm.getProp(input, key);
        final list = switch (value) {
          final JsArray array => array.list,
          _ => [value],
        };
        lists[key] = list;
        if (list.length > count) count = list.length;
      }
      for (var index = 0; index < count; index++) {
        final frame = <String, String>{};
        lists.forEach((key, values) {
          if (index < values.length) {
            frame[key] = vm.toStringValue(values[index]);
          }
        });
        if (count > 1) {
          frame.putIfAbsent('offset', () => '${index / (count - 1)}');
        }
        frames.add(frame);
      }
    }
    return frames;
  }

  String _keyframesCss(String name, List<Map<String, String>> frames) {
    final offsets = <double?>[
      for (final frame in frames) double.tryParse(frame['offset'] ?? ''),
    ];
    if (offsets.isNotEmpty) {
      offsets[0] ??= 0;
      offsets[offsets.length - 1] ??= 1;
      var index = 0;
      while (index < offsets.length) {
        if (offsets[index] != null) {
          index++;
          continue;
        }
        final before = offsets[index - 1] ?? 0;
        var after = index;
        while (offsets[after] == null) {
          after++;
        }
        final end = offsets[after] ?? 1;
        final span = after - (index - 1);
        for (var step = index; step < after; step++) {
          offsets[step] = before + (end - before) * (step - index + 1) / span;
        }
        index = after;
      }
    }
    final buffer = StringBuffer('@keyframes $name {');
    for (var index = 0; index < frames.length; index++) {
      final percent = ((offsets[index] ?? 0) * 100);
      buffer.write(' ${_trim(percent)}% {');
      frames[index].forEach((key, value) {
        if (key == 'offset' || key == 'composite') return;
        if (key == 'easing') {
          buffer.write(' animation-timing-function: $value;');
          return;
        }
        buffer.write(' ${kebabCase(key)}: $value;');
      });
      buffer.write(' }');
    }
    buffer.write(' }');
    return buffer.toString();
  }

  String _trim(double value) => switch (value == value.roundToDouble()) {
    true => '${value.round()}',
    false => value.toStringAsFixed(3),
  };

  JsAnimation animate(int node, Object? keyframes, Object? options) {
    final frames = _frames(keyframes);
    final name = 'fluffy-anim-${++_counter}';
    final timing = _timing(options, () => throw StateError('unused'));
    final animation = JsAnimation(animationProto, node, name, timing);
    animation.frames.addAll(frames);
    if (options is JsObject) {
      final id = vm.getProp(options, 'id');
      if (!identical(id, undefined)) animation.id = vm.toStringValue(id);
    }
    cssom.internalRules.add(_keyframesCss(name, frames));
    _newFinished(animation);
    _byNode.putIfAbsent(node, () => []).add(animation);
    _play(animation);
    return animation;
  }

  void _newFinished(JsAnimation animation) {
    final promise = vm.newPromise();
    animation
      ..finished = promise
      ..resolveFinished = ((value) => vm.resolvePromise(promise, value))
      ..rejectFinished = ((reason) => vm.rejectPromise(promise, reason));
  }

  // ───────────── playback ─────────────

  double _currentTime(JsAnimation animation) {
    switch (animation.state) {
      case 'running':
        final elapsed = (_now - animation.startedAt) * animation.rate;
        return animation.baseTime + elapsed;
      case 'finished':
        return switch (animation.rate < 0) {
          true => 0,
          false => animation.timing.total,
        };
      default:
        return animation.baseTime;
    }
  }

  void _play(JsAnimation animation) {
    if (animation.state == 'finished' ||
        (animation.state == 'idle' && animation.baseTime == 0)) {
      animation.baseTime = switch (animation.rate < 0) {
        true => animation.timing.total.isFinite ? animation.timing.total : 0,
        false => 0,
      };
      if (animation.state == 'finished' && animation.finished == null) {
        _newFinished(animation);
      }
    }
    animation
      ..state = 'running'
      ..startedAt = _now;
    if (animation.finished == null) _newFinished(animation);
    _schedule(animation);
    _refresh(animation.node);
  }

  void _schedule(JsAnimation animation) {
    final generation = ++animation.generation;
    final total = animation.timing.total;
    if (total.isInfinite || animation.state != 'running') return;
    final remaining =
        switch (animation.rate >= 0) {
          true => total - animation.baseTime,
          false => animation.baseTime,
        } /
        animation.rate.abs();
    ctx.schedule?.call(() {
      if (animation.generation != generation) return;
      _finish(animation);
    }, remaining.ceil().clamp(0, 1 << 30));
  }

  void _finish(JsAnimation animation) {
    animation
      ..baseTime = switch (animation.rate < 0) {
        true => 0,
        false => animation.timing.total.isFinite ? animation.timing.total : 0,
      }
      ..state = 'finished';
    animation.generation++;
    animation.resolveFinished?.call(animation);
    animation.finished = null;
    _refresh(animation.node);
    targets.fire(
      animation,
      'finish',
      eventClass: 'AnimationPlaybackEvent',
      properties: {'currentTime': animation.baseTime, 'timelineTime': _now},
    );
  }

  void _cancel(JsAnimation animation) {
    final wasActive = animation.state != 'idle';
    animation
      ..state = 'idle'
      ..baseTime = 0;
    animation.generation++;
    _byNode[animation.node]?.remove(animation);
    _refresh(animation.node);
    if (wasActive) {
      animation.rejectFinished?.call(
        exceptions.make('AbortError', 'The animation was aborted.'),
      );
      animation.finished = null;
      _newFinished(animation);
      animation.finished?.put('\u0000handled', true);
      targets.fire(
        animation,
        'cancel',
        eventClass: 'AnimationPlaybackEvent',
        properties: {'currentTime': null, 'timelineTime': _now},
      );
    }
  }

  /// Writes the `animation-*` properties of the active animations on [node].
  void _refresh(int node) {
    final active = [
      for (final item in _byNode[node] ?? const <JsAnimation>[])
        if (item.state == 'running' ||
            item.state == 'paused' ||
            (item.state == 'finished' &&
                (item.timing.fill == 'forwards' || item.timing.fill == 'both')))
          item,
    ];
    final kept = readInlineStyle(ctx, node)
        .where(
          (entry) => !_animationProperties.contains(entry.$1.toLowerCase()),
        )
        .toList();
    if (active.isNotEmpty) {
      String list(String Function(JsAnimation) pick) =>
          active.map(pick).join(', ');
      String ms(double value) => '${_trim(value.isFinite ? value : 0)}ms';
      kept.addAll([
        ('animation-name', list((item) => item.keyframeName)),
        ('animation-duration', list((item) => ms(item.timing.duration))),
        ('animation-delay', list((item) => ms(item.timing.delay))),
        (
          'animation-iteration-count',
          list(
            (item) => switch (item.timing.iterations.isInfinite) {
              true => 'infinite',
              false => _trim(item.timing.iterations),
            },
          ),
        ),
        ('animation-direction', list((item) => item.timing.direction)),
        ('animation-fill-mode', list((item) => item.timing.fill)),
        ('animation-timing-function', list((item) => item.timing.easing)),
        (
          'animation-play-state',
          list(
            (item) => switch (item.state) {
              'paused' => 'paused',
              _ => 'running',
            },
          ),
        ),
      ]);
    }
    writeInlineStyle(ctx, node, kept);
  }

  /// Applies the final keyframe of [animation] to the element's inline style.
  void _commit(JsAnimation animation) {
    if (animation.frames.isEmpty) return;
    final last = animation.frames.last;
    final declarations = readInlineStyle(ctx, animation.node);
    last.forEach((key, value) {
      if (key == 'offset' || key == 'easing' || key == 'composite') return;
      final name = kebabCase(key);
      declarations.removeWhere((entry) => entry.$1.toLowerCase() == name);
      declarations.add((name, value));
    });
    writeInlineStyle(ctx, animation.node, declarations);
  }

  // ───────────── installation ─────────────

  void install() {
    animationProto = JsObject(targets.proto)..hidesFromEnumeration = true;
    effectProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'Animation',
      animationProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'Animation': Illegal constructor",
      ),
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'Animation': Illegal constructor",
      ),
    );
    final timeline = vm.newObject();
    vm.accessor(timeline, 'currentTime', (_, _) => _now);
    vm.accessor(ctx.documentProto, 'timeline', (_, _) => timeline);
    vm.method(ctx.elementProto, 'animate', (thisValue, args) {
      final node = ctx.unwrap(thisValue);
      if (node == DocumentArena.noNode) {
        vm.throwError('TypeError', 'Illegal invocation');
      }
      return animate(node, argAt(args, 0), argAt(args, 1));
    }, arity: 2);
    List<Object?> active(Iterable<JsAnimation> source) => [
      for (final item in source)
        if (item.state == 'running' || item.state == 'paused') item,
    ];
    vm.method(ctx.elementProto, 'getAnimations', (thisValue, _) {
      final node = ctx.unwrap(thisValue);
      return vm.newArray(active(_byNode[node] ?? const <JsAnimation>[]));
    });
    vm.method(ctx.documentProto, 'getAnimations', (_, _) {
      return vm.newArray(active(_byNode.values.expand((list) => list)));
    });
    vm.fillOnFirstUse([animationProto], () {
      vm.accessor(animationProto, 'id', (thisValue, _) => _self(thisValue).id, (
        thisValue,
        args,
      ) {
        _self(thisValue).id = vm.toStringValue(argAt(args, 0));
        return undefined;
      });
      vm.accessor(
        animationProto,
        'playState',
        (thisValue, _) => _self(thisValue).state,
      );
      vm.accessor(animationProto, 'replaceState', (_, _) => 'active');
      vm.accessor(animationProto, 'pending', (_, _) => false);
      vm.accessor(animationProto, 'timeline', (_, _) => timeline);
      vm.accessor(animationProto, 'startTime', (thisValue, _) {
        final animation = _self(thisValue);
        return switch (animation.state) {
          'running' =>
            animation.startedAt - animation.baseTime / animation.rate,
          _ => null,
        };
      });
      vm.accessor(animationProto, 'finished', (thisValue, _) {
        final animation = _self(thisValue);
        if (animation.state == 'finished' && animation.finished == null) {
          return vm.promiseResolveValue(animation);
        }
        return animation.finished ?? vm.promiseResolveValue(animation);
      });
      vm.accessor(
        animationProto,
        'ready',
        (thisValue, _) => vm.promiseResolveValue(thisValue),
      );
      vm.accessor(
        animationProto,
        'currentTime',
        (thisValue, _) {
          final animation = _self(thisValue);
          if (animation.state == 'idle') return null;
          return _currentTime(animation);
        },
        (thisValue, args) {
          final animation = _self(thisValue);
          animation.baseTime = vm.toNumber(argAt(args, 0)).toDouble();
          animation.startedAt = _now;
          _schedule(animation);
          return undefined;
        },
      );
      vm.accessor(
        animationProto,
        'playbackRate',
        (thisValue, _) => _self(thisValue).rate,
        (thisValue, args) {
          final animation = _self(thisValue);
          animation.baseTime = _currentTime(animation);
          animation.startedAt = _now;
          animation.rate = vm.toNumber(argAt(args, 0)).toDouble();
          _schedule(animation);
          return undefined;
        },
      );
      vm.accessor(animationProto, 'effect', (thisValue, _) {
        final animation = _self(thisValue);
        return _effect(animation);
      });
      vm.method(animationProto, 'play', (thisValue, _) {
        final animation = _self(thisValue);
        if (animation.state == 'paused') {
          animation
            ..state = 'running'
            ..startedAt = _now;
          _schedule(animation);
          _refresh(animation.node);
        } else if (animation.state != 'running') {
          _byNode.putIfAbsent(animation.node, () => []).add(animation);
          _play(animation);
        }
        return undefined;
      });
      vm.method(animationProto, 'pause', (thisValue, _) {
        final animation = _self(thisValue);
        if (animation.state != 'running') return undefined;
        animation
          ..baseTime = _currentTime(animation)
          ..state = 'paused';
        animation.generation++;
        _refresh(animation.node);
        return undefined;
      });
      vm.method(animationProto, 'finish', (thisValue, _) {
        final animation = _self(thisValue);
        if (animation.timing.total.isInfinite) {
          vm.throwError(
            'InvalidStateError',
            "Failed to execute 'finish' on 'Animation': Cannot finish an animation with an infinite target effect end.",
          );
        }
        if (animation.state != 'finished') _finish(animation);
        return undefined;
      });
      vm.method(animationProto, 'cancel', (thisValue, _) {
        _cancel(_self(thisValue));
        return undefined;
      });
      vm.method(animationProto, 'reverse', (thisValue, _) {
        final animation = _self(thisValue);
        animation
          ..baseTime = _currentTime(animation)
          ..startedAt = _now
          ..rate = -animation.rate;
        if (animation.state == 'finished' || animation.state == 'idle') {
          _byNode.putIfAbsent(animation.node, () => []);
          if (!_byNode[animation.node]!.contains(animation)) {
            _byNode[animation.node]!.add(animation);
          }
          _play(animation);
        } else {
          _schedule(animation);
        }
        return undefined;
      });
      vm.method(animationProto, 'updatePlaybackRate', (thisValue, args) {
        final animation = _self(thisValue);
        animation
          ..baseTime = _currentTime(animation)
          ..startedAt = _now
          ..rate = vm.toNumber(argAt(args, 0)).toDouble();
        _schedule(animation);
        return undefined;
      }, arity: 1);
      vm.method(animationProto, 'persist', (_, _) => undefined);
      vm.method(animationProto, 'commitStyles', (thisValue, _) {
        _commit(_self(thisValue));
        return undefined;
      });
      animationProto.put('@@toStringTag', 'Animation');
    });
  }

  JsObject _effect(JsAnimation animation) {
    final effect = JsObject(effectProto);
    vm.method(effect, 'getTiming', (_, _) => _timingObject(animation));
    vm.method(effect, 'getComputedTiming', (_, _) {
      final timing = _timingObject(animation);
      timing
        ..put('endTime', animation.timing.total)
        ..put(
          'activeDuration',
          animation.timing.duration * animation.timing.iterations,
        )
        ..put('currentIteration', 0)
        ..put('progress', null);
      return timing;
    });
    vm.method(effect, 'updateTiming', (_, args) {
      final options = argAt(args, 0);
      if (options is JsObject) _readTiming(animation.timing, options);
      _schedule(animation);
      _refresh(animation.node);
      return undefined;
    });
    vm.method(
      effect,
      'getKeyframes',
      (_, _) => vm.newArray([
        for (final frame in animation.frames)
          vm.newObject()..let((object) => frame.forEach(object.put)),
      ]),
    );
    vm.accessor(effect, 'target', (_, _) => ctx.wrap(animation.node));
    return effect;
  }

  JsObject _timingObject(JsAnimation animation) {
    final timing = animation.timing;
    return vm.newObject()
      ..put('delay', timing.delay)
      ..put('endDelay', timing.endDelay)
      ..put('fill', switch (timing.fill) {
        'none' => 'none',
        final value => value,
      })
      ..put('iterationStart', 0)
      ..put('iterations', timing.iterations)
      ..put('duration', timing.duration)
      ..put('direction', timing.direction)
      ..put('easing', timing.easing);
  }
}

extension on JsObject {
  void let(void Function(JsObject object) action) => action(this);
}
