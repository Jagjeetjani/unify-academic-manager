import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';

/// Authenticated AES-256-GCM encryption for local snapshots and passphrase-protected
/// `.cuabak` backup files (PBKDF2-HMAC-SHA256 key derivation). Zero hardcoded keys.
class FieldCipher {
  FieldCipher(Uint8List keyBytes)
      : assert(keyBytes.length == 32, 'AES-256 key must be 32 bytes'),
        _secretKey = SecretKey(keyBytes);

  final SecretKey _secretKey;
  static final AesGcm _aesGcm = AesGcm.with256bits();

  static Uint8List generateRandomKey() {
    final rng = Random.secure();
    return Uint8List.fromList(List.generate(32, (_) => rng.nextInt(256)));
  }

  static String encodeKey(Uint8List key) => base64Encode(key);
  static Uint8List decodeKey(String encoded) => base64Decode(encoded);

  Future<String> encryptText(String plaintext) async {
    final nonce = _aesGcm.newNonce();
    final box = await _aesGcm.encrypt(
      utf8.encode(plaintext),
      secretKey: _secretKey,
      nonce: nonce,
    );
    return jsonEncode({
      'v': 1,
      'n': base64Encode(box.nonce),
      'c': base64Encode(box.cipherText),
      't': base64Encode(box.mac.bytes),
    });
  }

  Future<String> decryptText(String envelope) async {
    final map = jsonDecode(envelope) as Map<String, dynamic>;
    final box = SecretBox(
      base64Decode(map['c'] as String),
      nonce: base64Decode(map['n'] as String),
      mac: Mac(base64Decode(map['t'] as String)),
    );
    final clear = await _aesGcm.decrypt(box, secretKey: _secretKey);
    return utf8.decode(clear);
  }

  /// Creates a portable passphrase-encrypted `.cuabak` backup string.
  static Future<String> encryptBackup({
    required String plaintextJson,
    required String passphrase,
    int iterations = 120000,
  }) async {
    if (passphrase.trim().length < 6) {
      throw ArgumentError('Backup passphrase must be at least 6 characters.');
    }
    final rng = Random.secure();
    final salt = Uint8List.fromList(List.generate(16, (_) => rng.nextInt(256)));
    final key = await _deriveKey(passphrase, salt, iterations);
    final nonce = _aesGcm.newNonce();
    final box = await _aesGcm.encrypt(
      utf8.encode(plaintextJson),
      secretKey: key,
      nonce: nonce,
    );
    return jsonEncode({
      'format': 'cuabak',
      'version': 1,
      'kdf': 'pbkdf2-sha256',
      'iter': iterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(box.nonce),
      'cipher': base64Encode(box.cipherText),
      'tag': base64Encode(box.mac.bytes),
    });
  }

  /// Decrypts and authenticates a `.cuabak` backup envelope.
  static Future<String> decryptBackup({
    required String backupEnvelope,
    required String passphrase,
  }) async {
    final map = jsonDecode(backupEnvelope) as Map<String, dynamic>;
    if (map['format'] != 'cuabak') {
      throw const FormatException('Not a valid CU Pulse backup file.');
    }
    final iterations = (map['iter'] as num?)?.toInt() ?? 120000;
    final salt = base64Decode(map['salt'] as String);
    final key = await _deriveKey(passphrase, salt, iterations);
    final box = SecretBox(
      base64Decode(map['cipher'] as String),
      nonce: base64Decode(map['nonce'] as String),
      mac: Mac(base64Decode(map['tag'] as String)),
    );
    final clear = await _aesGcm.decrypt(box, secretKey: key);
    return utf8.decode(clear);
  }

  static Future<SecretKey> _deriveKey(
    String passphrase,
    List<int> salt,
    int iterations,
  ) {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    return pbkdf2.deriveKey(
      secretKey: SecretKey(utf8.encode(passphrase)),
      nonce: salt,
    );
  }
}
