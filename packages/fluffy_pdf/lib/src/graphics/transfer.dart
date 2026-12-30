import 'dart:typed_data';

import 'package:fluffy_pdf/src/content/display_list.dart';
import 'package:fluffy_pdf/src/graphics/function.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';

/// Changes colors right before they are drawn: how a print file inverts what
/// it shows, or corrects it for a press.
final class Transfer {
  const Transfer._(this._red, this._green, this._blue);

  /// Reads one function, or one for each color. Returns null if it leaves
  /// colors as they are.
  static Transfer? parse(Object? value, PdfResolver resolver) {
    if (value is! List<Object?>) {
      final table = _table(value);
      if (table == null) return null;
      return Transfer._(table, table, table);
    }
    if (value.length < 3) return null;
    final [red, green, blue] = [
      for (final item in value.take(3)) _table(resolver.resolve(item)),
    ];
    if (red == null && green == null && blue == null) return null;
    return Transfer._(red, green, blue);
  }

  /// The line from 0 to 1 that comes closest to the function [value] of a
  /// mask, as its slope and its start.
  static (double, double) line(Object? value) {
    final function = PdfFunction.parse(value);
    if (function == null) return (1, 0);
    final start = function([0]).firstOrNull ?? 0;
    final end = function([1]).firstOrNull ?? 1;
    return (end - start, start);
  }

  static Uint8List? _table(Object? value) {
    // Names stand for the identity, or for what the device does anyway.
    final function = PdfFunction.parse(value);
    if (function == null) return null;
    final table = Uint8List(256);
    for (var i = 0; i < 256; i++) {
      final output = function([i / 255]).firstOrNull ?? i / 255;
      table[i] = (output.clamp(0, 1) * 255).round();
    }
    return table;
  }

  final Uint8List? _red;
  final Uint8List? _green;
  final Uint8List? _blue;

  /// [color] as it is to be drawn; its alpha stays.
  int apply(int color) {
    final red = color >> 16 & 0xFF;
    final green = color >> 8 & 0xFF;
    final blue = color & 0xFF;
    return (color & 0xFF000000) |
        (_red?[red] ?? red) << 16 |
        (_green?[green] ?? green) << 8 |
        (_blue?[blue] ?? blue);
  }

  /// Changes [pixels] of four bytes each: red, green, blue and alpha.
  void applyToPixels(Uint8List pixels) {
    for (final (offset, table) in [_red, _green, _blue].indexed) {
      if (table == null) continue;
      for (var i = offset; i < pixels.length; i += 4) {
        pixels[i] = table[pixels[i]];
      }
    }
  }

  /// [data] with its colors as they are to be drawn.
  ShadingData applyToShading(ShadingData data) => (
    kind: data.kind,
    points: data.points,
    colors: Int32List.fromList([for (final color in data.colors) apply(color)]),
    stops: data.stops,
    extendStart: data.extendStart,
    extendEnd: data.extendEnd,
    bounds: data.bounds,
    background: switch (data.background) {
      final color? => apply(color),
      null => null,
    },
  );
}
