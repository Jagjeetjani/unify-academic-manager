import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';

/// Authenticated AES-256-GCM encryption for local DB fields/snapshots and
/// passphrase-protected `.cuabak` backup files (PBKDF2-HMAC-SHA256 in Isolate.run).
/// Zero hardcoded keys.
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

  static bool looksEncrypted(String value) {
    final trimmed = value.trim();
    return trimmed.startsWith('{"v":1,"n":"') && trimmed.contains('"t":"');
  }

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

  /// Decrypts [stored] if it is an AES-256-GCM envelope; otherwise returns
  /// plaintext as-is to migrate legacy unencrypted rows seamlessly.
  Future<String> decryptOrPlaintext(String stored) async {
    if (!looksEncrypted(stored)) return stored;
    try {
      return await decryptText(stored);
    } on FormatException {
      return stored;
    }
  }

  static const int minBackupIterations = 10000;
  static const int maxBackupIterations = 500000;

  /// Creates a portable passphrase-encrypted `.cuabak` backup string in a background isolate.
  static Future<String> encryptBackup({
    required String plaintextJson,
    required String passphrase,
    int iterations = 120000,
  }) async {
    if (passphrase.trim().length < 6) {
      throw ArgumentError('Backup passphrase must be at least 6 characters.');
    }
    if (iterations < minBackupIterations || iterations > maxBackupIterations) {
      throw const FormatException('Unsupported backup iteration count.');
    }
    return Isolate.run(
      () => _encryptBackupSync(
        plaintextJson: plaintextJson,
        passphrase: passphrase,
        iterations: iterations,
      ),
    );
  }

  /// Decrypts and authenticates a `.cuabak` backup envelope in a background isolate.
  static Future<String> decryptBackup({
    required String backupEnvelope,
    required String passphrase,
  }) async {
    return Isolate.run(
      () => _decryptBackupSync(
        backupEnvelope: backupEnvelope,
        passphrase: passphrase,
      ),
    );
  }

  static Future<String> _encryptBackupSync({
    required String plaintextJson,
    required String passphrase,
    required int iterations,
  }) async {
    final aes = AesGcm.with256bits();
    final rng = Random.secure();
    final salt = Uint8List.fromList(List.generate(16, (_) => rng.nextInt(256)));
    final key = await _deriveKey(passphrase, salt, iterations);
    final nonce = aes.newNonce();
    final box = await aes.encrypt(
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

  static Future<String> _decryptBackupSync({
    required String backupEnvelope,
    required String passphrase,
  }) async {
    final map = jsonDecode(backupEnvelope) as Map<String, dynamic>;
    if (map['format'] != 'cuabak') {
      throw const FormatException('Not a valid CU Pulse backup file.');
    }
    final rawIter = map['iter'];
    final iterations = rawIter == null
        ? 120000
        : (rawIter is num ? rawIter.toInt() : -1);
    if (iterations < minBackupIterations || iterations > maxBackupIterations) {
      throw const FormatException('Unsupported backup iteration count.');
    }
    final salt = base64Decode(map['salt'] as String);
    final key = await _deriveKey(passphrase, salt, iterations);
    final box = SecretBox(
      base64Decode(map['cipher'] as String),
      nonce: base64Decode(map['nonce'] as String),
      mac: Mac(base64Decode(map['tag'] as String)),
    );
    final clear = await AesGcm.with256bits().decrypt(box, secretKey: key);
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
