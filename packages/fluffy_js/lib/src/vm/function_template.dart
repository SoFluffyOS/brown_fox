import 'dart:typed_data';

import 'package:fluffy_js/src/vm/global_object.dart';
import 'package:fluffy_js/src/vm/property_cache.dart';
import 'package:fluffy_js/src/vm/shape.dart';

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

/// How closures find the variables they capture: one code per capture, as
/// the resolver numbers them, `(index << 1) | fromParentLocal`. With the bit
/// set the cell is in the creating frame's local slot `index`; otherwise it
/// is the creating closure's upvalue `index`.
extension CaptureCode on int {
  bool get capturesParentLocal => this & 1 == 1;

  int get captureIndex => this >> 1;
}

/// Work a template defers until its function is first called, such as parsing
/// and compiling a body the parser skipped.
abstract interface class PendingCode {
  /// Fills [template] with its code.
  void compileInto(FunctionTemplate template);
}

final Int32List _noCode = Int32List(0);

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
    required this.strict,
    required String sourceBase,
    required int sourceStart,
    required int sourceEnd,
    int? length,
    int siteCount = 0,
  }) : length = length ?? paramCount,
       caches = List<PropertyCache?>.filled(siteCount, null),
       _sourceBase = sourceBase,
       _sourceStart = sourceStart,
       _sourceEnd = sourceEnd {
    refreshFlags();
  }

  /// A template whose code [pending] produces on the first call. What a
  /// caller needs before that, such as arity and captures, is known.
  FunctionTemplate.pending({
    required this.name,
    required this.paramCount,
    required this.length,
    required this.captures,
    required this.kind,
    required this.isAsync,
    required this.isGenerator,
    required this.strict,
    required String sourceBase,
    required int sourceStart,
    required int sourceEnd,
    required PendingCode pending,
  }) : _sourceBase = sourceBase,
       _sourceStart = sourceStart,
       _sourceEnd = sourceEnd,
       _pending = pending,
       code = _noCode,
       constants = const [],
       functions = const [],
       localCount = 0,
       maxStack = 0,
       usesArguments = false,
       restIndex = -1,
       lines = _noCode,
       caches = const [] {
    refreshFlags();
  }

  /// A template that runs [origin]'s code with property caches, global slots
  /// and template objects of its own, so one compiled script can serve
  /// several realms. A body [origin] has not compiled yet is compiled there
  /// on the first call, once for every copy.
  FunctionTemplate._sharing(FunctionTemplate origin)
    : _origin = origin,
      name = origin.name,
      paramCount = origin.paramCount,
      length = origin.length,
      captures = origin.captures,
      kind = origin.kind,
      isAsync = origin.isAsync,
      isGenerator = origin.isGenerator,
      strict = origin.strict,
      _sourceBase = origin._sourceBase,
      _sourceStart = origin._sourceStart,
      _sourceEnd = origin._sourceEnd,
      code = _noCode,
      constants = const [],
      functions = const [],
      localCount = 0,
      maxStack = 0,
      usesArguments = false,
      restIndex = -1,
      lines = _noCode,
      caches = const [] {
    if (origin.isPending) {
      _pending = _SharedCode(origin);
      refreshFlags();
      return;
    }
    _share(origin);
  }

  final String name;
  Int32List code;
  List<Object?> constants;
  List<FunctionTemplate> functions;

  /// Slots 0..paramCount-1 hold arguments on entry.
  final int paramCount;

  /// What `Function.prototype.length` reports: parameters before the first
  /// default or rest parameter.
  final int length;
  int localCount;
  int maxStack;
  final Int32List captures;
  final FunctionKindCode kind;
  final bool isAsync;
  final bool isGenerator;

  /// Whether the function runs in strict mode. A function compiled on its
  /// first call learns it from its body's own directive then.
  bool strict;
  bool usesArguments;

  /// Slot receiving the rest array, or `-1`.
  int restIndex;

  /// Whether a call can run this function in the interpreter loop: it is not
  /// async, a generator or a class constructor.
  bool runsInline = false;

  /// Whether a call needs nothing beyond clearing the locals: no `arguments`
  /// object and no rest parameter.
  bool plainEntry = false;

  /// Whether `this` is the global object when a call passes `undefined`.
  bool sloppyThis = false;

  /// Stack slots a call needs above its base, with a margin.
  int frameSize = 0;

  /// Recomputes the flags derived from the fields that compiling fills in.
  void refreshFlags() {
    runsInline =
        !isAsync && !isGenerator && kind != FunctionKindCode.constructor;
    plainEntry = !usesArguments && restIndex < 0;
    sloppyThis = kind == FunctionKindCode.normal && !strict;
    frameSize = localCount + maxStack + 16;
  }

  /// `(ip, line)` pairs, ascending by ip, for error messages.
  Int32List lines;

  /// What each property access site in the code remembered, by the site
  /// number its instruction carries. Filled in as the code runs, starting
  /// from the [seeds] of the template this one copies.
  List<PropertyCache?> caches;

  /// The template this one is a realm copy of, which keeps what its copies
  /// learn for the next copy.
  FunctionTemplate? _origin;

  /// What the realm copies of this template learned at each property site
  /// that holds in any realm: an own property of a shape, or a property an
  /// object literal adds to one. Shapes are shared by every realm of the
  /// isolate, so a copy starts its [caches] from these, and a seed that does
  /// not fit the objects a site meets costs one ordinary miss. `null` until
  /// a copy learns something.
  List<PropertyCache?>? seeds;

  /// How many [seeds] are set.
  int seedCount = 0;

  /// Keeps [shape]'s own property at [slot] as what the next copy's [site]
  /// starts with, unless the site has a seed already.
  void seedOwn(int site, Shape shape, int slot) {
    if (_seedsFor(site) case final seeds?) {
      seeds[site] = PropertyCache.seed()..rememberOwn(shape, slot);
    }
  }

  /// Keeps an object literal's addition of a property to [before], giving
  /// [after], as what the next copy's [site] starts with.
  void seedDefine(int site, Shape before, Shape after) {
    if (_seedsFor(site) case final seeds?) {
      seeds[site] = PropertyCache.seed()..rememberAdd(before, after, null);
    }
  }

  /// The origin's seeds, when [site] has none yet and counts it as set.
  List<PropertyCache?>? _seedsFor(int site) {
    final origin = _origin;
    if (origin == null) return null;
    final seeds = origin.seeds ??= List<PropertyCache?>.filled(
      caches.length,
      null,
    );
    if (site >= seeds.length || seeds[site] != null) return null;
    origin.seedCount++;
    return seeds;
  }

  final String _sourceBase;
  final int _sourceStart;
  final int _sourceEnd;
  PendingCode? _pending;

  /// The whole source the function was compiled from.
  String get sourceText => _sourceBase;

  /// Where the function's text starts and ends in the script's source.
  int get sourceStart => _sourceStart;

  int get sourceEnd => _sourceEnd;

  /// The function's source text, for `toString`.
  String get source =>
      switch (_sourceEnd > _sourceStart && _sourceEnd <= _sourceBase.length) {
        true => _sourceBase.substring(_sourceStart, _sourceEnd),
        false => '',
      };

  /// Whether the code still has to be produced before the first call.
  bool get isPending => _pending != null;

  /// How many pending templates have been compiled in this isolate. A
  /// compiled tree grows only when this moves, so a cache measures its
  /// entries again only then.
  static int compilations = 0;

  /// Produces the code of a pending template. A failure leaves it pending.
  void ensureCompiled() {
    final pending = _pending;
    if (pending == null) return;
    _pending = null;
    try {
      pending.compileInto(this);
    } catch (_) {
      _pending = pending;
      rethrow;
    }
    compilations++;
  }

  /// Takes the code of [built], the same function compiled elsewhere ahead
  /// of its first call, unless this template has its code already. Returns
  /// whether it took it.
  bool takeAhead(FunctionTemplate built) {
    if (_pending == null || built.isPending) return false;
    _pending = null;
    adopt(built);
    compilations++;
    return true;
  }

  /// Takes the compiled parts of [built], which describes the same function.
  void adopt(FunctionTemplate built) {
    code = built.code;
    constants = built.constants;
    functions = built.functions;
    localCount = built.localCount;
    maxStack = built.maxStack;
    usesArguments = built.usesArguments;
    restIndex = built.restIndex;
    lines = built.lines;
    caches = built.caches;
    strict = built.strict;
    refreshFlags();
  }

  /// A copy for another realm that shares this template's code. See
  /// [FunctionTemplate._sharing].
  FunctionTemplate toRealmCopy() => FunctionTemplate._sharing(this);

  void _share(FunctionTemplate origin) {
    code = origin.code;
    constants = origin.constants;
    functions = [for (final inner in origin.functions) inner.toRealmCopy()];
    localCount = origin.localCount;
    maxStack = origin.maxStack;
    usesArguments = origin.usesArguments;
    restIndex = origin.restIndex;
    lines = origin.lines;
    caches = switch (origin.seeds) {
      final known? when known.length == origin.caches.length =>
        List<PropertyCache?>.of(known, growable: false),
      _ => List<PropertyCache?>.filled(origin.caches.length, null),
    };
    strict = origin.strict;
    refreshFlags();
  }

  /// Roughly how many bytes the compiled code of this template and the
  /// functions inside it hold.
  int get compiledBytes {
    var bytes = 96 + (code.length + lines.length + captures.length) * 4;
    bytes += (constants.length + caches.length) * 8 + seedCount * 48;
    for (final constant in constants) {
      if (constant is String) bytes += constant.length * 2;
    }
    for (final inner in functions) {
      bytes += inner.compiledBytes;
    }
    return bytes;
  }

  /// Global slots found so far, by the constant index of the name.
  late final List<GlobalSlot?> globalSlots = List<GlobalSlot?>.filled(
    constants.length,
    null,
  );

  /// The strings array of each tagged template site, by constant index, so
  /// one site hands its tag the same object every time.
  late final Map<int, Object?> templateObjects = {};

  int lineAt(int ip) {
    var line = 0;
    for (var index = 0; index + 1 < lines.length; index += 2) {
      if (lines[index] > ip) break;
      line = lines[index + 1];
    }
    return line;
  }
}

/// Compiles the origin of a shared template and hands the copy its code.
final class _SharedCode implements PendingCode {
  _SharedCode(this._origin);

  final FunctionTemplate _origin;

  @override
  void compileInto(FunctionTemplate template) {
    _origin.ensureCompiled();
    template._share(_origin);
  }
}
