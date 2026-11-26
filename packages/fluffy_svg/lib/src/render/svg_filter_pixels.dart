part of 'svg_filter.dart';

/// The names of the attributes the pixel primitives read.
final class _PixelAtoms {
  _PixelAtoms(AtomTable atoms)
    : baseFrequency = atoms.intern('basefrequency'),
      numOctaves = atoms.intern('numoctaves'),
      seed = atoms.intern('seed'),
      stitchTiles = atoms.intern('stitchtiles'),
      surfaceScale = atoms.intern('surfacescale'),
      diffuseConstant = atoms.intern('diffuseconstant'),
      specularConstant = atoms.intern('specularconstant'),
      specularExponent = atoms.intern('specularexponent'),
      azimuth = atoms.intern('azimuth'),
      elevation = atoms.intern('elevation'),
      z = atoms.intern('z'),
      pointsAtX = atoms.intern('pointsatx'),
      pointsAtY = atoms.intern('pointsaty'),
      pointsAtZ = atoms.intern('pointsatz'),
      limitingConeAngle = atoms.intern('limitingconeangle'),
      radius = atoms.intern('radius'),
      order = atoms.intern('order'),
      kernelMatrix = atoms.intern('kernelmatrix'),
      divisor = atoms.intern('divisor'),
      bias = atoms.intern('bias'),
      targetX = atoms.intern('targetx'),
      targetY = atoms.intern('targety'),
      edgeMode = atoms.intern('edgemode'),
      preserveAlpha = atoms.intern('preservealpha'),
      scale = atoms.intern('scale'),
      xChannel = atoms.intern('xchannelselector'),
      yChannel = atoms.intern('ychannelselector'),
      distantLight = atoms.intern('fedistantlight'),
      pointLight = atoms.intern('fepointlight'),
      spotLight = atoms.intern('fespotlight');

  final int baseFrequency;
  final int numOctaves;
  final int seed;
  final int stitchTiles;
  final int surfaceScale;
  final int diffuseConstant;
  final int specularConstant;
  final int specularExponent;
  final int azimuth;
  final int elevation;
  final int z;
  final int pointsAtX;
  final int pointsAtY;
  final int pointsAtZ;
  final int limitingConeAngle;
  final int radius;
  final int order;
  final int kernelMatrix;
  final int divisor;
  final int bias;
  final int targetX;
  final int targetY;
  final int edgeMode;
  final int preserveAlpha;
  final int scale;
  final int xChannel;
  final int yChannel;
  final int distantLight;
  final int pointLight;
  final int spotLight;
}

/// The primitives drawn by fragment shaders ported from Skia, as Chrome
/// draws them (see [SvgFilterShaders]).
extension _PixelPrimitives on SvgFilterEffect {
  /// The numbers of a list attribute, `null` when one does not parse.
  List<double>? _numbers(int primitive, int name) {
    final raw = (_attribute(primitive, name) ?? '').trim();
    if (raw.isEmpty) return const [];
    final values = <double>[];
    for (final part in raw.split(RegExp(r'[\s,]+'))) {
      final value = double.tryParse(part);
      if (value == null) return null;
      values.add(value);
    }
    return values;
  }

  _Result _transparent(_FilterSpace space, ui.Rect region, bool linear) =>
      _make(space, region, linear, (_) {});

  /// [region] filled by [shader], or [fallback] while shaders load.
  _Result _shaded(
    _FilterSpace space,
    ui.Rect region,
    bool linear,
    ui.FragmentShader shader,
  ) {
    final result = _make(space, region, linear, (canvas) {
      canvas.drawRect(region, ui.Paint()..shader = shader);
    });
    shader.dispose();
    return result;
  }

  _Result _waitForShaders(_Result passed, bool linear, _FilterSpace space) {
    host.shadersMissing();
    return (
      image: _inSpace(passed, linear: linear, space: space),
      linear: linear,
      region: passed.region,
    );
  }

