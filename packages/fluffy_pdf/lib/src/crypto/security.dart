import 'dart:math';
import 'dart:typed_data';

import 'package:fluffy_pdf/src/crypto/ciphers.dart';
import 'package:fluffy_pdf/src/crypto/digests.dart';
import 'package:fluffy_pdf/src/document/pdf_exception.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';

const List<int> _padding = [
  0x28, 0xBF, 0x4E, 0x5E, 0x4E, 0x75, 0x8A, 0x41, 0x64, 0x00, 0x4E, 0x56, //
  0xFF, 0xFA, 0x01, 0x08, 0x2E, 0x2E, 0x00, 0xB6, 0xD0, 0x68, 0x3E, 0x80,
  0x2F, 0x0C, 0xA9, 0xFE, 0x64, 0x53, 0x69, 0x7A,
];

enum _Method { none, rc4, aes128, aes256 }

/// Decrypts and encrypts the strings and streams of a file protected with a
/// password.
final class PdfSecurity {
  PdfSecurity._(
    this._key,
    this._strings,
    this._streams, {
    required this.encryptsMetadata,
  });

  final Uint8List _key;
  final _Method _strings;
  final _Method _streams;

  /// Whether what describes the document is encrypted too.
  final bool encryptsMetadata;
  late final Aes _aes256 = Aes(_key);

  /// Reads the `/Encrypt` dictionary [dict] of a file whose first `/ID` is
  /// [id]. Throws a [PdfException] if [password], in UTF-8, does not open it.
  factory PdfSecurity(PdfDict dict, Uint8List id, List<int> password) {
    if (dict.name('Filter') != 'Standard') {
      throw const PdfException(
        PdfError.unsupportedEncryption,
        'The file uses an encryption handler other than Standard.',
      );
    }
    final version = dict.integer('V') ?? 0;
    final revision = dict.integer('R') ?? 0;
    final (strings, streams) = switch (version) {
      1 || 2 || 3 => (_Method.rc4, _Method.rc4),
      4 || 5 => (_filter(dict, 'StrF'), _filter(dict, 'StmF')),
      _ => throw PdfException(
        PdfError.unsupportedEncryption,
        'Encryption version $version is not supported.',
      ),
    };
    final key = switch (version) {
      5 => _key256(dict, revision, password),
      _ => _keyLegacy(dict, version, revision, id, password),
    };
    final encryptsMetadata =
        version < 4 || dict.boolean('EncryptMetadata') != false;
    // Only attachments are encrypted then, and pages can be read without.
    if (strings == _Method.none && streams == _Method.none) {
      return PdfSecurity._(
        key ?? Uint8List(32),
        strings,
        streams,
        encryptsMetadata: encryptsMetadata,
      );
    }
    if (key == null) {
      throw PdfException(
        switch (password.isEmpty) {
          true => PdfError.passwordRequired,
          false => PdfError.passwordIncorrect,
        },
        'The file needs a password.',
      );
    }
    return PdfSecurity._(
      key,
      strings,
      streams,
      encryptsMetadata: encryptsMetadata,
    );
  }

  static _Method _filter(PdfDict dict, String key) {
    final name = dict.name(key) ?? 'Identity';
    if (name == 'Identity') return _Method.none;
    return switch (dict.dict('CF')?.dict(name)?.name('CFM')) {
      'V2' => _Method.rc4,
      'AESV2' => _Method.aes128,
      'AESV3' => _Method.aes256,
      _ => _Method.none,
    };
  }

  static bool _isPrefix(List<int> expected, Uint8List? actual, int length) {
    if (actual == null || actual.length < length) return false;
    for (var i = 0; i < length; i++) {
      if (expected[i] != actual[i]) return false;
    }
    return true;
  }

  static List<int> _pad(List<int> password) =>
      [...password, ..._padding].sublist(0, 32);

  static Uint8List? _keyLegacy(
    PdfDict dict,
    int version,
    int revision,
    Uint8List id,
    List<int> password,
  ) {
    final owner = dict.string('O')?.bytes;
    final user = dict.string('U')?.bytes;
    if (owner == null || owner.length < 32) return null;
    final bits = switch (version) {
      1 => 40,
      4 => 128,
      _ => dict.integer('Length') ?? 40,
    };
    final length = (bits ~/ 8).clamp(5, 16);
    final flags = dict.integer('P') ?? 0;
    final hidesMetadata =
        revision >= 4 && dict.boolean('EncryptMetadata') == false;

    Uint8List? attempt(List<int> candidate) {
      var hash = md5([
        ..._pad(candidate),
        ...owner.take(32),
        flags & 255,
        (flags >> 8) & 255,
        (flags >> 16) & 255,
        (flags >> 24) & 255,
        ...id,
        if (hidesMetadata) ...[255, 255, 255, 255],
      ]);
      if (revision >= 3) {
        for (var i = 0; i < 50; i++) {
          hash = md5(Uint8List.sublistView(hash, 0, length));
        }
      }
      final key = Uint8List.sublistView(hash, 0, length);
      if (revision < 3) {
        final check = rc4(key, Uint8List.fromList(_padding));
        if (_isPrefix(check, user, 32)) return key;
        return null;
      }
      var check = md5([..._padding, ...id]);
      for (var i = 0; i < 20; i++) {
        check = rc4(_mixedKey(key, i), check);
      }
      if (_isPrefix(check, user, 16)) return key;
      return null;
    }

    final asUser = attempt(password);
    if (asUser != null) return asUser;
    // An owner password leads to the user password.
    var hash = md5(_pad(password));
    if (revision >= 3) {
      for (var i = 0; i < 50; i++) {
        hash = md5(hash);
      }
    }
    final ownerKey = Uint8List.sublistView(hash, 0, length);
    var recovered = Uint8List.fromList(owner.sublist(0, 32));
    if (revision < 3) return attempt(rc4(ownerKey, recovered));
    for (var i = 19; i >= 0; i--) {
      recovered = rc4(_mixedKey(ownerKey, i), recovered);
    }
    return attempt(recovered);
  }

