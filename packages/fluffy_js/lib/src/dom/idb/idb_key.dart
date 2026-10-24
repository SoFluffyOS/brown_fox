/// A valid IndexedDB key: a number, a date, a string or an array of keys.
/// Keys of different kinds order as number, date, string, array.
sealed class IdbKey {
  const IdbKey();

  int get _rank;

  /// Orders [first] before ([-1]), equal to ([0]) or after ([1]) [second].
  static int compare(IdbKey first, IdbKey second) {
    final byKind = first._rank.compareTo(second._rank);
    if (byKind != 0) return byKind;
    return switch ((first, second)) {
      (IdbNumber(value: final a), IdbNumber(value: final b)) => a.compareTo(b),
      (IdbDate(millis: final a), IdbDate(millis: final b)) => a.compareTo(b),
      (IdbString(value: final a), IdbString(value: final b)) => _byUnits(a, b),
      (IdbArray(items: final a), IdbArray(items: final b)) => _byItems(a, b),
      _ => 0,
    };
  }

  /// Strings order by UTF-16 code units, as the specification says.
  static int _byUnits(String first, String second) {
    final shared = switch (first.length < second.length) {
      true => first.length,
      false => second.length,
    };
    for (var index = 0; index < shared; index++) {
      final difference = first.codeUnitAt(index) - second.codeUnitAt(index);
      if (difference != 0) return difference.sign;
    }
    return first.length.compareTo(second.length).sign;
  }

  static int _byItems(List<IdbKey> first, List<IdbKey> second) {
    final shared = switch (first.length < second.length) {
      true => first.length,
      false => second.length,
    };
    for (var index = 0; index < shared; index++) {
      final order = compare(first[index], second[index]);
      if (order != 0) return order;
    }
    return first.length.compareTo(second.length).sign;
  }
}

final class IdbNumber extends IdbKey {
  const IdbNumber(this.value);

  final double value;

  @override
  int get _rank => 1;
}

final class IdbDate extends IdbKey {
  const IdbDate(this.millis);

  final double millis;

  @override
  int get _rank => 2;
}

final class IdbString extends IdbKey {
  const IdbString(this.value);

  final String value;

  @override
  int get _rank => 3;
}

final class IdbArray extends IdbKey {
  const IdbArray(this.items);

  final List<IdbKey> items;

  @override
  int get _rank => 5;
}

/// A range of keys, as an `IDBKeyRange` holds it. A `null` bound is open
/// ended.
final class IdbRange {
  const IdbRange({
    this.lower,
    this.upper,
    this.lowerOpen = false,
    this.upperOpen = false,
  });

  /// The range holding only [key].
  IdbRange.only(IdbKey key)
    : lower = key,
      upper = key,
      lowerOpen = false,
      upperOpen = false;

  final IdbKey? lower;
  final IdbKey? upper;
  final bool lowerOpen;
  final bool upperOpen;

  bool includes(IdbKey key) {
    final low = lower;
    if (low != null) {
      final order = IdbKey.compare(key, low);
      if (order < 0 || (order == 0 && lowerOpen)) return false;
    }
    final high = upper;
    if (high != null) {
      final order = IdbKey.compare(key, high);
      if (order > 0 || (order == 0 && upperOpen)) return false;
    }
    return true;
  }
}
