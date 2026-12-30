import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/filters/stream_decoder.dart';
import 'package:fluffy_pdf/src/syntax/lexer.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';

/// A PDF function from numbers to numbers.
abstract class PdfFunction {
  PdfFunction(this.domain, this.range);

  /// Reads the function [value], or returns null if it is none.
  static PdfFunction? parse(Object? value, [int depth = 0]) {
    if (depth > 8) return null;
    final (dict, stream) = switch (value) {
      final PdfStream stream => (stream.dict, stream),
      final PdfDict dict => (dict, null),
      _ => (null, null),
    };
    if (dict == null) return null;
    final domain = dict.numbers('Domain') ?? const [0.0, 1.0];
    final range = dict.numbers('Range');
    switch (dict.integer('FunctionType')) {
      case 0 when stream != null && range != null:
        return _Sampled(dict, decodeStream(stream).bytes, domain, range);
      case 2:
        return _Exponential(dict, domain, range);
      case 3:
        final parts = [
          for (final part in dict.array('Functions') ?? const <Object?>[])
            ?parse(part, depth + 1),
        ];
        if (parts.isEmpty) return null;
        return _Stitched(dict, parts, domain, range);
      case 4 when stream != null && range != null:
        return _Calculator(decodeStream(stream).bytes, domain, range);
    }
    return null;
  }

  /// Reads one function, or an array with one function for each output.
  static PdfFunction? parseAny(Object? value, PdfResolver resolver) {
    if (value is! List<Object?>) return parse(value);
    final parts = [
      for (final item in value) ?parse(resolver.resolve(item)),
    ];
    if (parts.isEmpty) return null;
    if (parts.length == 1) return parts.first;
    return _Joined(parts);
  }

  final List<double> domain;
  final List<double>? range;

  /// Where in the domain the outputs may jump.
  List<double> get jumps => const [];

  List<double> compute(List<double> inputs);

  /// The outputs for [inputs], kept inside the domain and the range.
  List<double> call(List<double> inputs) {
    final clamped = [
      for (final (i, input) in inputs.indexed)
        if (i * 2 + 1 < domain.length)
          _clamp(input, domain[i * 2], domain[i * 2 + 1])
        else
          input,
    ];
    final outputs = compute(clamped);
    final limits = range;
    if (limits == null) return outputs;
    return [
      for (final (i, output) in outputs.indexed)
        if (i * 2 + 1 < limits.length)
          _clamp(output, limits[i * 2], limits[i * 2 + 1])
        else
          output,
    ];
  }

  static double _clamp(double value, double low, double high) {
    if (!(value > low)) return low;
    if (value > high) return high;
    return value;
  }

  static double _map(double x, double a, double b, double c, double d) {
    if (a == b) return c;
    return c + (x - a) * (d - c) / (b - a);
  }
}

final class _Joined extends PdfFunction {
  _Joined(this.parts) : super(parts.first.domain, null);

  final List<PdfFunction> parts;

  @override
  List<double> get jumps => [for (final part in parts) ...part.jumps];

  @override
  List<double> compute(List<double> inputs) => [
    for (final part in parts) ...part(inputs).take(1),
  ];
}

final class _Exponential extends PdfFunction {
  _Exponential(PdfDict dict, super.domain, super.range)
    : c0 = dict.numbers('C0') ?? const [0],
      c1 = dict.numbers('C1') ?? const [1],
      exponent = dict.number('N') ?? 1;

  final List<double> c0;
  final List<double> c1;
  final double exponent;

  @override
  List<double> compute(List<double> inputs) {
    var x = inputs.first;
    if (exponent != 1) x = math.pow(x, exponent).toDouble();
    return [
      for (var i = 0; i < c0.length && i < c1.length; i++)
        c0[i] + x * (c1[i] - c0[i]),
    ];
  }
}

final class _Stitched extends PdfFunction {
  _Stitched(PdfDict dict, this.parts, super.domain, super.range)
    : bounds = dict.numbers('Bounds') ?? const [],
      encode = dict.numbers('Encode') ?? const [];

  final List<PdfFunction> parts;
  final List<double> bounds;
  final List<double> encode;

  @override
  List<double> get jumps {
    final all = [...bounds];
    for (final (i, part) in parts.indexed) {
      final (low, high, from, to) = _place(i);
      if (from == to) continue;
      for (final jump in part.jumps) {
        final at = PdfFunction._map(jump, from, to, low, high);
        if (at > low && at < high) all.add(at);
      }
    }
    return all;
  }