  static Uint8List _mixedKey(Uint8List key, int by) =>
      Uint8List.fromList([for (final byte in key) byte ^ by]);

  static Uint8List? _key256(PdfDict dict, int revision, List<int> password) {
    final owner = dict.string('O')?.bytes;
    final user = dict.string('U')?.bytes;
    final ownerKey = dict.string('OE')?.bytes;
    final userKey = dict.string('UE')?.bytes;
    if (owner == null || user == null) return null;
    if (owner.length < 48 || user.length < 48) return null;
    final secret = password.take(127).toList();
    final userPart = user.sublist(0, 48);

    Uint8List hash(Uint8List salt, List<int> extra) {
      final first = sha256([...secret, ...salt, ...extra]);
      if (revision < 6) return first;
      return _hardened(first, secret, extra);
    }

    final zero = Uint8List(16);
    if (_isPrefix(hash(owner.sublist(32, 40), userPart), owner, 32)) {
      if (ownerKey == null || ownerKey.length < 32) return null;
      return Aes(
        hash(owner.sublist(40, 48), userPart),
      ).decrypt(ownerKey.sublist(0, 32), zero);
    }
    if (_isPrefix(hash(user.sublist(32, 40), const []), user, 32)) {
      if (userKey == null || userKey.length < 32) return null;
      return Aes(
        hash(user.sublist(40, 48), const []),
      ).decrypt(userKey.sublist(0, 32), zero);
    }
    return null;
  }

  /// The hash of revision 6: at least 64 rounds of AES and SHA-2.
  static Uint8List _hardened(
    Uint8List first,
    List<int> password,
    List<int> extra,
  ) {
    var key = first;
    for (var round = 0; ; round++) {
      final unit = [...password, ...key, ...extra];
      final input = Uint8List(unit.length * 64);
      for (var i = 0; i < 64; i++) {
        input.setAll(i * unit.length, unit);
      }
      final encrypted = Aes(
        Uint8List.sublistView(key, 0, 16),
      ).encrypt(input, Uint8List.sublistView(key, 16, 32));
      var remainder = 0;
      for (var i = 0; i < 16; i++) {
        remainder += encrypted[i];
      }
      key = switch (remainder % 3) {
        0 => sha256(encrypted),
        1 => sha384(encrypted),
        _ => sha512(encrypted),
      };
      if (round >= 63 && encrypted.last <= round - 31) break;
    }
    return Uint8List.sublistView(key, 0, 32);
  }

  Uint8List decryptString(Uint8List data, int number, int generation) =>
      _decrypt(data, number, generation, _strings);

  Uint8List decryptStream(Uint8List data, int number, int generation) =>
      _decrypt(data, number, generation, _streams);

  Uint8List _decrypt(
    Uint8List data,
    int number,
    int generation,
    _Method method,
  ) {
    if (method == _Method.none || data.isEmpty) return data;
    if (method == _Method.aes256) return _unpadded(_aes256, data);
    final key = _objectKey(number, generation, method);
    if (method == _Method.rc4) return rc4(key, data);
    return _unpadded(Aes(key), data);
  }

  Uint8List encryptString(Uint8List data, int number, int generation) =>
      _encrypt(data, number, generation, _strings);

  Uint8List encryptStream(Uint8List data, int number, int generation) =>
      _encrypt(data, number, generation, _streams);

  Uint8List _encrypt(
    Uint8List data,
    int number,
    int generation,
    _Method method,
  ) {
    if (method == _Method.none) return data;
    if (method == _Method.aes256) return _padded(_aes256, data);
    final key = _objectKey(number, generation, method);
    if (method == _Method.rc4) return rc4(key, data);
    return _padded(Aes(key), data);
  }

  static final Random _random = Random.secure();

  static Uint8List _padded(Aes aes, Uint8List data) {
    final start = Uint8List.fromList([
      for (var i = 0; i < 16; i++) _random.nextInt(256),
    ]);
    final padding = 16 - data.length % 16;
    final plain = Uint8List(data.length + padding)
      ..setAll(0, data)
      ..fillRange(data.length, data.length + padding, padding);
    return Uint8List(plain.length + 16)
      ..setAll(0, start)
      ..setAll(16, aes.encrypt(plain, start));
  }

  /// The key for one object, which older encryption has.
  Uint8List _objectKey(int number, int generation, _Method method) {
    final hash = md5([
      ..._key,
      number & 255,
      (number >> 8) & 255,
      (number >> 16) & 255,
      generation & 255,
      (generation >> 8) & 255,
      if (method == _Method.aes128) ...const [0x73, 0x41, 0x6C, 0x54],
    ]);
    final length = (_key.length + 5).clamp(0, 16);
    return Uint8List.sublistView(hash, 0, length);
  }

  static Uint8List _unpadded(Aes aes, Uint8List data) {
    if (data.length < 32) return Uint8List(0);
    final plain = aes.decrypt(
      Uint8List.sublistView(data, 16),
      Uint8List.sublistView(data, 0, 16),
    );
    final padding = plain.last;
    if (padding < 1 || padding > 16) return plain;
    return Uint8List.sublistView(plain, 0, plain.length - padding);
  }
}
