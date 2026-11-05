/// Lengths as Chrome keeps them in layout on one screen: whole
/// sixty-fourths of a pixel of that screen, [scale] of which make a CSS
/// pixel. Each document's layout has its own, so documents shown on
/// screens of different pixel ratios at once are each laid out and measured
/// in their own screen's pixels.
final class DeviceUnits {
  DeviceUnits([double scale = 1]) {
    this.scale = scale;
  }

  double _device = 1;
  double _units = 64;

  /// How many pixels of the screen one CSS pixel takes.
  double get scale => _device;
  set scale(double value) {
    if (value <= 0) return;
    _device = value;
    _units = 64 * value;
  }

  /// [px] rounded to a whole pixel of the screen, halves up.
  double whole(double px) => (px * _device + 0.5).floorToDouble() / _device;

  /// [px] cut down to a whole pixel of the screen.
  double floorWhole(double px) => (px * _device).floorToDouble() / _device;

  /// [px] raised to a whole pixel of the screen.
  double ceilWhole(double px) => (px * _device).ceilToDouble() / _device;

  /// [px] cut to a sixty-fourth toward zero, as a length becomes one.
  double truncate(double px) => (px * _units).truncateToDouble() / _units;

  /// [px] rounded to the nearest sixty-fourth, halves away from zero.
  double round(double px) => (px * _units).roundToDouble() / _units;

  /// Half of [px] in sixty-fourths, the odd one dropped, as a length is
  /// halved.
  double half(double px) => (px * _units).round() ~/ 2 / _units;

  /// The part of [leading] that goes above the text: half of it in
  /// sixty-fourths, rounded down to a whole pixel of the screen.
  double splitAbove(double leading) {
    final units = (leading * _units).round();
    return ((units ~/ 2) / 64).floorToDouble() / _device;
  }
}
