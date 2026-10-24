import 'dart:typed_data';

import 'package:fluffy_js/src/vm/global_object.dart';

/// What kind of function a template compiles.
enum FunctionKindCode {
  normal,
  arrow,
  method,
  getter,
  setter,
  constructor,
  script,
}

/// How a closure finds one captured variable when it is created.
final class CaptureDescriptor {
  const CaptureDescriptor({required this.fromParentLocal, required this.index});

  /// `true` if the cell is in the creating frame's local slot [index];
  /// otherwise it is the creating closure's upvalue [index].
  final bool fromParentLocal;
  final int index;
}

/// Compiled code for one function.
final class FunctionTemplate {
  FunctionTemplate({
    required this.name,
    required this.code,
    required this.constants,
    required this.functions,
    required this.paramCount,
    required this.localCount,
    required this.maxStack,
    required this.captures,
    required this.kind,
    required this.isAsync,
    required this.isGenerator,
    required this.usesArguments,
    required this.restIndex,
    required this.lines,
    required this.source,
    int? length,
  }) : length = length ?? paramCount;

  final String name;
  final Int32List code;
  final List<Object?> constants;
  final List<FunctionTemplate> functions;

  /// Slots 0..paramCount-1 hold arguments on entry.
  final int paramCount;

  /// What `Function.prototype.length` reports: parameters before the first
  /// default or rest parameter.
  final int length;
  final int localCount;
  final int maxStack;
  final List<CaptureDescriptor> captures;
  final FunctionKindCode kind;
  final bool isAsync;
  final bool isGenerator;
  final bool usesArguments;

  /// Slot receiving the rest array, or `-1`.
  final int restIndex;

  /// `(ip, line)` pairs, ascending by ip, for error messages.
  final Int32List lines;

  /// The function's source text, for `toString`.
  final String source;

  /// Global slots found so far, by the constant index of the name.
  late final List<GlobalSlot?> globalSlots = List<GlobalSlot?>.filled(
    constants.length,
    null,
  );

  /// The strings array of each tagged template site, by constant index, so
  /// one site hands its tag the same object every time.
  final Map<int, Object?> templateObjects = {};

  int lineAt(int ip) {
    var line = 0;
    for (var index = 0; index + 1 < lines.length; index += 2) {
      if (lines[index] > ip) break;
      line = lines[index + 1];
    }
    return line;
  }
}
