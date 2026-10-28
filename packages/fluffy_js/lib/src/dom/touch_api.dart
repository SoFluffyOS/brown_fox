import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/cssom_api.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A `Touch`: one finger, fixed when it is made.
final class JsTouch extends JsObject {
  JsTouch(
    super.proto, {
    required this.identifier,
    required this.target,
    this.clientX = 0,
    this.clientY = 0,
    this.pageX = 0,
    this.pageY = 0,
    this.screenX = 0,
    this.screenY = 0,
    this.radiusX = 0,
    this.radiusY = 0,
    this.rotationAngle = 0,
    this.force = 0,
  });

  final int identifier;
  final Object? target;
  final double clientX;
  final double clientY;
  final double pageX;
  final double pageY;
  final double screenX;
  final double screenY;
  final double radiusX;
  final double radiusY;
  final double rotationAngle;
  final double force;

  @override
  String get className => 'Touch';
}

/// `Touch`, `TouchList` and the lists a `TouchEvent` carries.
final class TouchApi {
  TouchApi(this.ctx);

  final DomContext ctx;

  late final JsObject _touchProto;
  late final JsObject _listProto;

  Interpreter get vm => ctx.vm;

  void install() {
    _touchProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    _listProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'Touch',
      _touchProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'Touch': Please use the 'new' operator, this "
            'DOM object constructor cannot be called as a function.',
      ),
      (args, _) => _construct(args),
      arity: 1,
    );
    vm.defineConstructor(
      'TouchList',
      _listProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'TouchList': Illegal constructor",
      ),
    );
    vm.fillOnFirstUse([_touchProto], _fillTouch);
    vm.fillOnFirstUse([_listProto], _fillList);
  }

  void _fillTouch() {
    JsTouch self(Object? value) {
      if (value is JsTouch) return value;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    void number(String name, double Function(JsTouch touch) read) {
      vm.accessor(_touchProto, name, (thisValue, _) => read(self(thisValue)));
    }

    vm.accessor(
      _touchProto,
      'identifier',
      (thisValue, _) => self(thisValue).identifier,
    );
    vm.accessor(
      _touchProto,
      'target',
      (thisValue, _) => self(thisValue).target,
    );
    number('screenX', (touch) => touch.screenX);
    number('screenY', (touch) => touch.screenY);
    number('clientX', (touch) => touch.clientX);
    number('clientY', (touch) => touch.clientY);
    number('pageX', (touch) => touch.pageX);
    number('pageY', (touch) => touch.pageY);
    number('radiusX', (touch) => touch.radiusX);
    number('radiusY', (touch) => touch.radiusY);
    number('rotationAngle', (touch) => touch.rotationAngle);
    number('force', (touch) => touch.force);
  }

  void _fillList() {
    List<Object?> itemsOf(Object? value) => switch (value) {
      final JsLiveList list => list.items(),
      _ => vm.throwError('TypeError', 'Illegal invocation'),
    };
    vm.accessor(
      _listProto,
      'length',
      (thisValue, _) => itemsOf(thisValue).length,
    );
    vm.method(_listProto, 'item', (thisValue, args) {
      final items = itemsOf(thisValue);
      if (args.isEmpty) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'item' on 'TouchList': 1 argument required, "
              'but only 0 present.',
        );
      }
      final index = vm.toInteger(args[0]);
      if (index < 0 || index >= items.length) return null;
      return items[index];
    }, arity: 1);
    final arrayIterator = vm.arrayProto.lookup('@@iterator');
    vm.method(_listProto, '@@iterator', (thisValue, _) {
      if (arrayIterator is! JsFunction) return undefined;
      return vm.callFunction(
        arrayIterator,
        vm.newArray(List.of(itemsOf(thisValue))),
        const [],
      );
    });
  }

  /// Whether [value] is something a `Touch` can target: an element,
  /// the document or the window.
  bool _isTarget(Object? value) =>
      identical(value, vm.globalObject) ||
      (value is JsObject && ctx.unwrap(value) != DocumentArena.noNode);

  JsTouch _construct(List<Object?> args) {
    if (args.isEmpty) {
      vm.throwError(
        'TypeError',
        "Failed to construct 'Touch': 1 argument required, but only 0 "
            'present.',
      );
    }
    final init = args[0];
    if (init is! JsObject) {
      vm.throwError(
        'TypeError',
        "Failed to construct 'Touch': The provided value is not of type "
            "'TouchInit'.",
      );
    }
    Object? read(String name) {
      final value = vm.getProp(init, name);
      if (value == undefined) {
        vm.throwError(
          'TypeError',
          "Failed to construct 'Touch': Failed to read the '$name' property "
              "from 'TouchInit': Required member is undefined.",
        );
      }
      return value;
    }

    final identifier = read('identifier');
    final target = read('target');
    if (!_isTarget(target)) {
      vm.throwError(
        'TypeError',
        "Failed to construct 'Touch': Failed to read the 'target' property "
            "from 'TouchInit': Failed to convert value to 'EventTarget'.",
      );
    }
    double number(String name) => switch (vm.getProp(init, name)) {
      undefined => 0.0,
      final value => vm.toNumber(value).toDouble(),
    };
    return JsTouch(
      _touchProto,
      identifier: vm.toInteger(identifier),
      target: target,
      clientX: number('clientX'),
      clientY: number('clientY'),
      pageX: number('pageX'),
      pageY: number('pageY'),
      screenX: number('screenX'),
      screenY: number('screenY'),
      radiusX: number('radiusX'),
      radiusY: number('radiusY'),
      rotationAngle: number('rotationAngle'),
      force: number('force'),
    );
  }

  /// A `TouchList` of [touches].
  JsLiveList list(List<JsTouch> touches) =>
      JsLiveList(_listProto, () => touches, 'TouchList');

  /// The `TouchList` for the member [member] of a `TouchEventInit`: an
  /// array or another list of `Touch` objects.
  JsLiveList fromInit(Object? value, String member) {
    String fail(String detail) =>
        "Failed to construct 'TouchEvent': Failed to read the '$member' "
        "property from 'TouchEventInit': $detail";
    final items = switch (value) {
      final JsLiveList given => given.items(),
      final JsArray array => array.list,
      _ => vm.throwError(
        'TypeError',
        fail('The provided value cannot be converted to a sequence.'),
      ),
    };
    final touches = <JsTouch>[];
    for (final item in items) {
      if (item is! JsTouch) {
        vm.throwError('TypeError', fail("Failed to convert value to 'Touch'."));
      }
      touches.add(item);
    }
    return list(touches);
  }

  /// The three lists of a touch [source] as script objects, with each
  /// finger's page position taken from [scrollY].
  (JsLiveList, JsLiveList, JsLiveList) fill(TouchLists source, double scrollY) {
    final made = <TouchPoint, JsTouch>{};
    JsTouch touch(TouchPoint point) => made.putIfAbsent(
      point,
      () => JsTouch(
        _touchProto,
        identifier: point.id,
        target: ctx.wrap(point.target),
        clientX: point.clientX,
        clientY: point.clientY,
        pageX: point.clientX,
        pageY: point.clientY + scrollY,
        screenX: point.clientX,
        screenY: point.clientY,
        radiusX: point.radiusX,
        radiusY: point.radiusY,
        rotationAngle: point.rotationAngle,
        force: point.force,
      ),
    );
    JsLiveList of(List<TouchPoint> points) =>
        list([for (final point in points) touch(point)]);
    return (
      of(source.touches),
      of(source.targetTouches),
      of(source.changedTouches),
    );
  }
}
