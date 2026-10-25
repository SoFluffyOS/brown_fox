import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/elements/element_api_base.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/url_parts.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// What a media element knows that has no attribute.
final class _Playback {
  _Playback({required this.muted});

  bool paused = true;
  bool muted;
  double volume = 1;
  double currentTime = 0;
  double playbackRate = 1;
  double defaultPlaybackRate = 1;
}

/// `HTMLMediaElement` under `HTMLVideoElement` and `HTMLAudioElement`. The
/// engine plays no media, so an element reports no data and `play()`
/// rejects the way a browser does when no source is supported, while the
/// properties, constants and events scripts look for are there.
final class MediaApi extends ElementApiBase {
  MediaApi(super.ctx, super.state, this.targets, this.dispatch);

  final EventTargets targets;

  /// Delivers a script event along its path.
  final void Function(JsEvent event, int target) dispatch;

  final Map<int, _Playback> _playback = {};
  late final JsObject _timeRangesProto;
  late final JsObject _trackListProto;

  late final int _mutedAtom = atom('muted');
  late final int _posterAtom = atom('poster');

  static const _constants = {
    'NETWORK_EMPTY': 0,
    'NETWORK_IDLE': 1,
    'NETWORK_LOADING': 2,
    'NETWORK_NO_SOURCE': 3,
    'HAVE_NOTHING': 0,
    'HAVE_METADATA': 1,
    'HAVE_CURRENT_DATA': 2,
    'HAVE_FUTURE_DATA': 3,
    'HAVE_ENOUGH_DATA': 4,
  };

  static const _playable = {
    'video/mp4',
    'video/webm',
    'video/ogg',
    'audio/mpeg',
    'audio/mp3',
    'audio/mp4',
    'audio/aac',
    'audio/ogg',
    'audio/wav',
    'audio/wave',
    'audio/webm',
    'audio/flac',
  };

  _Playback _state(int node) => _playback[node] ??= _Playback(
    muted: arena.hasAttribute(node, _mutedAtom),
  );