  /// Which inputs the part at [index] is for, and what they are turned into.
  (double, double, double, double) _place(int index) {
    final low = switch (index) {
      0 => domain[0],
      _ => bounds.elementAtOrNull(index - 1) ?? domain[1],
    };
    final high = bounds.elementAtOrNull(index) ?? domain[1];
    if (index * 2 + 1 >= encode.length) return (low, high, 0, 1);
    return (low, high, encode[index * 2], encode[index * 2 + 1]);
  }

  @override
  List<double> compute(List<double> inputs) {
    final x = inputs.first;
    var index = 0;
    while (index < bounds.length &&
        index < parts.length - 1 &&
        x >= bounds[index]) {
      index++;
    }
    final (low, high, from, to) = _place(index);
    return parts[index]([PdfFunction._map(x, low, high, from, to)]);
  }
}

final class _Sampled extends PdfFunction {
  _Sampled(
    PdfDict dict,
    Uint8List bytes,
    List<double> domain,
    List<double> range,
  ) : sizes = [
        for (final size in dict.numbers('Size') ?? const [2.0])
          math.max(1, size.toInt()),
      ],
      outputs = range.length ~/ 2,
      super(domain, range) {
    encode =
        dict.numbers('Encode') ??
        [
          for (final size in sizes) ...[0.0, size - 1.0],
        ];
    decode = dict.numbers('Decode') ?? range;
    final bits = dict.integer('BitsPerSample') ?? 8;
    var count = outputs;
    for (final size in sizes) {
      count *= size;
    }
    if (count > 1 << 22) count = 0;
    samples = Float64List(count);
    final largest = math.pow(2, bits) - 1;
    var bit = 0;
    for (var i = 0; i < count; i++) {
      var value = 0.0;
      for (var n = 0; n < bits;) {
        final at = bit >> 3;
        if (at >= bytes.length) break;
        final left = 8 - (bit & 7);
        final take = math.min(left, bits - n);
        final part = (bytes[at] >> (left - take)) & ((1 << take) - 1);
        value = value * (1 << take) + part;
        n += take;
        bit += take;
      }
      samples[i] = value / largest;
    }
  }

  final List<int> sizes;
  final int outputs;
  late final List<double> encode;
  late final List<double> decode;
  late final Float64List samples;

  @override
  List<double> compute(List<double> inputs) {
    final dimensions = math.min(inputs.length, sizes.length);
    final low = List<int>.filled(dimensions, 0);
    final part = List<double>.filled(dimensions, 0);
    for (var i = 0; i < dimensions; i++) {
      final x = PdfFunction._clamp(
        PdfFunction._map(
          inputs[i],
          domain[i * 2],
          domain[i * 2 + 1],
          encode[i * 2],
          encode[i * 2 + 1],
        ),
        0,
        sizes[i] - 1.0,
      );
      low[i] = math.min(x.floor(), math.max(0, sizes[i] - 2));
      part[i] = x - low[i];
    }
    final result = List<double>.filled(outputs, 0);
    for (var corner = 0; corner < 1 << dimensions; corner++) {
      var weight = 1.0;
      var index = 0;
      var stride = 1;
      for (var i = 0; i < dimensions; i++) {
        final isHigh = (corner >> i) & 1 == 1;
        weight *= switch (isHigh) {
          true => part[i],
          false => 1 - part[i],
        };
        var at = low[i];
        if (isHigh) at = math.min(at + 1, sizes[i] - 1);
        index += at * stride;
        stride *= sizes[i];
      }
      if (weight == 0) continue;
      for (var n = 0; n < outputs; n++) {
        final at = index * outputs + n;
        if (at < samples.length) result[n] += weight * samples[at];
      }
    }
    for (var n = 0; n < outputs; n++) {
      if (n * 2 + 1 >= decode.length) break;
      result[n] =
          decode[n * 2] + result[n] * (decode[n * 2 + 1] - decode[n * 2]);
    }
    return result;
  }
}

final class _Calculator extends PdfFunction {
  _Calculator(Uint8List bytes, List<double> domain, List<double> range)
    : super(domain, range) {
    final lexer = Lexer(bytes);
    while (true) {
      final token = lexer.next();
      if (token == Token.end) break;
      if (token == Token.keyword && lexer.keywordCode == 0x7B) {
        _program = _block(lexer, 0);
        break;
      }
    }
  }

  List<Object> _program = const [];

  static List<Object> _block(Lexer lexer, int depth) {
    final items = <Object>[];
    while (true) {
      final token = lexer.next();
      switch (token) {
        case Token.end:
          return items;
        case Token.integer || Token.real:
          items.add(lexer.numberValue);
        case Token.keyword:
          if (lexer.keywordCode == 0x7D) return items;
          if (lexer.keywordCode == 0x7B) {
            if (depth > 32) return items;
            items.add(_block(lexer, depth + 1));
          } else {
            items.add(lexer.keyword);
          }
        default:
          break;
      }
    }
  }

