import 'dart:math' as math;
import 'dart:typed_data';

// So many rows or columns are done at once, side by side in memory.
const int _lanes = 16;

/// Undoes one level of a wavelet transform, in place.
///
/// [data] has rows of [stride] numbers. Its top left [width] by [height] hold
/// the low and the high half of the level, one after the other, across and
/// down. [left] and [top] are where the level starts in the whole image, which
/// decides what half the first number belongs to.
///
/// An [Int32List] is taken to be of the reversible transform, a [Float32List]
/// of the other one.
void joinLevel(
  List<num> data,
  int stride,
  int left,
  int top,
  int width,
  int height,
) {
  switch (data) {
    case final Int32List values:
      final lanes = Int32List(math.max(width, height) * _lanes);
      _pass(values, lanes, stride, width, height, left & 1, 1, _whole);
      _pass(values, lanes, stride, height, width, top & 1, 0, _whole);
    case final Float32List values:
      final lanes = Float32List(math.max(width, height) * _lanes);
      _realPass(values, lanes, stride, width, height, left & 1, 1);
      _realPass(values, lanes, stride, height, width, top & 1, 0);
  }
}

void _pass(
  Int32List data,
  Int32List lanes,
  int stride,
  int length,
  int count,
  int odd,
  int isAcross,
  void Function(Int32List lanes, int length, int odd) join,
) {
  // From one number of a line to the next, and from one line to the next.
  final along = switch (isAcross) {
    1 => 1,
    _ => stride,
  };
  final over = switch (isAcross) {
    1 => stride,
    _ => 1,
  };
  final low = (length + 1 - odd) >> 1;
  for (var line = 0; line < count; line += _lanes) {
    final used = math.min(count - line, _lanes);
    for (var i = 0; i < length; i++) {
      final isLow = i < low;
      final to =
          switch (isLow) {
            true => i * 2 + odd,
            false => (i - low) * 2 + 1 - odd,
          } *
          _lanes;
      var from = line * over + i * along;
      for (var n = 0; n < used; n++, from += over) {
        lanes[to + n] = data[from];
      }
    }
    join(lanes, length, odd);
    for (var i = 0; i < length; i++) {
      final from = i * _lanes;
      var to = line * over + i * along;
      for (var n = 0; n < used; n++, to += over) {
        data[to] = lanes[from + n];
      }
    }
  }
}

void _whole(Int32List lanes, int length, int odd) {
  if (length == 1) {
    if (odd == 0) return;
    for (var n = 0; n < _lanes; n++) {
      lanes[n] >>= 1;
    }
    return;
  }
  for (var i = odd; i < length; i += 2) {
    final at = i * _lanes;
    final before = switch (i > 0) {
      true => at - _lanes,
      false => at + _lanes,
    };
    final after = switch (i + 1 < length) {
      true => at + _lanes,
      false => at - _lanes,
    };
    for (var n = 0; n < _lanes; n++) {
      lanes[at + n] -= (lanes[before + n] + lanes[after + n] + 2) >> 2;
    }
  }
  for (var i = 1 - odd; i < length; i += 2) {
    final at = i * _lanes;
    final before = switch (i > 0) {
      true => at - _lanes,
      false => at + _lanes,
    };
    final after = switch (i + 1 < length) {
      true => at + _lanes,
      false => at - _lanes,
    };
    for (var n = 0; n < _lanes; n++) {
      lanes[at + n] += (lanes[before + n] + lanes[after + n]) >> 1;
    }
  }
}

void _realPass(
  Float32List data,
  Float32List lanes,
  int stride,
  int length,
  int count,
  int odd,
  int isAcross,
) {
  final along = switch (isAcross) {
    1 => 1,
    _ => stride,
  };
  final over = switch (isAcross) {
    1 => stride,
    _ => 1,
  };
  final low = (length + 1 - odd) >> 1;
  for (var line = 0; line < count; line += _lanes) {
    final used = math.min(count - line, _lanes);
    for (var i = 0; i < length; i++) {
      final isLow = i < low;
      final to =
          switch (isLow) {
            true => i * 2 + odd,
            false => (i - low) * 2 + 1 - odd,
          } *
          _lanes;
      var from = line * over + i * along;
      for (var n = 0; n < used; n++, from += over) {
        lanes[to + n] = data[from];
      }
    }
    _real(lanes, length, odd);
    for (var i = 0; i < length; i++) {
      final from = i * _lanes;
      var to = line * over + i * along;
      for (var n = 0; n < used; n++, to += over) {
        data[to] = lanes[from + n];
      }
    }
  }
}

// ITU-T T.800, table F.4.
const double _alpha = -1.586134342059924;
const double _beta = -0.052980118572961;
const double _gamma = 0.882911075530934;
const double _delta = 0.443506852043971;
const double _scale = 1.230174104914001;

void _real(Float32List lanes, int length, int odd) {
  if (length == 1) {
    if (odd == 0) return;
    for (var n = 0; n < _lanes; n++) {
      lanes[n] *= 0.5;
    }
    return;
  }
  for (var i = 0; i < length; i++) {
    final factor = switch (i & 1 == odd) {
      true => _scale,
      false => 1 / _scale,
    };
    for (var n = i * _lanes; n < (i + 1) * _lanes; n++) {
      lanes[n] *= factor;
    }
  }
  _lift(lanes, length, odd, _delta);
  _lift(lanes, length, 1 - odd, _gamma);
  _lift(lanes, length, odd, _beta);
  _lift(lanes, length, 1 - odd, _alpha);
}

void _lift(Float32List lanes, int length, int first, double factor) {
  for (var i = first; i < length; i += 2) {
    final at = i * _lanes;
    final before = switch (i > 0) {
      true => at - _lanes,
      false => at + _lanes,
    };
    final after = switch (i + 1 < length) {
      true => at + _lanes,
      false => at - _lanes,
    };
    for (var n = 0; n < _lanes; n++) {
      lanes[at + n] -= factor * (lanes[before + n] + lanes[after + n]);
    }
  }
}
