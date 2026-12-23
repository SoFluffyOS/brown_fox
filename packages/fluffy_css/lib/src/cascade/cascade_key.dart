/// A rule's place in the cascade as one integer, so a plain integer sort is
/// the cascade order: origin, then layer, then specificity, then source order.
///
/// A key takes 53 bits, as many as a JavaScript number holds exactly, and is
/// put together and taken apart by arithmetic: a browser's bitwise operators
/// keep only 32 bits.
abstract final class CascadeKey {
  static const int _orderSize = 0x80000;
  static const int _specificitySize = 0x1000000;
  static const int _layerSize = 0x100;
  static const int _layerUnit = _orderSize * _specificitySize;
  static const int _originUnit = _layerUnit * _layerSize;
  static const int _lastOrigin = 3;
  static const int _lastLayerRank = _layerSize - 1;

  /// The last source order a key tells apart.
  static const int maxOrder = _orderSize - 1;

  /// Presentational hints sort after every user agent rule and before every
  /// author rule.
  static const int hint = _originUnit - 1;

  /// The values of a drop-down select whose `appearance` is `base-select`
  /// sort after every other user agent rule and before presentational hints
  /// and author rules: they are Chrome's user-agent values for its
  /// customizable select.
  static const int baseSelect = hint - 1;

  /// The key of a rule whose selector has the packed [specificity], ten bits
  /// each of ids, classes and tags. Each counts up to 255, as in Chrome.
  static int of({
    required int origin,
    required int layerRank,
    required int specificity,
    required int order,
  }) =>
      origin * _originUnit +
      layerRank * _layerUnit +
      _narrowed(specificity) * _orderSize +
      (order & maxOrder);

  /// The origin [key] was made with; the user agent's for [hint].
  static int originOf(int key) => key ~/ _originUnit;

  /// The rank of the layer [key] was made with.
  static int layerRankOf(int key) => key ~/ _layerUnit % _layerSize;

  /// The origin and layer of [key] together, equal for two keys when both are.
  static int groupOf(int key) => key ~/ _layerUnit;

  /// Where the `!important` declarations of [key]'s rule sort: origins and
  /// layers the other way around, specificity and order as they were.
  static int important(int key) =>
      (_lastOrigin - originOf(key)) * _originUnit +
      (_lastLayerRank - layerRankOf(key)) * _layerUnit +
      key % _layerUnit;

  static int _narrowed(int specificity) =>
      (_capped(specificity >> 20) << 16) |
      (_capped((specificity >> 10) & 1023) << 8) |
      _capped(specificity & 1023);

  static int _capped(int count) => switch (count > 255) {
    true => 255,
    false => count,
  };
}
