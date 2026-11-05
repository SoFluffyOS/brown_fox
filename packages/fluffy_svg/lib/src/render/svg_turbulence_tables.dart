import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// The lattice selector and gradients `feTurbulence` reads, made from its
/// seed as Skia's `SkPerlinNoiseShader` makes them, as images the
/// turbulence shader samples: 256 by 1 lattice indices in red, and 256 by
/// 4 gradients, a row a channel, each gradient's two 16-bit components
/// split over the bytes of two opaque images.
final class SvgTurbulenceTables {
  SvgTurbulenceTables._(this.lattice, this.noiseA, this.noiseB);

  final ui.Image lattice;
  final ui.Image noiseA;
  final ui.Image noiseB;

  static final LinkedHashMap<int, SvgTurbulenceTables> _kept = LinkedHashMap();

  /// The tables of [seed], the last few kept.
  static SvgTurbulenceTables of(double seed) {
    final key = _seedOf(seed);
    final kept = _kept.remove(key);
    if (kept != null) return _kept[key] = kept;
    final made = _make(key);
    _kept[key] = made;
    if (_kept.length > 8) {
      final oldest = _kept.remove(_kept.keys.first);
      oldest?.lattice.dispose();
      oldest?.noiseA.dispose();
      oldest?.noiseB.dispose();
    }
    return made;
  }

  static const int _blockSize = 256;
  static const int _randMaximum = 2147483647;

  /// The seed truncated and brought into [1, 2^31 - 2], as Skia does.
  static int _seedOf(double seed) {
    var value = switch (seed.isFinite) {
      true => seed.truncate().clamp(-_randMaximum, _randMaximum),
      false => 0,
    };
    if (value <= 0) value = -(value.remainder(_randMaximum - 1)) + 1;
    if (value > _randMaximum - 1) value = _randMaximum - 1;
    return value;
  }

  static SvgTurbulenceTables _make(int initialSeed) {
    var seed = initialSeed;
    int random() {
      const amplitude = 16807;
      const q = 127773;
      const r = 2836;
      var result = amplitude * (seed.remainder(q)) - r * (seed ~/ q);
      if (result <= 0) result += _randMaximum;
      seed = result;
      return result;
    }

    final selector = Int32List(_blockSize);
    final noise = List.generate(4, (_) => Int32List(_blockSize * 2));
    for (var channel = 0; channel < 4; channel++) {
      for (var index = 0; index < _blockSize; index++) {
        selector[index] = index;
        noise[channel][index * 2] = random() % (2 * _blockSize);
        noise[channel][index * 2 + 1] = random() % (2 * _blockSize);
      }
    }
    for (var index = _blockSize - 1; index > 0; index--) {
      final kept = selector[index];
      final other = random() % _blockSize;
      selector[index] = selector[other];
      selector[other] = kept;
    }
    final permuted = [
      for (final channel in noise)
        Int32List.fromList([
          for (var index = 0; index < _blockSize; index++) ...[
            channel[selector[index] * 2],
            channel[selector[index] * 2 + 1],
          ],
        ]),
    ];
    final single = Float32List(2);
    for (final channel in permuted) {
      for (var index = 0; index < _blockSize; index++) {
        single[0] = (channel[index * 2] - _blockSize) / _blockSize;
        single[1] = (channel[index * 2 + 1] - _blockSize) / _blockSize;
        final length = math.sqrt(single[0] * single[0] + single[1] * single[1]);
        if (length > 0) {
          single[0] = single[0] / length;
          single[1] = single[1] / length;
        }
        channel[index * 2] = ((single[0] + 1) * 32767.5 + 0.5).floor();
        channel[index * 2 + 1] = ((single[1] + 1) * 32767.5 + 0.5).floor();
      }
    }
    final lattice = _image(_blockSize, 1, (x, y) => (selector[x], 0, 0));
    final noiseA = _image(_blockSize, 4, (x, y) {
      final gx = permuted[y][x * 2];
      final gy = permuted[y][x * 2 + 1];
      return (gx & 0xFF, gx >> 8, gy & 0xFF);
    });
    final noiseB = _image(_blockSize, 4, (x, y) {
      final gy = permuted[y][x * 2 + 1];
      return (gy >> 8, 0, 0);
    });
    return SvgTurbulenceTables._(lattice, noiseA, noiseB);
  }

  /// An opaque [width] by [height] image whose pixels [color] gives, as
  /// the tables a shader samples are.
  static ui.Image opaque(
    int width,
    int height,
    (int, int, int) Function(int x, int y) color,
  ) => _image(width, height, color);

  static ui.Image _image(
    int width,
    int height,
    (int, int, int) Function(int x, int y) color,
  ) {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final paint = ui.Paint()..isAntiAlias = false;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final (red, green, blue) = color(x, y);
        paint.color = ui.Color.fromARGB(255, red, green, blue);
        canvas.drawRect(
          ui.Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1),
          paint,
        );
      }
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(width, height);
    picture.dispose();
    return image;
  }
}