  _Result _turbulence(
    int primitive,
    _FilterSpace space,
    ui.Rect region,
    bool linear,
  ) {
    final atoms = _pixelAtoms;
    final frequencies = _numbers(primitive, atoms.baseFrequency);
    if (frequencies == null || frequencies.length > 2) {
      return _transparent(space, region, linear);
    }
    final frequencyX = switch (frequencies.length) {
      0 => 0.0,
      _ => frequencies.first,
    };
    final frequencyY = switch (frequencies.length) {
      2 => frequencies[1],
      1 => frequencies.first,
      _ => 0.0,
    };
    if (frequencyX < 0 || frequencyY < 0) {
      return _transparent(space, region, linear);
    }
    final octaves = (_number(primitive, atoms.numOctaves, 1)).truncate();
    final fractal =
        (_attribute(primitive, _names.type) ?? '').trim() == 'fractalNoise';
    final seed = _number(primitive, atoms.seed, 0);
    final stitch =
        (_attribute(primitive, atoms.stitchTiles) ?? '').trim() == 'stitch';
    final shader = SvgFilterShaders.shader('turbulence');
    if (shader == null) {
      host.shadersMissing();
      return _transparent(space, region, linear);
    }
    // The tile is the primitive's subregion in user units.
    final tileWidth = (region.width / space.scaleX).truncateToDouble();
    final tileHeight = (region.height / space.scaleY).truncateToDouble();
    var stitchX = 0.0;
    var stitchY = 0.0;
    var baseX = frequencyX;
    var baseY = frequencyY;
    final stitches = stitch && tileWidth > 0 && tileHeight > 0;
    if (stitches) {
      double adjusted(double frequency, double tile) {
        if (frequency == 0) return frequency;
        final low = (tile * frequency).floorToDouble() / tile;
        final high = (tile * frequency).ceilToDouble() / tile;
        final lowRatio = switch (low == 0) {
          true => double.infinity,
          false => frequency / low,
        };
        return switch (lowRatio < high / frequency) {
          true => low,
          false => high,
        };
      }

      baseX = adjusted(frequencyX, tileWidth);
      baseY = adjusted(frequencyY, tileHeight);
      stitchX = (tileWidth * baseX).roundToDouble();
      stitchY = (tileHeight * baseY).roundToDouble();
    }
    final tables = SvgTurbulenceTables.of(seed);
    shader
      ..setFloat(0, space.region.left)
      ..setFloat(1, space.region.top)
      ..setFloat(2, 1 / space.scaleX)
      ..setFloat(3, 1 / space.scaleY)
      ..setFloat(4, baseX)
      ..setFloat(5, baseY)
      ..setFloat(6, stitchX)
      ..setFloat(7, stitchY)
      ..setFloat(8, math.max(0, octaves).toDouble())
      ..setFloat(9, fractal ? 1 : 0)
      ..setFloat(10, stitches ? 1 : 0)
      ..setImageSampler(0, tables.lattice)
      ..setImageSampler(1, tables.noiseA)
      ..setImageSampler(2, tables.noiseB);
    return _shaded(space, region, linear, shader);
  }

  /// A point of a light in filter pixels: x and y mapped as user units are,
  /// z by the mean of the two scales, as Skia maps a depth.
  (double, double, double) _lightPoint(
    _FilterSpace space,
    double x,
    double y,
    double z,
  ) {
    final box = space.bounds;
    final (userX, userY, userZ) = switch (space.boxUnits) {
      true => (
        box.left + x * box.width,
        box.top + y * box.height,
        z *
            math.sqrt(
              (box.width * box.width + box.height * box.height) / 2,
            ),
      ),
      false => (x, y, z),
    };
    return (
      space.toPixelX(userX),
      space.toPixelY(userY),
      userZ * (space.scaleX + space.scaleY) / 2,
    );
  }

