import 'dart:typed_data';

import 'package:fluffy_css/src/cascade/rule_index.dart';
import 'package:fluffy_css/src/selectors/selectors.dart';

/// For a bucket of rules filed under an attribute name, the entries whose
/// subject's first test of that attribute passes for a value, by value.
/// Elements with the same value, as the many elements of a page that share
/// a `class` attribute, are tried against those entries only: yna.co.kr
/// files 3,700 `[class*=...]` rules under `class`, and every element with a
/// class went through all of them. What passes depends only on the rule and
/// the value, so a memo is shared by every engine reading the bucket.
final class AttributeBucketMemo {
  AttributeBucketMemo._(this._length);

  /// The entries the memo was worked out for: a bucket that grew, as one
  /// does when a sheet is added in place, starts a new one.
  final int _length;
  final Map<String, Int32List> _picked = {};

  static final Expando<AttributeBucketMemo> _memos = Expando(
    'attribute bucket memos',
  );

  /// Buckets smaller than this are tried whole: the memo would cost more
  /// than it saves.
  static const int minEntries = 8;

  /// Values a memo keeps at most before it starts over.
  static const int maxValues = 2048;

  /// The positions in [bucket], filed under the attribute [name], of the
  /// entries an element whose [name] is [value] may match, in order; `null`
  /// when the bucket is to be tried whole.
  static Int32List? pickedFor(
    List<IndexedRule> bucket,
    int name,
    String value,
    SelectorMatcher matcher,
  ) {
    if (bucket.length < minEntries) return null;
    var memo = _memos[bucket];
    if (memo == null || memo._length != bucket.length) {
      memo = AttributeBucketMemo._(bucket.length);
      _memos[bucket] = memo;
    }
    if (memo._picked[value] case final known?) return known;
    if (memo._picked.length >= maxValues) memo._picked.clear();
    final picked = <int>[];
    for (var index = 0; index < bucket.length; index++) {
      if (_mayPass(bucket[index], name, value, matcher)) picked.add(index);
    }
    return memo._picked[value] = Int32List.fromList(picked);
  }

  /// Whether [entry] may match an element whose [name] is [value]: its
  /// subject's first attribute test, the one it was filed by, passes, or
  /// it was filed by something else, as an alternative of `:is()` is.
  static bool _mayPass(
    IndexedRule entry,
    int name,
    String value,
    SelectorMatcher matcher,
  ) {
    final attributes = entry.rule.selector.subject.attributes;
    if (attributes.isEmpty) return true;
    final first = attributes.first;
    if (first.name != name) return true;
    return matcher.attributeValueMatches(first, value);
  }
}
