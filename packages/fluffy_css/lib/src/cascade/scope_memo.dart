import 'package:fluffy_css/src/parsing/parsing.dart';

final class _ScopeEntry {
  _ScopeEntry(this.parent, this.blockIds, this.inlineId, this.scope);

  final Map<int, String> parent;
  final List<int> blockIds;
  final int inlineId;
  final Map<int, String> scope;
}

/// Remembers the custom property scope built from a parent's scope and the
/// blocks that declare custom properties, so elements that inherit the same
/// scope and match the same such blocks get the very same map. Rules like
/// `*, ::before { --tw-ring: 0 }` reach every element, and building their
/// scope once per element was most of the cascade on such pages.
final class ScopeMemo {
  final Map<int, List<_ScopeEntry>> _byKey = {};
  var _size = 0;

  /// Entries kept before the lot is dropped.
  static const int _limit = 20000;

  /// Forgets every scope, as when the rules change.
  void clear() {
    _byKey.clear();
    _size = 0;
  }

  static int _key(
    Map<int, String> parent,
    List<DeclarationBlock> blocks,
    int inlineId,
  ) {
    var hash = identityHashCode(parent);
    for (final block in blocks) {
      if (!block.hasCustom) continue;
      hash = ((hash ^ block.id) * 0x01000193) & 0x3FFFFFFFFFFF;
    }
    return ((hash ^ inlineId) * 0x01000193) & 0x3FFFFFFFFFFF;
  }

  /// The scope remembered for [parent] under [blocks] and the inline block
  /// [inlineId] (`-1` for none), or `null`.
  Map<int, String>? find(
    Map<int, String> parent,
    List<DeclarationBlock> blocks,
    int inlineId,
  ) {
    final entries = _byKey[_key(parent, blocks, inlineId)];
    if (entries == null) return null;
    for (final entry in entries) {
      if (_same(entry, parent, blocks, inlineId)) return entry.scope;
    }
    return null;
  }

  /// Remembers [scope] as what [parent], [blocks] and [inlineId] build.
  void remember(
    Map<int, String> parent,
    List<DeclarationBlock> blocks,
    int inlineId,
    Map<int, String> scope,
  ) {
    if (_size >= _limit) clear();
    final ids = [
      for (final block in blocks)
        if (block.hasCustom) block.id,
    ];
    final entry = _ScopeEntry(parent, ids, inlineId, scope);
    (_byKey[_key(parent, blocks, inlineId)] ??= []).add(entry);
    _size++;
  }

  static bool _same(
    _ScopeEntry entry,
    Map<int, String> parent,
    List<DeclarationBlock> blocks,
    int inlineId,
  ) {
    if (!identical(entry.parent, parent) || entry.inlineId != inlineId) {
      return false;
    }
    var at = 0;
    final ids = entry.blockIds;
    for (final block in blocks) {
      if (!block.hasCustom) continue;
      if (at >= ids.length || ids[at] != block.id) return false;
      at++;
    }
    return at == ids.length;
  }
}