  _Result _lighting(
    int primitive,
    _FilterSpace space,
    ui.Rect region,
    bool linear,
    _Result Function(String name) resolve, {
    required bool specular,
  }) {
    final atoms = _pixelAtoms;
    var light = DocumentArena.noNode;
    var child = _arena.firstChildIdx[primitive];
    while (child != DocumentArena.noNode && light == DocumentArena.noNode) {
      final tag = _arena.tagAtom[child];
      final isLight =
          tag == atoms.distantLight ||
          tag == atoms.pointLight ||
          tag == atoms.spotLight;
      if (_arena.isElement(child) && isLight) light = child;
      child = _arena.nextSiblingIdx[child];
    }
    if (light == DocumentArena.noNode) {
      return _transparent(space, region, linear);
    }
    // A negative constant lights nothing, as in Chrome: the result is
    // black, not missing.
    final constant = math.max(
      0.0,
      switch (specular) {
        true => _number(primitive, atoms.specularConstant, 1),
        false => _number(primitive, atoms.diffuseConstant, 1),
      },
    );
    final shininess = _number(
      primitive,
      atoms.specularExponent,
      1,
    ).clamp(1.0, 128.0);
    final surfaceScale = _number(primitive, atoms.surfaceScale, 1);
    if (!constant.isFinite || !surfaceScale.isFinite) {
      return _transparent(space, region, linear);
    }
    final input = _inSpace(
      resolve((_attribute(primitive, _names.input) ?? '').trim()),
      linear: linear,
      space: space,
    );
    final shader = SvgFilterShaders.shader('lighting');
    if (shader == null) {
      host.shadersMissing();
      return _transparent(space, region, linear);
    }
    final color = _lightingColor(host.styleOf(primitive), linear: linear);
    final lightTag = _arena.tagAtom[light];
    var type = -1.0;
    var position = (0.0, 0.0, 0.0);
    var direction = (0.0, 0.0, 0.0);
    var falloff = 1.0;
    var cosCutoff = -1.0;
    if (lightTag == atoms.distantLight) {
      final azimuth = _number(light, atoms.azimuth, 0) * math.pi / 180;
      final elevation = _number(light, atoms.elevation, 0) * math.pi / 180;
      direction = (
        math.cos(azimuth) * math.cos(elevation),
        math.sin(azimuth) * math.cos(elevation),
        math.sin(elevation),
      );
    } else {
      position = _lightPoint(
        space,
        _number(light, _names.x, 0),
        _number(light, _names.y, 0),
        _number(light, atoms.z, 0),
      );
      type = 0;
    }
    if (lightTag == atoms.spotLight) {
      type = 1;
      final target = _lightPoint(
        space,
        _number(light, atoms.pointsAtX, 0),
        _number(light, atoms.pointsAtY, 0),
        _number(light, atoms.pointsAtZ, 0),
      );
      final dx = target.$1 - position.$1;
      final dy = target.$2 - position.$2;
      final dz = target.$3 - position.$3;
      final length = math.sqrt(dx * dx + dy * dy + dz * dz);
      direction = switch (length > 0) {
        true => (dx / length, dy / length, dz / length),
        false => (0.0, 0.0, 0.0),
      };
      falloff = _number(light, atoms.specularExponent, 1).clamp(1.0, 128.0);
      var cone = _number(light, atoms.limitingConeAngle, 90).abs();
      if (cone == 0 || cone > 90) cone = 90;
      final hasCone = _attribute(light, atoms.limitingConeAngle) != null;
      cosCutoff = switch (hasCone) {
        true => math.cos(cone * math.pi / 180),
        false => -1.0,
      };
    }
    final depth = surfaceScale * (space.scaleX + space.scaleY) / 2;
    shader
      ..setFloat(0, space.width.toDouble())
      ..setFloat(1, space.height.toDouble())
      ..setFloat(2, 0.5)
      ..setFloat(3, 0.5)
      ..setFloat(4, space.width - 0.5)
      ..setFloat(5, space.height - 0.5)
      ..setFloat(6, depth)
      ..setFloat(7, shininess)
      ..setFloat(8, specular ? 1 : 0)
      ..setFloat(9, type)
      ..setFloat(10, position.$1)
      ..setFloat(11, position.$2)
      ..setFloat(12, position.$3)
      ..setFloat(13, falloff)
      ..setFloat(14, direction.$1)
      ..setFloat(15, direction.$2)
      ..setFloat(16, direction.$3)
      ..setFloat(17, cosCutoff)
      ..setFloat(18, color.r * constant)
      ..setFloat(19, color.g * constant)
      ..setFloat(20, color.b * constant)
      ..setImageSampler(0, input);
    return _shaded(space, region, linear, shader);
  }