  void install() {
    final media = JsObject(ctx.htmlElementProto)..hidesFromEnumeration = true;
    final constructor = vm.defineConstructor(
      'HTMLMediaElement',
      media,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    for (final entry in _constants.entries) {
      constructor.put(entry.key, entry.value);
      media.put(entry.key, entry.value);
    }
    for (final tag in const ['video', 'audio']) {
      protoOf(tag)?.proto = media;
    }
    _timeRanges();
    _trackList();
    vm.fillOnFirstUse([media], () => _members(media));
    if (protoOf('video') case final video?) {
      vm.fillOnFirstUse([video], () => _video(video));
    }
  }

  void _timeRanges() {
    _timeRangesProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'TimeRanges',
      _timeRangesProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.fillOnFirstUse([_timeRangesProto], () {
      vm.accessor(_timeRangesProto, 'length', (_, _) => 0);
      for (final name in const ['start', 'end']) {
        vm.method(_timeRangesProto, name, (_, args) {
          final index = vm.toInteger(argAt(args, 0));
          vm.throwDomError(
            'IndexSizeError',
            "Failed to execute '$name' on 'TimeRanges': The index provided "
                '($index) is greater than or equal to the maximum bound (0).',
          );
        }, arity: 1);
      }
    });
  }

  void _trackList() {
    _trackListProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'TextTrackList',
      _trackListProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.fillOnFirstUse([_trackListProto], () {
      vm.accessor(_trackListProto, 'length', (_, _) => 0);
      vm.method(_trackListProto, 'getTrackById', (_, _) => null, arity: 1);
      final arrayIterator = vm.arrayProto.lookup('@@iterator');
      vm.method(_trackListProto, '@@iterator', (_, _) {
        if (arrayIterator is! JsFunction) return undefined;
        return vm.callFunction(arrayIterator, vm.newArray(), const []);
      });
    });
  }

  bool _hasSource(int node) {
    if (arena.attribute(node, Atoms.srcAttr)?.isNotEmpty ?? false) return true;
    for (final child in ctx.elementsUnder(node)) {
      if (arena.tagAtom[child] == Atoms.source) return true;
    }
    return false;
  }

  void _fire(int node, String type) {
    dispatch(targets.make(type), node);
  }

  void _members(JsObject proto) {
    vm.accessor(proto, 'paused', (thisValue, _) {
      return _state(self(thisValue)).paused;
    });
    vm.accessor(
      proto,
      'muted',
      (thisValue, _) => _state(self(thisValue)).muted,
      (thisValue, args) {
        final node = self(thisValue);
        final playback = _state(node);
        final muted = vm.toBoolean(arg(args, 0));
        if (playback.muted == muted) return undefined;
        playback.muted = muted;
        _fire(node, 'volumechange');
        return undefined;
      },
    );
    reflectBoolean(proto, 'defaultMuted', 'muted');
    for (final (property, attribute) in const [
      ('autoplay', 'autoplay'),
      ('controls', 'controls'),
      ('loop', 'loop'),
    ]) {
      reflectBoolean(proto, property, attribute);
    }
    reflectString(proto, 'crossOrigin', 'crossorigin');
    reflectKeyword(
      proto,
      'preload',
      'preload',
      const {'none', 'metadata', 'auto'},
      missing: 'metadata',
      invalid: 'auto',
    );
    vm.accessor(
      proto,
      'volume',
      (thisValue, _) => _state(self(thisValue)).volume,
      (thisValue, args) {
        final node = self(thisValue);
        final volume = vm.toNumber(arg(args, 0)).toDouble();
        if (volume.isNaN || volume < 0 || volume > 1) {
          vm.throwDomError(
            'IndexSizeError',
            "Failed to set the 'volume' property on 'HTMLMediaElement': The "
                'volume provided (${vm.toStringValue(arg(args, 0))}) is '
                'outside the range [0, 1].',
          );
        }
        _state(node).volume = volume;
        _fire(node, 'volumechange');
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'currentTime',
      (thisValue, _) => _state(self(thisValue)).currentTime,
      (thisValue, args) {
        final time = vm.toNumber(arg(args, 0)).toDouble();
        final usable = time.isFinite && time >= 0;
        if (usable) _state(self(thisValue)).currentTime = time;
        return undefined;
      },
    );
    for (final name in const ['playbackRate', 'defaultPlaybackRate']) {
      vm.accessor(
        proto,
        name,
        (thisValue, _) => switch (name) {
          'playbackRate' => _state(self(thisValue)).playbackRate,
          _ => _state(self(thisValue)).defaultPlaybackRate,
        },
        (thisValue, args) {
          final rate = vm.toNumber(arg(args, 0)).toDouble();
          final playback = _state(self(thisValue));
          switch (name) {
            case 'playbackRate':
              playback.playbackRate = rate;
            default:
              playback.defaultPlaybackRate = rate;
          }
          return undefined;
        },
      );
    }
    vm.accessor(proto, 'duration', (_, _) => double.nan);
    vm.accessor(proto, 'readyState', (_, _) => 0);
    vm.accessor(proto, 'networkState', (thisValue, _) {
      return switch (_hasSource(self(thisValue))) {
        true => 3,
        false => 0,
      };
    });
    vm.accessor(proto, 'currentSrc', (_, _) => '');
    vm.accessor(proto, 'ended', (_, _) => false);
    vm.accessor(proto, 'seeking', (_, _) => false);
    vm.accessor(proto, 'error', (_, _) => null);
    vm.accessor(proto, 'srcObject', (_, _) => null, (_, _) => undefined);
    for (final name in const ['buffered', 'played', 'seekable']) {
      vm.accessor(proto, name, (_, _) => JsObject(_timeRangesProto));
    }
    final tracks = <int, JsObject>{};
    vm.accessor(proto, 'textTracks', (thisValue, _) {
      return tracks[self(thisValue)] ??= JsObject(_trackListProto);
    });
    vm.method(proto, 'canPlayType', (_, args) {
      final type = vm.toStringValue(argAt(args, 0)).toLowerCase();
      final base = type.split(';').first.trim();
      if (!_playable.contains(base)) return '';
      return switch (type.contains('codecs=')) {
        true => 'probably',
        false => 'maybe',
      };
    }, arity: 1);
    vm.method(proto, 'load', (thisValue, _) {
      final node = self(thisValue);
      final playback = _state(node);
      playback.currentTime = 0;
      if (!playback.paused) {
        playback.paused = true;
        _fire(node, 'pause');
      }
      _fire(node, 'emptied');
      return undefined;
    });
    vm.method(proto, 'pause', (thisValue, _) {
      final node = self(thisValue);
      final playback = _state(node);
      if (playback.paused) return undefined;
      playback.paused = true;
      _fire(node, 'pause');
      return undefined;
    });
    vm.method(proto, 'play', (thisValue, _) {
      self(thisValue);
      final promise = vm.newPromise();
      final error = vm.domErrorFactory?.call(
        'NotSupportedError',
        'The element has no supported sources.',
      );
      vm.rejectPromise(promise, error);
      return promise;
    });
    vm.method(proto, 'addTextTrack', (_, _) => JsObject(vm.objectProto));
    vm.accessor(
      proto,
      'src',
      (thisValue, _) {
        final raw = arena.attribute(self(thisValue), Atoms.srcAttr) ?? '';
        if (raw.isEmpty) return raw;
        return UrlParts.resolve(ctx.baseUrl, raw);
      },
      (thisValue, args) {
        arena.setAttribute(
          self(thisValue),
          Atoms.srcAttr,
          vm.toStringValue(arg(args, 0)),
        );
        ctx.changed();
        return undefined;
      },
    );
  }

  void _video(JsObject proto) {
    vm.accessor(proto, 'videoWidth', (_, _) => 0);
    vm.accessor(proto, 'videoHeight', (_, _) => 0);
    vm.accessor(
      proto,
      'poster',
      (thisValue, _) {
        final raw = arena.attribute(self(thisValue), _posterAtom) ?? '';
        if (raw.isEmpty) return raw;
        return UrlParts.resolve(ctx.baseUrl, raw);
      },
      (thisValue, args) {
        arena.setAttribute(
          self(thisValue),
          _posterAtom,
          vm.toStringValue(arg(args, 0)),
        );
        ctx.changed();
        return undefined;
      },
    );
    reflectBoolean(proto, 'playsInline', 'playsinline');
    vm.method(proto, 'requestPictureInPicture', (_, _) {
      final promise = vm.newPromise();
      vm.rejectPromise(
        promise,
        vm.domErrorFactory?.call(
          'InvalidStateError',
          'Metadata for the video element are not loaded yet.',
        ),
      );
      return promise;
    });
  }
}
