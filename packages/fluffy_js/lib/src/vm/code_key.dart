/// What a cached entry was compiled as. A key carries it with the parser's
/// lazy-body threshold, since both change the code.
enum CodeMode { script, eagerScript, module }

/// Identifies compiled code by the content of its source: a 64-bit FNV-1a
/// hash of the UTF-16 code units taken four at a time, the length and how
/// it was compiled. Equal keys can still come from different sources, so a
/// reader compares [CachedCode.source] before using an entry.
final class CodeKey {
  const CodeKey(this.hash, this.length, this.mode, this.lazyThreshold);

  /// The key of [source] compiled in [mode].
  factory CodeKey.of(String source, CodeMode mode, int lazyThreshold) {
    // Four code units at a time: a page's scripts are hashed on every load,
    // and one multiply per unit was a sizeable part of a warm reload.
    var hash = 0xcbf29ce484222325;
    final length = source.length;
    final whole = length - length % 4;
    var index = 0;
    while (index < whole) {
      final word =
          source.codeUnitAt(index) |
          source.codeUnitAt(index + 1) << 16 |
          source.codeUnitAt(index + 2) << 32 |
          source.codeUnitAt(index + 3) << 48;
      hash = (hash ^ word) * 0x100000001b3;
      index += 4;
    }
    while (index < length) {
      hash = (hash ^ source.codeUnitAt(index)) * 0x100000001b3;
      index++;
    }
    return CodeKey(hash, length, mode, lazyThreshold);
  }

  final int hash;
  final int length;
  final CodeMode mode;
  final int lazyThreshold;

  /// A file-name-safe text naming the key, for stores outside memory.
  String get name {
    String hex(int value, int digits) =>
        value.toRadixString(16).padLeft(digits, '0');
    return '${hex(hash >>> 32, 8)}${hex(hash & 0xffffffff, 8)}'
        '-${hex(length, 1)}-${mode.index}-$lazyThreshold';
  }

  @override
  bool operator ==(Object other) =>
      other is CodeKey &&
      other.hash == hash &&
      other.length == length &&
      other.mode == mode &&
      other.lazyThreshold == lazyThreshold;

  @override
  int get hashCode => Object.hash(hash, length, mode, lazyThreshold);
}