  /// `lighting-color` in the space the filter works in.
  ui.Color _lightingColor(ComputedStyle style, {required bool linear}) {
    var argb = style.numberOf(Prop.lightingColor).toInt();
    if (style.kindOf(Prop.lightingColor) == ValueKind.currentColor) {
      argb = style.color;
    }
    double channel(int shift) {
      final value = ((argb >> shift) & 0xFF) / 255;
      if (!linear) return value;
      return switch (value <= 0.04045) {
        true => value / 12.92,
        false => math.pow((value + 0.055) / 1.055, 2.4).toDouble(),
      };
    }

    return ui.Color.from(
      alpha: 1,
      red: channel(16),
      green: channel(8),
      blue: channel(0),
    );
  }

  _Result _morphology(
    int primitive,
    _FilterSpace space,
    ui.Rect region,
    bool linear,
    _Result Function(String name) resolve,
  ) {
    final atoms = _pixelAtoms;
    final passed = resolve((_attribute(primitive, _names.input) ?? '').trim());
    final (radiusX, radiusY) = _pair(primitive, atoms.radius, space);
    // A negative radius leaves the input as it is, as in Chrome.
    final negative = radiusX < 0 || radiusY < 0;
    final pixelsX = math.min(256, (radiusX * space.scaleX).round()).abs();
    final pixelsY = math.min(256, (radiusY * space.scaleY).round()).abs();
    final dilate =
        (_attribute(primitive, _names.operator) ?? '').trim() == 'dilate';
    var image = _inSpace(passed, linear: linear, space: space);
    if (negative || (pixelsX == 0 && pixelsY == 0)) {
      return (image: image, linear: linear, region: region);
    }
    for (final (pixels, stepX, stepY) in [
      (pixelsX, 1.0, 0.0),
      (pixelsY, 0.0, 1.0),
    ]) {
      if (pixels == 0) continue;
      final shader = SvgFilterShaders.shader('morphology');
      if (shader == null) return _waitForShaders(passed, linear, space);
      shader
        ..setFloat(0, space.width.toDouble())
        ..setFloat(1, space.height.toDouble())
        ..setFloat(2, stepX)
        ..setFloat(3, stepY)
        ..setFloat(4, pixels.toDouble())
        ..setFloat(5, dilate ? 1 : -1)
        ..setImageSampler(0, image);
      image = _shaded(space, space.pixelRegion, linear, shader).image;
    }
    return _make(space, region, linear, (canvas) {
      canvas.drawImage(image, ui.Offset.zero, ui.Paint());
    });
  }