  @override
  List<double> compute(List<double> inputs) {
    final stack = [...inputs];
    final count = (range?.length ?? 0) ~/ 2;
    try {
      _run(_program, stack);
    } on RangeError {
      return List.filled(count, 0);
    } on StateError {
      return List.filled(count, 0);
    }
    // A program that leaves too little is a wrong one.
    if (stack.length < count) return List.filled(count, 0);
    return stack.sublist(stack.length - count);
  }

  static double _flag(bool value) => switch (value) {
    true => 1,
    false => 0,
  };

  static void _run(List<Object> program, List<double> s) {
    double pop() => s.removeLast();
    void binary(double Function(double a, double b) apply) {
      final b = pop();
      final a = pop();
      s.add(apply(a, b));
    }

    void unary(double Function(double a) apply) => s.add(apply(pop()));
    const degrees = 180 / math.pi;

    for (var i = 0; i < program.length; i++) {
      final item = program[i];
      if (item is double) {
        s.add(item);
        continue;
      }
      if (item is List<Object>) {
        final next = program.elementAtOrNull(i + 1);
        if (next == 'if') {
          i++;
          if (pop() != 0) _run(item, s);
          continue;
        }
        final after = program.elementAtOrNull(i + 2);
        if (next is List<Object> && after == 'ifelse') {
          i += 2;
          if (pop() != 0) {
            _run(item, s);
          } else {
            _run(next, s);
          }
        }
        continue;
      }
      switch (item) {
        case 'add':
          binary((a, b) => a + b);
        case 'sub':
          binary((a, b) => a - b);
        case 'mul':
          binary((a, b) => a * b);
        case 'div':
          binary(
            (a, b) => switch (b) {
              0 => 0,
              _ => a / b,
            },
          );
        case 'idiv':
          binary(
            (a, b) => switch (b.truncate()) {
              0 => 0,
              final divisor => (a.truncate() ~/ divisor).toDouble(),
            },
          );
        case 'mod':
          binary(
            (a, b) => switch (b) {
              0 => 0,
              _ => a.remainder(b),
            },
          );
        case 'neg':
          unary((a) => -a);
        case 'abs':
          unary((a) => a.abs());
        case 'ceiling':
          unary((a) => a.ceilToDouble());
        case 'floor':
          unary((a) => a.floorToDouble());
        case 'round':
          unary((a) => (a + 0.5).floorToDouble());
        case 'truncate' || 'cvi':
          unary((a) => a.truncateToDouble());
        case 'cvr':
          break;
        case 'sqrt':
          unary((a) => math.sqrt(math.max(0, a)));
        case 'sin':
          unary((a) => math.sin(a / degrees));
        case 'cos':
          unary((a) => math.cos(a / degrees));
        case 'atan':
          binary((a, b) => (math.atan2(a, b) * degrees) % 360);
        case 'exp':
          binary((a, b) => math.pow(a, b).toDouble());
        case 'ln':
          unary(math.log);
        case 'log':
          unary((a) => math.log(a) / math.ln10);
        case 'eq':
          binary((a, b) => _flag(a == b));
        case 'ne':
          binary((a, b) => _flag(a != b));
        case 'gt':
          binary((a, b) => _flag(a > b));
        case 'ge':
          binary((a, b) => _flag(a >= b));
        case 'lt':
          binary((a, b) => _flag(a < b));
        case 'le':
          binary((a, b) => _flag(a <= b));
        case 'and':
          binary((a, b) => (a.toInt() & b.toInt()).toDouble());
        case 'or':
          binary((a, b) => (a.toInt() | b.toInt()).toDouble());
        case 'xor':
          binary((a, b) => (a.toInt() ^ b.toInt()).toDouble());
        case 'not':
          unary((a) => _flag(a == 0));
        case 'bitshift':
          binary(
            (a, b) => switch (b >= 0) {
              true => (a.toInt() << b.toInt()).toDouble(),
              false => (a.toInt() >> -b.toInt()).toDouble(),
            },
          );
        case 'true':
          s.add(1);
        case 'false':
          s.add(0);
        case 'pop':
          pop();
        case 'exch':
          final b = pop();
          final a = pop();
          s
            ..add(b)
            ..add(a);
        case 'dup':
          s.add(s.last);
        case 'copy':
          final count = pop().toInt();
          s.addAll(s.sublist(s.length - count));
        case 'index':
          final at = pop().toInt();
          s.add(s[s.length - 1 - at]);
        case 'roll':
          final by = pop().toInt();
          final count = pop().toInt();
          if (count <= 0) break;
          final part = s.sublist(s.length - count);
          for (var n = 0; n < count; n++) {
            s[s.length - count + (n + by) % count] = part[n];
          }
      }
    }
  }
}
