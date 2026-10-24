final Object _nanKey = Object();

/// The key a `Map` or `Set` stores for [value]: NaN becomes one shared
/// marker and whole doubles become ints, so both compare by `==`.
Object? keyCollection(Object? value) {
  if (value is num && value.isNaN) return _nanKey;
  if (value is double &&
      value == value.truncateToDouble() &&
      value.abs() < 9007199254740992) {
    return value.toInt();
  }
  return value;
}

/// The script-visible value of a stored collection key.
Object? unkeyCollection(Object? value) =>
    identical(value, _nanKey) ? double.nan : value;
