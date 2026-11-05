import 'package:fluffy_markdown/src/refs/refs.dart';

/// The link reference definitions of a document by normalized label: the
/// first definition of a label is the one links use.
final class LinkDefinitions {
  final Map<String, LinkDefinition> _byLabel = {};

  bool get isEmpty => _byLabel.isEmpty;

  LinkDefinition? operator [](String label) => _byLabel[label];

  /// Adds [definition] under [label] unless the label is defined already.
  void define(String label, LinkDefinition definition) {
    _byLabel.putIfAbsent(label, () => definition);
  }

  /// Forgets the definitions that start at or past [offset].
  void forgetFrom(int offset) {
    _byLabel.removeWhere((_, definition) => definition.at >= offset);
  }

  void clear() => _byLabel.clear();

  /// A copy, to tell later whether a parse changed what links resolve to.
  Map<String, LinkDefinition> snapshot() => Map.of(_byLabel);

  /// Whether the definitions are those of [other] by label.
  bool sameAs(Map<String, LinkDefinition> other) {
    if (other.length != _byLabel.length) return false;
    for (final MapEntry(:key, :value) in _byLabel.entries) {
      if (other[key] != value) return false;
    }
    return true;
  }
}