  _Result _convolve(
    int primitive,
    _FilterSpace space,
    ui.Rect region,
    bool linear,
    _Result Function(String name) resolve,
  ) {
    final atoms = _pixelAtoms;
    final orders = _numbers(primitive, atoms.order);
    if (orders == null || orders.length > 2) {
      return _transparent(space, region, linear);
    }
    final orderX = switch (orders.length) {
      0 => 3.0,
      _ => orders.first,
    };
    final orderY = switch (orders.length) {
      2 => orders[1],
      0 => 3.0,
      _ => orders.first,
    };
    final integral = orderX == orderX.truncate() && orderY == orderY.truncate();
    if (!integral || orderX < 1 || orderY < 1 || orderX * orderY > 100) {
      return _transparent(space, region, linear);
    }
    final kernel = _numbers(primitive, atoms.kernelMatrix);
    if (kernel == null || kernel.length != orderX * orderY) {
      return _transparent(space, region, linear);
    }
    final targetX = _number(
      primitive,
      atoms.targetX,
      (orderX / 2).floorToDouble(),
    );
    final targetY = _number(
      primitive,
      atoms.targetY,
      (orderY / 2).floorToDouble(),
    );
    final targetsInside =
        targetX >= 0 && targetX < orderX && targetY >= 0 && targetY < orderY;
    if (!targetsInside ||
        targetX != targetX.truncate() ||
        targetY != targetY.truncate()) {
      return _transparent(space, region, linear);
    }
    // Summed as Chrome sums it, in single precision: a kernel whose sum is
    // zero only in exact arithmetic (0.1 eight times, then -0.8) has a sum
    // of 6e-8 there, which divides, rather than none, which would be 1.
    final single = Float32List(1);
    for (final value in kernel) {
      single[0] = single[0] + (Float32List(1)..[0] = value)[0];
    }
    final sum = single[0];
    final divisorRaw = _attribute(primitive, atoms.divisor);
    // A divisor of 0 is taken as none given, as Chrome takes it.
    final given = switch (divisorRaw) {
      null => 0.0,
      _ => _number(primitive, atoms.divisor, 0),
    };
    final divisor = switch ((given, sum)) {
      (0, 0) => 1.0,
      (0, _) => sum,
      _ => given,
    };
    final bias = _number(primitive, atoms.bias, 0);
    final edge = switch ((_attribute(primitive, atoms.edgeMode) ?? '').trim()) {
      'wrap' => 1.0,
      'none' => 2.0,
      _ => 0.0,
    };
    final preserve =
        (_attribute(primitive, atoms.preserveAlpha) ?? '').trim() == 'true';
    final passed = resolve((_attribute(primitive, _names.input) ?? '').trim());
    final shader = SvgFilterShaders.shader('convolve');
    if (shader == null) return _waitForShaders(passed, linear, space);
    final image = _inSpace(passed, linear: linear, space: space);
    shader
      ..setFloat(0, space.width.toDouble())
      ..setFloat(1, space.height.toDouble())
      ..setFloat(2, orderX)
      ..setFloat(3, orderY)
      ..setFloat(4, targetX)
      ..setFloat(5, targetY)
      ..setFloat(6, 1 / divisor)
      ..setFloat(7, bias)
      ..setFloat(8, preserve ? 0 : 1)
      ..setFloat(9, edge);
    // The kernel is applied turned half a turn, as the specification has
    // it and Chrome gives it to Skia.
    for (var index = 0; index < 100; index++) {
      final value = switch (index < kernel.length) {
        true => kernel[kernel.length - 1 - index],
        false => 0.0,
      };
      shader.setFloat(10 + index, value);
    }
    shader.setImageSampler(0, image);
    return _shaded(space, region, linear, shader);
  }

  _Result _displacement(
    int primitive,
    _FilterSpace space,
    ui.Rect region,
    bool linear,
    _Result Function(String name) resolve,
  ) {
    final atoms = _pixelAtoms;
    final passed = resolve((_attribute(primitive, _names.input) ?? '').trim());
    final map = resolve((_attribute(primitive, _names.in2) ?? '').trim());
    final scale = _number(primitive, atoms.scale, 0);
    final (scaleX, scaleY) = switch (space.boxUnits) {
      true => (scale * space.bounds.width, scale * space.bounds.height),
      false => (scale, scale),
    };
    List<double>? select(int name) =>
        switch ((_attribute(primitive, name) ?? 'A').trim()) {
          'R' => [1, 0, 0, 0],
          'G' => [0, 1, 0, 0],
          'B' => [0, 0, 1, 0],
          'A' => [0, 0, 0, 1],
          _ => null,
        };
    final selectX = select(atoms.xChannel) ?? [0.0, 0.0, 0.0, 1.0];
    final selectY = select(atoms.yChannel) ?? [0.0, 0.0, 0.0, 1.0];
    final shader = SvgFilterShaders.shader('displacement');
    if (shader == null) return _waitForShaders(passed, linear, space);
    final image = _inSpace(passed, linear: linear, space: space);
    shader
      ..setFloat(0, space.width.toDouble())
      ..setFloat(1, space.height.toDouble())
      ..setFloat(2, scaleX * space.scaleX)
      ..setFloat(3, scaleY * space.scaleY);
    for (var index = 0; index < 4; index++) {
      shader
        ..setFloat(4 + index, selectX[index])
        ..setFloat(8 + index, selectY[index]);
    }
    shader
      ..setImageSampler(0, image)
      ..setImageSampler(1, map.image);
    return _shaded(space, region, linear, shader);
  }
}

/// The `feComponentTransfer` tables, as Chrome makes them for Skia.
extension _TransferTables on SvgFilterEffect {
  /// The 256 values channel [tag] (`fefuncr` and so on) of [primitive]
  /// maps each value to; identity for a channel without a function.
  Uint8List _table(int primitive, String tag) {
    final values = Uint8List.fromList(List.generate(256, (index) => index));
    var function = DocumentArena.noNode;
    var node = _arena.firstChildIdx[primitive];
    while (node != DocumentArena.noNode) {
      final named =
          _arena.isElement(node) && _atoms.resolve(_arena.tagAtom[node]) == tag;
      if (named) function = node;
      node = _arena.nextSiblingIdx[node];
    }
    if (function == DocumentArena.noNode) return values;
    int clamped(double value) => value.clamp(0.0, 255.0).truncate();
    switch ((_attribute(function, _names.type) ?? '').trim()) {
      case 'table' || 'discrete':
        final discrete =
            (_attribute(function, _names.type) ?? '').trim() == 'discrete';
        final table = _numbers(function, _names.tableValues) ?? const [];
        final count = table.length;
        if (count < 1) return values;
        for (var index = 0; index < 256; index++) {
          final c = index / 255;
          if (discrete) {
            final k = math.min((c * count).truncate(), count - 1);
            values[index] = clamped(255 * table[k]);
            continue;
          }
          final k = (c * (count - 1)).truncate();
          final v1 = table[k];
          final v2 = table[math.min(k + 1, count - 1)];
          values[index] = clamped(
            255 * (v1 + (c * (count - 1) - k) * (v2 - v1)),
          );
        }
      case 'linear':
        final slope = _number(function, _names.slope, 1);
        final intercept = _number(function, _names.intercept, 0);
        for (var index = 0; index < 256; index++) {
          values[index] = clamped(slope * index + 255 * intercept);
        }
      case 'gamma':
        final amplitude = _number(function, _names.amplitude, 1);
        final exponent = _number(function, _names.exponent, 1);
        final offset = _number(function, _names.offset, 0);
        for (var index = 0; index < 256; index++) {
          final c = index / 255;
          values[index] = clamped(
            255 * (amplitude * math.pow(c, exponent) + offset),
          );
        }
    }
    return values;
  }

  /// The tables of [primitive] applied by the transfer shader, `null`
  /// while it loads.
  _Result? _transfer(
    int primitive,
    _FilterSpace space,
    ui.Rect region,
    bool linear,
    ui.Image source,
  ) {
    final shader = SvgFilterShaders.shader('transfer');
    if (shader == null) {
      host.shadersMissing();
      return null;
    }
    final red = _table(primitive, 'fefuncr');
    final green = _table(primitive, 'fefuncg');
    final blue = _table(primitive, 'fefuncb');
    final alpha = _table(primitive, 'fefunca');
    final colors = SvgTurbulenceTables.opaque(
      256,
      1,
      (x, _) => (red[x], green[x], blue[x]),
    );
    final alphas = SvgTurbulenceTables.opaque(
      256,
      1,
      (x, _) => (alpha[x], 0, 0),
    );
    shader
      ..setFloat(0, space.width.toDouble())
      ..setFloat(1, space.height.toDouble())
      ..setImageSampler(0, source)
      ..setImageSampler(1, colors)
      ..setImageSampler(2, alphas);
    final result = _shaded(space, region, linear, shader);
    colors.dispose();
    alphas.dispose();
    return result;
  }
}
